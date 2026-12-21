package protocol

import (
	"crypto/aes"
	"crypto/cipher"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"math"
	"net"
	"sync"
	"time"
)

// Frames are padded to one of these encrypted plaintext sizes. Keeping the
// largest bucket below 16 KiB lets one frame fit in one TLS record.
var buckets = [...]int{128, 256, 512, 1024, 2048, 4096, 8192}

const (
	maxFramePlain = 8192
	maxFrameData  = maxFramePlain - 2
	authTagSize   = 16
)

// SecureConn is an encrypted, padded, length-delimited byte stream. It is
// carried by TLS (or by a WebSocket over TLS), so there is no second AEAD
// layer visible on the wire. Each direction uses its own key and counter.
type SecureConn struct {
	conn net.Conn
	send cipher.AEAD
	recv cipher.AEAD
	pad  bool

	wmu       sync.Mutex
	rmu       sync.Mutex
	sendNonce uint64
	recvNonce uint64
	readBuf   []byte
}

// NewSecureConn wraps conn with separate keys for sending and receiving.
func NewSecureConn(conn net.Conn, sendKey, recvKey []byte, pad bool) (*SecureConn, error) {
	sendBlock, err := aes.NewCipher(sendKey)
	if err != nil {
		return nil, err
	}
	recvBlock, err := aes.NewCipher(recvKey)
	if err != nil {
		return nil, err
	}
	sendAEAD, err := cipher.NewGCM(sendBlock)
	if err != nil {
		return nil, err
	}
	recvAEAD, err := cipher.NewGCM(recvBlock)
	if err != nil {
		return nil, err
	}
	return &SecureConn{
		conn: conn,
		send: sendAEAD,
		recv: recvAEAD,
		pad:  pad,
	}, nil
}

// Read returns decrypted stream bytes from the next frame as needed.
func (s *SecureConn) Read(p []byte) (int, error) {
	if len(p) == 0 {
		return 0, nil
	}
	s.rmu.Lock()
	defer s.rmu.Unlock()
	for len(s.readBuf) == 0 {
		if err := s.readFrameLocked(); err != nil {
			return 0, err
		}
	}
	n := copy(p, s.readBuf)
	s.readBuf = s.readBuf[n:]
	return n, nil
}

// Write splits p into frames of at most 8190 bytes and writes each frame.
// A single Write call never interleaves its frames with another Write call.
func (s *SecureConn) Write(p []byte) (int, error) {
	if len(p) == 0 {
		return 0, nil
	}
	s.wmu.Lock()
	defer s.wmu.Unlock()
	total := 0
	for len(p) > 0 {
		n := len(p)
		if n > maxFrameData {
			n = maxFrameData
		}
		if err := s.writeFrameLocked(p[:n]); err != nil {
			return total, err
		}
		total += n
		p = p[n:]
	}
	return total, nil
}

func (s *SecureConn) writeFrameLocked(data []byte) error {
	need := 2 + len(data)
	plainLen := need
	if s.pad {
		plainLen = paddedLength(need)
	}
	plain := make([]byte, plainLen)
	binary.BigEndian.PutUint16(plain[:2], uint16(len(data)))
	copy(plain[2:], data)

	cipherLen := plainLen + authTagSize
	frame := make([]byte, 2+cipherLen)
	binary.BigEndian.PutUint16(frame[:2], uint16(cipherLen))

	nonce := s.nextSendNonce()
	if nonce == nil {
		return errors.New("parvaz: send nonce space exhausted")
	}
	ct := s.send.Seal(frame[2:2], nonce, plain, frame[:2])
	frame = frame[:2+len(ct)]
	return writeFull(s.conn, frame)
}

func (s *SecureConn) readFrameLocked() error {
	var hdr [2]byte
	if _, err := io.ReadFull(s.conn, hdr[:]); err != nil {
		return err
	}
	cipherLen := int(binary.BigEndian.Uint16(hdr[:]))
	if cipherLen < 2+authTagSize || cipherLen > maxFramePlain+authTagSize {
		return fmt.Errorf("parvaz: invalid frame length %d", cipherLen)
	}
	ct := make([]byte, cipherLen)
	if _, err := io.ReadFull(s.conn, ct); err != nil {
		return err
	}
	nonce := s.nextRecvNonce()
	if nonce == nil {
		return errors.New("parvaz: receive nonce space exhausted")
	}
	// Reuse ct's storage for the plaintext.
	plain, err := s.recv.Open(ct[:0], nonce, ct, hdr[:])
	if err != nil {
		return fmt.Errorf("parvaz: frame authentication failed: %w", err)
	}
	if len(plain) < 2 {
		return errors.New("parvaz: short frame")
	}
	n := int(binary.BigEndian.Uint16(plain[:2]))
	if n > len(plain)-2 {
		return errors.New("parvaz: frame length exceeds payload")
	}
	s.readBuf = plain[2 : 2+n]
	return nil
}

func (s *SecureConn) nextSendNonce() []byte {
	if s.sendNonce == math.MaxUint64 {
		return nil
	}
	nonce := make([]byte, 12)
	binary.BigEndian.PutUint64(nonce[4:], s.sendNonce)
	s.sendNonce++
	return nonce
}

func (s *SecureConn) nextRecvNonce() []byte {
	if s.recvNonce == math.MaxUint64 {
		return nil
	}
	nonce := make([]byte, 12)
	binary.BigEndian.PutUint64(nonce[4:], s.recvNonce)
	s.recvNonce++
	return nonce
}

func paddedLength(need int) int {
	for _, b := range buckets {
		if need <= b {
			return b
		}
	}
	return maxFramePlain
}

// Close closes the underlying connection.
func (s *SecureConn) Close() error { return s.conn.Close() }

// LocalAddr returns the local address of the underlying connection.
func (s *SecureConn) LocalAddr() net.Addr { return s.conn.LocalAddr() }

// RemoteAddr returns the remote address of the underlying connection.
func (s *SecureConn) RemoteAddr() net.Addr { return s.conn.RemoteAddr() }

// SetDeadline sets the read and write deadlines on the underlying connection.
func (s *SecureConn) SetDeadline(t time.Time) error { return s.conn.SetDeadline(t) }

// SetReadDeadline sets the read deadline on the underlying connection.
func (s *SecureConn) SetReadDeadline(t time.Time) error { return s.conn.SetReadDeadline(t) }

// SetWriteDeadline sets the write deadline on the underlying connection.
func (s *SecureConn) SetWriteDeadline(t time.Time) error { return s.conn.SetWriteDeadline(t) }
