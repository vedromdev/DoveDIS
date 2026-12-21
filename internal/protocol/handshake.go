// Package protocol implements the Parvaz authenticated handshake and the
// encrypted, padded record stream that carries the multiplexer.
package protocol

import (
	"crypto/aes"
	"crypto/cipher"
	"crypto/ecdh"
	"crypto/rand"
	"crypto/sha256"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"net"
	"time"

	"golang.org/x/crypto/chacha20poly1305"
	"golang.org/x/crypto/hkdf"
)

const (
	// KeyIDSize is the size of the public key identifier.
	KeyIDSize = 8
	// PSKSize is the size of the pre-shared key.
	PSKSize = 32
	// TimestampTolerance is the accepted clock skew for both handshake halves.
	TimestampTolerance = 5 * time.Minute

	initPlainSize       = 1 + 1 + 8 + 16 + 32
	initCipherSize      = initPlainSize + 16
	initPacketSize      = KeyIDSize + chacha20poly1305.NonceSizeX + initCipherSize
	sRandSize           = 32
	challengePlainSize  = 1 + 8
	challengePacketSize = 32 + sRandSize + challengePlainSize + 16

	initLabel      = "parvaz/v1/init"
	challengeLabel = "parvaz/v1/challenge"
	c2sLabel       = "parvaz/v1/c2s"
	s2cLabel       = "parvaz/v1/s2c"
)

// ErrRejected means the first packet did not authenticate. Callers must treat
// the peer as an ordinary web client, not as a Parvaz client.
var ErrRejected = errors.New("parvaz: handshake rejected")

// ClientHandshake authenticates the server and derives fresh traffic keys.
// It runs inside TLS or inside a WebSocket over TLS.
func ClientHandshake(conn net.Conn, keyID, psk []byte, pad bool) (*SecureConn, error) {
	if len(keyID) != KeyIDSize || len(psk) != PSKSize {
		return nil, fmt.Errorf("parvaz: key_id must be %d bytes and psk must be %d bytes", KeyIDSize, PSKSize)
	}

	initAEAD, err := chacha20poly1305.NewX(hkdfKey(psk, keyID, initLabel))
	if err != nil {
		return nil, err
	}
	cPriv, err := ecdh.X25519().GenerateKey(rand.Reader)
	if err != nil {
		return nil, err
	}
	cRand := make([]byte, 16)
	if _, err := rand.Read(cRand); err != nil {
		return nil, err
	}
	initNonce := make([]byte, chacha20poly1305.NonceSizeX)
	if _, err := rand.Read(initNonce); err != nil {
		return nil, err
	}

	plain := make([]byte, initPlainSize)
	plain[0] = 1
	if pad {
		plain[1] = 1
	}
	binary.BigEndian.PutUint64(plain[2:10], uint64(time.Now().Unix()))
	copy(plain[10:26], cRand)
	copy(plain[26:58], cPriv.PublicKey().Bytes())

	packet := make([]byte, 0, initPacketSize)
	packet = append(packet, keyID...)
	packet = append(packet, initNonce...)
	packet = initAEAD.Seal(packet, initNonce, plain, initAAD(keyID))
	if err := writeFull(conn, packet); err != nil {
		return nil, fmt.Errorf("parvaz: send init: %w", err)
	}

	resp := make([]byte, challengePacketSize)
	if _, err := io.ReadFull(conn, resp); err != nil {
		return nil, fmt.Errorf("parvaz: read challenge: %w", err)
	}
	sPubBytes := resp[:32]
	sRand := resp[32:64]
	challengeCT := resp[64:]

	sPub, err := ecdh.X25519().NewPublicKey(sPubBytes)
	if err != nil {
		return nil, fmt.Errorf("parvaz: bad server key: %w", err)
	}
	ss, err := cPriv.ECDH(sPub)
	if err != nil {
		return nil, fmt.Errorf("parvaz: key agreement failed: %w", err)
	}

	h := sha256.New()
	h.Write(packet)
	h.Write(sPubBytes)
	h.Write(sRand)
	transcript := h.Sum(nil)

	prk := handshakePRK(ss, psk, cRand, sRand)
	block, err := aes.NewCipher(hkdfExpand(prk, challengeLabel, transcript))
	if err != nil {
		return nil, err
	}
	challengeAEAD, err := cipher.NewGCM(block)
	if err != nil {
		return nil, err
	}
	plainChallenge, err := challengeAEAD.Open(nil, make([]byte, challengeAEAD.NonceSize()), challengeCT, transcript)
	if err != nil || len(plainChallenge) != challengePlainSize || plainChallenge[0] != 2 {
		return nil, errors.New("parvaz: server authentication failed")
	}
	if !timestampOK(int64(binary.BigEndian.Uint64(plainChallenge[1:])), time.Now()) {
		return nil, errors.New("parvaz: server clock is outside the allowed skew")
	}

	sendKey := hkdfExpand(prk, c2sLabel, transcript)
	recvKey := hkdfExpand(prk, s2cLabel, transcript)
	return NewSecureConn(conn, sendKey, recvKey, pad)
}

// ServerHandshake reads the first packet and replies only if it authenticates.
// On any failure it returns an error wrapping ErrRejected and writes nothing.
func ServerHandshake(conn net.Conn, lookup func(keyID []byte) ([]byte, bool)) (*SecureConn, error) {
	packet := make([]byte, initPacketSize)
	if _, err := io.ReadFull(conn, packet); err != nil {
		return nil, fmt.Errorf("%w: short init: %v", ErrRejected, err)
	}
	keyID := packet[:KeyIDSize]
	nonce := packet[KeyIDSize : KeyIDSize+chacha20poly1305.NonceSizeX]
	ct := packet[KeyIDSize+chacha20poly1305.NonceSizeX:]

	psk, ok := lookup(keyID)
	if !ok || len(psk) != PSKSize {
		return nil, ErrRejected
	}
	initAEAD, err := chacha20poly1305.NewX(hkdfKey(psk, keyID, initLabel))
	if err != nil {
		return nil, ErrRejected
	}
	plain, err := initAEAD.Open(nil, nonce, ct, initAAD(keyID))
	if err != nil || len(plain) != initPlainSize || plain[0] != 1 {
		return nil, ErrRejected
	}
	flags := plain[1]
	if flags&^byte(1) != 0 {
		return nil, ErrRejected
	}
	if !timestampOK(int64(binary.BigEndian.Uint64(plain[2:10])), time.Now()) {
		return nil, ErrRejected
	}
	cRand := plain[10:26]
	cPubBytes := plain[26:58]

	cPub, err := ecdh.X25519().NewPublicKey(cPubBytes)
	if err != nil {
		return nil, ErrRejected
	}
	sPriv, err := ecdh.X25519().GenerateKey(rand.Reader)
	if err != nil {
		return nil, ErrRejected
	}
	sRand := make([]byte, sRandSize)
	if _, err := rand.Read(sRand); err != nil {
		return nil, ErrRejected
	}
	ss, err := sPriv.ECDH(cPub)
	if err != nil {
		return nil, ErrRejected
	}
	sPubBytes := sPriv.PublicKey().Bytes()

	h := sha256.New()
	h.Write(packet)
	h.Write(sPubBytes)
	h.Write(sRand)
	transcript := h.Sum(nil)

	prk := handshakePRK(ss, psk, cRand, sRand)
	block, err := aes.NewCipher(hkdfExpand(prk, challengeLabel, transcript))
	if err != nil {
		return nil, ErrRejected
	}
	challengeAEAD, err := cipher.NewGCM(block)
	if err != nil {
		return nil, ErrRejected
	}
	plainChallenge := make([]byte, challengePlainSize)
	plainChallenge[0] = 2
	binary.BigEndian.PutUint64(plainChallenge[1:], uint64(time.Now().Unix()))
	challengeCT := challengeAEAD.Seal(nil, make([]byte, challengeAEAD.NonceSize()), plainChallenge, transcript)

	resp := make([]byte, 0, challengePacketSize)
	resp = append(resp, sPubBytes...)
	resp = append(resp, sRand...)
	resp = append(resp, challengeCT...)
	if err := writeFull(conn, resp); err != nil {
		return nil, fmt.Errorf("parvaz: send challenge: %w", err)
	}

	sendKey := hkdfExpand(prk, s2cLabel, transcript)
	recvKey := hkdfExpand(prk, c2sLabel, transcript)
	return NewSecureConn(conn, sendKey, recvKey, flags&1 != 0)
}

func initAAD(keyID []byte) []byte {
	aad := make([]byte, 0, len(initLabel)+len(keyID))
	aad = append(aad, initLabel...)
	aad = append(aad, keyID...)
	return aad
}

// hkdfKey derives a 32-byte key from a secret and salt with HKDF-SHA256.
func hkdfKey(secret, salt []byte, label string) []byte {
	return hkdfExpand(hkdf.Extract(sha256.New, secret, salt), label, nil)
}

// handshakePRK mixes the X25519 shared secret with the PSK, so both peers must
// know the PSK to derive any handshake or traffic key.
func handshakePRK(sharedSecret, psk, cRand, sRand []byte) []byte {
	ikm := make([]byte, 0, len(sharedSecret)+len(psk))
	ikm = append(ikm, sharedSecret...)
	ikm = append(ikm, psk...)
	salt := make([]byte, 0, len(cRand)+len(sRand))
	salt = append(salt, cRand...)
	salt = append(salt, sRand...)
	return hkdf.Extract(sha256.New, ikm, salt)
}

func hkdfExpand(prk []byte, label string, context []byte) []byte {
	info := make([]byte, 0, len(label)+len(context))
	info = append(info, label...)
	info = append(info, context...)
	out := make([]byte, 32)
	if _, err := io.ReadFull(hkdf.Expand(sha256.New, prk, info), out); err != nil {
		panic("parvaz: hkdf expand failed: " + err.Error())
	}
	return out
}

func timestampOK(ts int64, now time.Time) bool {
	diff := now.Unix() - ts
	if diff < 0 {
		diff = -diff
	}
	return diff <= int64(TimestampTolerance/time.Second)
}

func writeFull(w io.Writer, p []byte) error {
	for len(p) > 0 {
		n, err := w.Write(p)
		if err != nil {
			return err
		}
		if n <= 0 {
			return io.ErrShortWrite
		}
		p = p[n:]
	}
	return nil
}
