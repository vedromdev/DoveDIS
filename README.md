# Parvaz

Parvaz (پرواز, "flight") is an experimental proxy protocol for networks with heavy traffic filtering, such as Russia and Iran. It belongs to the same family as VLESS, VMess, Shadowsocks, and Hysteria2. It carries TCP and UDP traffic inside a TLS connection, uses its own authenticated protocol inside that connection, and shows an ordinary-looking website to everyone else.

> **Status:** research prototype. It has not been audited. Do not make it your only protection when your safety depends on it.

## What it does

| Problem in censored networks | How Parvaz helps |
| --- | --- |
| DPI (deep packet inspection) blocks protocols that do not look like TLS. | Every connection starts with a real TLS 1.3 handshake. The client copies a browser's TLS fingerprint (Chrome, Firefox, Safari, Edge, or iOS) with uTLS. |
| SNI (the domain name sent in clear during TLS) blocklists and allowlists. | The TLS SNI is a separate setting from the server address. With `verify: "pin"`, the client checks a certificate public-key pin (SPKI pin), so the certificate name can be unrelated to the SNI. With `transport: "ws"`, you can place the server behind a reverse proxy or CDN with a real certificate for a real domain. |
| Active probing: the censor connects to the server to test what it is. | The server sends a binary challenge only after the first packet decrypts with a user's pre-shared key (PSK). All other traffic reaches a decoy website. On the direct TLS path, a failed handshake gets an ordinary HTTP 400 response. |
| Easy-to-find servers. | A decoy HTTP site (`decoy_root` or a built-in page) answers normal requests. The WebSocket endpoint uses a configurable secret-like path. The server accepts TLS 1.3 only. |
| Traffic-size analysis. | Encrypted records are padded to fixed size classes (128, 256, 512, ... 8192 bytes). Padding is on by default (`padding: true`). |
| DNS leaks and one handshake per browser connection. | A local SOCKS5 proxy sends domain names to the server for remote DNS resolution. yamux multiplexes many TCP and UDP streams over one TLS session. |

## Install on a server (web setup)

You need a Linux or macOS server and either Go 1.26 or newer, or a prebuilt `parvaz` binary for the server's operating system and CPU.

```sh
git clone https://github.com/vedromdev/parvaz.git
cd parvaz
sudo ./install.sh
```

`install.sh` does these steps:

1. It builds the `parvaz` binary (or uses a prebuilt `./parvaz` file in the folder) and copies it to `/usr/local/bin/parvaz`.
2. It creates the data folder `/etc/parvaz` with mode `700`.
3. It starts the setup web page in the background and prints a URL with an access token, for example `http://203.0.113.5:8088/?token=...`.
4. It writes the setup page log to `/etc/parvaz/setup.log`.

Open the printed URL in your browser. The setup page lets you:

- Set the public address of the server, the TLS port (for example `443`), and an optional WebSocket reverse-proxy port.
- Make a self-signed certificate and show its pin, or point to existing certificate files (for example from Let's Encrypt).
- Add one user per person. Each user gets a random key ID and secret key.
- Save the settings and start, stop, or restart the server.
- Copy a ready-to-use `client.json` for each user.
- Read the server log.

The setup page is plain HTTP and has no password, only the random token in the URL. Use it on a trusted network, or close the setup port (default `8088`) in the server firewall when you are done. To stop the setup page, run `kill "$(cat /etc/parvaz/setup.pid)"`. The server process stops with the setup page. The saved `/etc/parvaz/server.json` works with `parvaz server -config /etc/parvaz/server.json`, so you can later run it under systemd or another service manager.

You can change the installer paths with environment variables: `PARVAZ_BIN_DIR`, `PARVAZ_DATA_DIR`, and `PARVAZ_SETUP_LISTEN`. To run the setup page directly, use `parvaz setup -dir /etc/parvaz -listen 0.0.0.0:8088`.

If you build the binary on another computer, build it for the server first:

```sh
GOOS=linux GOARCH=amd64 go build -o parvaz ./cmd/parvaz
# Copy parvaz and install.sh to the server, then run: sudo ./install.sh
```

## Quick start (without the setup page)

```sh
go build -o parvaz ./cmd/parvaz

# 1. Make one user key pair.
./parvaz keygen -name me

# 2. Make a self-signed certificate and print its SPKI pin.
./parvaz cert -host example.com -out examples/cert.pem -key examples/key.pem
```

`keygen` prints a JSON object with `key_id` and `psk`. `cert` writes `cert.pem` and `key.pem` and prints the base64url pin to stdout. The self-signed certificate is for `verify: "pin"` and local tests. For `verify: "system"`, use a certificate from a public CA (for example, Let's Encrypt through Caddy or certbot).

Put the `key_id`, `psk`, and pin into copies of `examples/server.json` and `examples/client.json`:

```sh
cp examples/server.json examples/server.local.json
cp examples/client.json examples/client.local.json
# edit both files: replace the REPLACE_WITH_... placeholders
./parvaz server -config examples/server.local.json
./parvaz client -config examples/client.local.json
```

In a third terminal, send traffic through the local SOCKS5 proxy:

```sh
curl --socks5-hostname 127.0.0.1:1080 https://example.com
# or
curl -x socks5h://127.0.0.1:1080 https://example.com
```

The example server listens for direct TLS clients on `0.0.0.0:8443`. Use port `443` in production. The example also opens `ws_listen` on `127.0.0.1:8080` for a reverse proxy or CDN. Direct TLS clients do not use that listener.

Run the local test suite with:

```sh
go test ./...
```

## Configuration

### Client

| Field | Meaning |
| --- | --- |
| `server` | `host:port` that the client connects to. Required. |
| `sni` | TLS SNI name. Default: the host part of `server`. With `verify: "pin"` it does not need to match the certificate. |
| `transport` | `"tls"` (default) or `"ws"` (WebSocket inside TLS). |
| `ws_path` | WebSocket path for `"ws"`. Default `/ws`. Must start with `/` and must not contain `?` or `#`. |
| `ws_host` | HTTP `Host` header and URL host for `"ws"`. Default: `sni`. |
| `fingerprint` | uTLS ClientHello to copy: `chrome` (default), `firefox`, `safari`, `edge`, or `ios`. |
| `verify` | `system`: normal public CA and hostname check against `sni`. `pin`: check SHA-256 of the server certificate's public key (SPKI) against `spki_sha256`, plus certificate validity dates. Default: `pin` when `spki_sha256` is set, otherwise `system`. |
| `spki_sha256` | Unpadded base64url SPKI pin from `parvaz pin` or `parvaz cert`. |
| `key_id`, `psk` | Credentials from `parvaz keygen`. `key_id` is 8 bytes, `psk` is 32 bytes. |
| `listen` | Local SOCKS5 address. Default `127.0.0.1:1080`. Supports CONNECT and UDP ASSOCIATE, no authentication. Keep it on localhost. |
| `padding` | Pad encrypted records to size classes. Default `true`. |
| `connect_timeout` | TCP/TLS connect timeout as a Go duration. Default `10s`. |

### Server

| Field | Meaning |
| --- | --- |
| `listen` | TLS listen address. Required. Use `0.0.0.0:443` in production. |
| `ws_listen` | Optional plain HTTP listener for a TLS reverse proxy or CDN. It serves the WebSocket endpoint and the decoy site. Do not give clients this address as a direct TLS endpoint. |
| `cert`, `key` | PEM certificate chain and private key. Required. The server uses TLS 1.3 only. |
| `ws_path` | WebSocket path. Default `/ws`. Use a long, random-looking path. |
| `decoy_root` | Directory with the website shown to non-clients. If empty, a small built-in page is used. |
| `users` | Non-empty array of `{ "name", "key_id", "psk" }`. Give each person their own entry. Duplicate `key_id` values are rejected. |
| `dial_timeout` | Timeout for connecting to destinations. Default `10s`. |

## Deployment notes for censored networks

These notes describe how the pieces fit together. They are not a promise that a network cannot block you. Server IP address reputation and IP blocklists often matter more than the protocol.

### Option A: your own domain with a real certificate

Use a domain that is not blocked in the target network, a real certificate for that domain, and `verify: "system"`. Put a real website in `decoy_root`, or put nginx or Caddy in front and forward the WebSocket path to `ws_listen`.

- Client: `server: "your-domain.example:443"`, `sni: "your-domain.example"`, `transport: "tls"` or `"ws"`, `verify: "system"`.
- DNS filtering can block your domain. Keep a second domain and a second server ready.
- Keep the decoy site plausible. Do not use the built-in placeholder on a public server.

### Option B: SNI imitation with a pin (SNI allowlists and blocklists)

Connect to your server's IP address, but send an allowed, unrelated SNI value. The server uses a self-signed certificate; the client does not compare its name, only its SPKI pin and dates.

```json
"sni": "allowed-domain.example",
"verify": "pin",
"spki_sha256": "<pin>"
```

This is useful when DPI only reads the SNI. It does not hide the destination IP. It can fail if DPI compares the certificate name with the SNI, or if the censor actively probes the IP and blocks it. For allowlist-based filtering, Option C is usually stronger.

### Option C: WebSocket behind a reverse proxy or CDN

1. Run Parvaz with `ws_listen: "127.0.0.1:8080"`. The `listen` TLS listener can stay bound to localhost or another port.
2. Terminate TLS at nginx, Caddy, or a CDN for a real domain you control.
3. Forward only the WebSocket path to `http://127.0.0.1:8080`, with `Upgrade` and `Connection: upgrade` headers. Serve a real decoy site for all other paths.
4. Use a long random `ws_path`, for example `/assets/8f3c1a9d/ws`.
5. Configure the client:

```json
{
  "server": "cdn.example.com:443",
  "sni": "cdn.example.com",
  "transport": "ws",
  "ws_path": "/assets/8f3c1a9d/ws",
  "ws_host": "cdn.example.com",
  "verify": "system"
}
```

The WebSocket client offers only the `http/1.1` ALPN protocol, so a proxy or CDN does not select HTTP/2 for the upgrade request.

Example nginx location (inside the TLS server block for `cdn.example.com`):

```nginx
location /assets/8f3c1a9d/ws {
    proxy_pass http://127.0.0.1:8080;
    proxy_http_version 1.1;
    proxy_set_header Upgrade $http_upgrade;
    proxy_set_header Connection "upgrade";
    proxy_set_header Host $host;
    proxy_read_timeout 3600s;
}
location / {
    root /var/www/decoy;
}
```

On the wire, the CDN sees TLS for its own domain and an ordinary WebSocket. The Parvaz handshake and encryption run inside WebSocket binary messages, so the CDN does not get the keys. Check that your CDN or hosting provider permits WebSocket proxying. A CDN can see connection metadata and traffic volume even though it cannot read the payload.

### Decoy and header parity

The built-in HTTP server on the direct TLS listener speaks HTTP/1.1 only. If you need the decoy to behave exactly like a normal HTTPS site (HTTP/2, real headers, caching, and so on), terminate TLS at nginx or Caddy and forward the WebSocket path to `ws_listen`. Probers then see that reverse proxy, not the Go HTTP server.

### Operations

- Use one user entry per person. Remove the entry and restart the server to revoke access.
- Keep `server.json` and `key.pem` readable only by the server operator. Do not commit real keys or certificates; `.gitignore` excludes local PEM files and local configs under `examples/`. The setup page writes `server.json` with mode `600`.
- Parvaz does not log destinations or user names. Your reverse proxy or CDN may keep logs; review its policy.
- Rotate server IP addresses and domains when they become blocked. Share connection details through a channel your users can reach.

## Tests

`go test ./...` starts real servers and clients on localhost. It covers:

- TLS and WebSocket-over-TLS transports, with uTLS Chrome fingerprint, a pin check, and an SNI that differs from the certificate name.
- WebSocket through the plain `ws_listen` endpoint behind a TLS reverse proxy that offers HTTP/2.
- SOCKS5 TCP CONNECT with server-side domain resolution.
- TCP half-close: the client sends EOF, then reads the reply.
- SOCKS5 UDP ASSOCIATE through the encrypted stream.
- Active-probe behavior: an HTTP GET gets the decoy page; an unauthenticated binary prefix gets HTTP 400; a wrong PSK cannot open a stream.
- Handshake unit tests: round trip, wrong PSK rejection, tampered server challenge rejection, and padding buckets.

The tests cover IPv4 UDP on macOS. IPv6 UDP depends on the operating system's dual-stack UDP behavior and is not tested.

## Limits and threat model

Parvaz is not a magic invisibility layer. It raises the cost of several common DPI and probing methods. It does not defeat every adversary.

- **Not a full L3 VPN.** It is a SOCKS5 proxy protocol, like the proxy modes of VLESS, VMess, Shadowsocks, and Hysteria2. Applications must use the local SOCKS5 endpoint. There is no TUN device or system-wide capture in this repository.
- **TCP transport only.** Parvaz does not use QUIC or raw UDP as its transport, because UDP is often throttled or blocked in Russia and Iran. UDP payloads are carried inside the TCP tunnel through SOCKS5 UDP ASSOCIATE. This means UDP over Parvaz inherits TCP's latency and head-of-line blocking.
- **SNI is still visible.** Parvaz does not implement ECH, REALITY's certificate borrowing, or encrypted ClientHello. With SNI imitation, the TLS certificate does not match the SNI; a DPI that checks this can tell. With WebSocket on your own domain, the SNI and certificate match, but the domain can be blocked by name or IP.
- **Traffic analysis remains.** Padding hides payload sizes inside coarse size classes. Timing, direction, total volume, flow correlation, and long-lived high-bandwidth tunnels are still observable. This is not an anonymity network like Tor.
- **The server sees destinations.** The server decrypts the SOCKS requests and connects to the requested targets. It does not see TLS or other end-to-end encrypted payloads inside those connections. The code avoids destination logging, but a modified server or a reverse proxy in front could log metadata.
- **Active probing protection depends on the PSK and path.** Anyone with a valid `key_id` and `psk` can probe the server. A leaked WebSocket path also lets a prober reach the WebSocket endpoint, though it still cannot authenticate. Use a long random path and rotate credentials if they leak.
- **Clocks must be close.** Both handshakes accept at most 5 minutes of clock skew.
- **No formal audit.** The cryptography uses standard primitives (X25519, HKDF-SHA256, AES-256-GCM, XChaCha20-Poly1305) through Go and `x/crypto`, but the composition is new and has not been reviewed by third parties.
- **One PSK per user, no 0-RTT.** Every new tunnel does a full X25519 handshake. Forward secrecy is per session. There is no replay cache because each handshake uses fresh ephemeral keys on both sides.

## Layout

```
cmd/parvaz/            CLI: server, client, keygen, pin, cert, setup
internal/protocol/     handshake, key schedule, encrypted padded records
internal/client/       uTLS dialer, WebSocket upgrade, yamux session, SOCKS opener
internal/server/       TLS listener, decoy HTTP, WebSocket endpoint, stream handling
internal/socks/        SOCKS5 proxy and address/UDP helpers
internal/wsstream/     WebSocket net.Conn adapter
internal/muxutil/      yamux settings
internal/config/       JSON config and key decoding
internal/certutil/     self-signed certificates and SPKI pins
internal/setup/        setup web page, config writer, server process manager
docs/PROTOCOL.md       wire format and protocol details
examples/              example configs and decoy page
install.sh             server installer that opens the setup web page
```
