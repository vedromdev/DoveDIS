# Parvaz Protocol v1

This document describes the wire format implemented by this repository. Version 1 has no negotiation byte in clear text; the protocol version is part of every key-derivation label and of the encrypted handshake plaintext.

## Layers

```
SOCKS5 (local, unauthenticated)
  -> yamux streams (multiplexing, flow control, keepalive)
    -> Parvaz secure stream (AES-256-GCM records, counters, size padding)
      -> Parvaz handshake (X25519 + PSK auth, 1 round trip)
        -> TLS 1.3 (uTLS browser fingerprint on the client)
          -> optional WebSocket over TLS (RFC 6455, binary messages)
            -> TCP
```

Parvaz does not rely on TLS being terminated at the Parvaz server. In WebSocket mode, TLS may end at a CDN or reverse proxy; the Parvaz handshake and records then protect the payload end to end through that proxy.

## Notation

- `u8`, `u16`, `u64`: unsigned integers. `u16` and `u64` are big-endian.
- `||`: byte concatenation.
- `HKDF-Extract(salt, ikm)` and `HKDF-Expand(prk, info, 32)`: HKDF with SHA-256, as in RFC 5869. The argument order below is explicit.
- `len(x)`: byte length.
- Base64 in configuration uses unpadded base64url unless it is standard padded base64. Keys are checked for exact decoded length.

## Credentials

- `key_id`: 8 bytes. Public identifier. If two users have different key IDs, one server can hold several PSKs.
- `psk`: 32 bytes. Secret. Both sides must share it.

The key ID and PSK are sent only inside TLS or WebSocket-over-TLS. Neither appears in clear text on the TCP connection.

## Handshake

Both handshakes run after the TLS handshake, and after the WebSocket upgrade when the `ws` transport is used. All handshake writes and reads are fixed-size.

### 1. Client init

The client generates:

- an ephemeral X25519 key pair `(c_priv, c_pub)`,
- `c_rand`: 16 random bytes,
- `init_nonce`: 24 random bytes.

Keys and AAD:

```
k_init = HKDF-Extract(salt = key_id, ikm = psk)
k_init = HKDF-Expand(prk = k_init, info = "parvaz/v1/init", 32)
aad    = "parvaz/v1/init" || key_id
```

The client sends 106 bytes:

```
key_id (8) || init_nonce (24) || ciphertext (74)
```

The ciphertext is XChaCha20-Poly1305 with:

```
plaintext (58) = 0x01 || flags (1) || client_timestamp (u64) || c_rand (16) || c_pub (32)
nonce          = init_nonce
aad            = aad
```

`flags` bit 0 (mask `0x01`) requests padded records in both directions. All other bits are zero. `client_timestamp` is Unix time in seconds.

### 2. Server challenge

The server reads exactly 106 bytes. It looks up `key_id`. If the ID is unknown, the AEAD open fails, the type byte is wrong, unknown flag bits are set, or the timestamp is more than 300 seconds away from the server clock, the server returns a rejection without writing any protocol bytes.

Otherwise the server generates:

- an ephemeral X25519 key pair `(s_priv, s_pub)`,
- `s_rand`: 32 random bytes.

Shared secret and key schedule:

```
ss         = X25519(s_priv, c_pub)
ikm        = ss || psk
salt       = c_rand || s_rand
prk        = HKDF-Extract(salt = salt, ikm = ikm)
transcript = SHA-256(init_packet (106) || s_pub (32) || s_rand (32))

k_challenge = HKDF-Expand(prk, info = "parvaz/v1/challenge" || transcript, 32)
k_c2s       = HKDF-Expand(prk, info = "parvaz/v1/c2s" || transcript, 32)
k_s2c       = HKDF-Expand(prk, info = "parvaz/v1/s2c" || transcript, 32)
```

`init_packet` is the exact 106-byte packet that the client sent. `transcript` is 32 bytes.

The server sends 89 bytes:

```
s_pub (32) || s_rand (32) || challenge_ciphertext (25)
```

The challenge ciphertext is AES-256-GCM with:

```
key       = k_challenge
nonce     = 12 zero bytes (the key is used for this single message only)
plaintext = 0x02 || server_timestamp (u64)   (9 bytes)
aad       = transcript
```

### 3. Client verification and traffic keys

The client reconstructs the same values from the received `s_pub` and `s_rand`. It decrypts the challenge, checks the type byte, checks that the server timestamp is within 300 seconds, and then installs the record keys:

- Client sends with `k_c2s`, receives with `k_s2c`.
- Server sends with `k_s2c`, receives with `k_c2s`.

Every handshake uses fresh ephemeral X25519 keys on both sides, so traffic keys are forward secret if the long-term PSK stays secret. The PSK is mixed into the PRK, so an attacker without the PSK cannot produce a challenge that a client accepts, even by substituting its own ephemeral key.

### Rejection behavior

- **Direct TLS:** if the first four plaintext bytes inside TLS equal an HTTP method prefix (`GET `, `POST`, `HEAD`, `PUT `, `OPTI`, `CONN`, `TRAC`, `PATC`, or `DELE`), the connection goes to the decoy HTTP server. Otherwise the server tries the Parvaz handshake. If the handshake is rejected, the server writes a minimal HTTP/1.1 400 response and closes the connection.
- **WebSocket:** a WebSocket upgrade is accepted only on the configured `ws_path`. The server then runs the same handshake. If it fails, the WebSocket is closed with no protocol data. Other HTTP paths go to the decoy site.

A probe that sends fewer than 106 bytes after a non-HTTP prefix gets no response until the server's handshake read deadline expires. After the deadline it writes the same HTTP 400 response.

## Record layer

After the handshake, both sides wrap the transport in an encrypted byte stream.

Each frame, before encryption, is:

```
plaintext = u16 payload_length || payload (payload_length bytes) || padding (zero or more bytes)
```

- `payload_length` is at most 8190.
- Without padding, the total plaintext length is exactly `2 + payload_length`.
- With padding, the plaintext is extended to the smallest size in `{128, 256, 512, 1024, 2048, 4096, 8192}` that is at least `2 + payload_length`. Padding bytes are zero before encryption.
- A `Write` of more than 8190 bytes is split across several frames. Frames from one `Write` are not interleaved with frames from another `Write`.

On the wire each frame is:

```
u16 ciphertext_length || AES-256-GCM ciphertext
```

- `ciphertext_length = len(plaintext) + 16`.
- The 12-byte AES-GCM nonce is `0x00000000 || counter (u64, big-endian)`.
- Each direction has its own key and its own counter. The counter starts at 0 and increments after each frame.
- The AAD is the two-byte `ciphertext_length` field.
- Valid ciphertext lengths are 18 through 8208. A frame outside this range, a failed AEAD open, or an inner length larger than the decrypted payload closes the connection.

The largest padded record plus its two-byte header and 16-byte tag is 8210 bytes, which fits in one TLS 1.3 record under the 16 KiB plaintext limit.

## Multiplexing

After the handshake, both sides run yamux over the secure stream. This implementation uses yamux v0.1.2 with:

- keepalive enabled, interval 30 seconds,
- connection write timeout 10 seconds,
- stream close timeout 30 seconds,
- maximum stream window 1 MiB,
- accept backlog 256.

A clean close of a yamux stream (its FIN) is used as a half-close: the sender stops writing, but can still read until the peer also closes. This maps to TCP half-close on both ends.

## Stream commands

Each yamux stream starts with one command byte.

### TCP CONNECT (`0x01`)

```
u8   command = 0x01
u8   ATYP
...  destination address
u16  destination port
```

Address encoding follows SOCKS5:

- `ATYP = 0x01`: 4-byte IPv4 address.
- `ATYP = 0x03`: one length byte (1..255) followed by the domain name.
- `ATYP = 0x04`: 16-byte IPv6 address.

The server dials the destination with its resolver (remote DNS). It writes one status byte:

- `0x00`: connected. The rest of the stream is the raw TCP byte stream.
- Any other value: failure. The server closes the stream.

### UDP ASSOCIATE (`0x02`)

```
u8 command = 0x02
```

The server replies with one status byte (`0x00` on success) and creates a UDP socket for this stream. The remainder of the stream carries length-prefixed SOCKS5 UDP datagrams in both directions:

```
u16 datagram_length || SOCKS5 UDP datagram
```

The SOCKS5 UDP datagram format is:

```
u16 RSV (0x0000) || u8 FRAG (0x00) || u8 ATYP || DST.ADDR || u16 DST.PORT || payload
```

- The local client sends complete SOCKS5 UDP datagrams; the server parses the destination and sends `payload` to it.
- Replies are wrapped by the server with their source address and sent back over the same stream. The server forwards a reply only from an IP address that the client sent to in this stream. Replies from other IP addresses are dropped.
- Fragmented UDP datagrams (`FRAG != 0`) are not supported and are dropped.
- A UDP stream ends when the yamux stream or the local SOCKS5 control connection closes.

## WebSocket transport

When `transport` is `"ws"`:

1. The client performs the TLS 1.3 handshake with uTLS, using `sni`. It offers only the `http/1.1` ALPN protocol, so a reverse proxy or CDN selects HTTP/1.1 for the upgrade request and does not select HTTP/2.
2. It sends an HTTP/1.1 WebSocket upgrade request over that TLS connection:
   - URL host and `Host` header: `ws_host`,
   - path: `ws_path`,
   - a Chrome-like `User-Agent`, `Origin`, and `Accept-Language`.
3. The server upgrades the request only when `r.URL.Path == ws_path`.
4. The Parvaz handshake and record stream are carried as payload of binary WebSocket messages. The WebSocket message boundaries are not part of the protocol; the client writes each record as one binary message, and the receiver treats message payloads as one byte stream.

When a reverse proxy or CDN terminates TLS, Parvaz is served by `ServeWS` on `ws_listen` over plain HTTP behind that proxy. The origin only receives WebSocket/HTTP traffic from the proxy. The Parvaz PSK handshake still authenticates the client and protects the payload from the proxy.

The test `TestWSReverseProxy` runs this path with a TLS reverse proxy that offers HTTP/2 and forwards requests to the plain `ws_listen` endpoint.

## Security properties and non-goals

- **Mutual authentication:** the client proves knowledge of the PSK in the init packet; the server proves knowledge of the PSK and possession of its ephemeral key in the challenge.
- **Forward secrecy:** both sides use fresh X25519 keys for every handshake. Compromise of the PSK after a session does not reveal old session keys from recorded traffic, unless the endpoint itself was compromised.
- **Replay:** each handshake is bound to fresh ephemeral keys and a transcript hash. A replayed init packet inside a new TLS session produces a fresh challenge that the replayer cannot complete. Timestamps limit stale packets to a 5-minute window.
- **Padding:** size classes hide exact payload lengths from passive observers. They do not hide timing, direction, volume, or long-term flow patterns.
- **No traffic padding or cover traffic:** Parvaz sends no dummy traffic.
- **No ECH:** the TLS SNI is visible to a passive observer.
- **No UDP transport:** all streams, including SOCKS5 UDP datagrams, run over one TCP/TLS connection.
- **UDP reply filter:** a UDP stream accepts replies only from IP addresses that the client sent to in that stream.
