package protocol

import (
	"bytes"
	"crypto/rand"
	"errors"
	"io"
	"net"
	"testing"
	"time"
)

func testKeys(t *testing.T) (keyID, psk, wrongPSK []byte) {
	t.Helper()
	keyID = make([]byte, KeyIDSize)
	psk = make([]byte, PSKSize)
	wrongPSK = make([]byte, PSKSize)
	for _, b := range [][]byte{keyID, psk, wrongPSK} {
		if _, err := rand.Read(b); err != nil {
			t.Fatal(err)
		}
	}
	return keyID, psk, wrongPSK
}

func TestHandshakeAndStream(t *testing.T) {
	keyID, psk, _ := testKeys(t)
	clientConn, serverConn := net.Pipe()
	defer clientConn.Close()
	defer serverConn.Close()
	_ = clientConn.SetDeadline(time.Now().Add(5 * time.Second))
	_ = serverConn.SetDeadline(time.Now().Add(5 * time.Second))

	serverErr := make(chan error, 1)
	go func() {
		secure, err := ServerHandshake(serverConn, func(id []byte) ([]byte, bool) {
			if bytes.Equal(id, keyID) {
				return psk, true
			}
			return nil, false
		})
		if err != nil {
			serverErr <- err
			return
		}
		buf := make([]byte, 5)
		_, err = io.ReadFull(secure, buf)
		if err == nil {
			_, err = secure.Write(buf)
		}
		serverErr <- err
	}()

	secure, err := ClientHandshake(clientConn, keyID, psk, true)
	if err != nil {
		t.Fatalf("client handshake: %v", err)
	}
	if _, err := secure.Write([]byte("hello")); err != nil {
		t.Fatalf("write: %v", err)
	}
	got := make([]byte, 5)
	if _, err := io.ReadFull(secure, got); err != nil {
		t.Fatalf("read: %v", err)
	}
	if string(got) != "hello" {
		t.Fatalf("got %q, want hello", got)
	}
	if err := <-serverErr; err != nil {
		t.Fatalf("server: %v", err)
	}
}

func TestServerRejectsWrongPSK(t *testing.T) {
	keyID, psk, wrongPSK := testKeys(t)
	clientConn, serverConn := net.Pipe()
	defer clientConn.Close()
	defer serverConn.Close()
	_ = clientConn.SetDeadline(time.Now().Add(5 * time.Second))
	_ = serverConn.SetDeadline(time.Now().Add(5 * time.Second))

	serverErr := make(chan error, 1)
	go func() {
		_, err := ServerHandshake(serverConn, func([]byte) ([]byte, bool) { return psk, true })
		_ = serverConn.Close()
		serverErr <- err
	}()

	_, clientErr := ClientHandshake(clientConn, keyID, wrongPSK, true)
	if clientErr == nil {
		t.Fatal("client handshake unexpectedly succeeded with the wrong PSK")
	}
	select {
	case err := <-serverErr:
		if !errors.Is(err, ErrRejected) {
			t.Fatalf("server error = %v, want ErrRejected", err)
		}
	case <-time.After(3 * time.Second):
		t.Fatal("server handshake did not return")
	}
}

func TestTamperedChallengeIsRejected(t *testing.T) {
	keyID, psk, _ := testKeys(t)
	clientEnd, mitmClient := net.Pipe()
	mitmServer, serverEnd := net.Pipe()
	defer clientEnd.Close()
	defer serverEnd.Close()
	deadline := time.Now().Add(5 * time.Second)
	_ = clientEnd.SetDeadline(deadline)
	_ = serverEnd.SetDeadline(deadline)
	_ = mitmClient.SetDeadline(deadline)
	_ = mitmServer.SetDeadline(deadline)

	go func() {
		_, _ = ServerHandshake(serverEnd, func([]byte) ([]byte, bool) { return psk, true })
		_ = serverEnd.Close()
	}()
	go func() {
		init := make([]byte, initPacketSize)
		if _, err := io.ReadFull(mitmClient, init); err != nil {
			return
		}
		if _, err := mitmServer.Write(init); err != nil {
			return
		}
		challenge := make([]byte, challengePacketSize)
		if _, err := io.ReadFull(mitmServer, challenge); err != nil {
			return
		}
		challenge[len(challenge)-1] ^= 0x01
		_, _ = mitmClient.Write(challenge)
		_ = mitmClient.Close()
		_ = mitmServer.Close()
	}()

	if _, err := ClientHandshake(clientEnd, keyID, psk, true); err == nil {
		t.Fatal("client accepted a tampered challenge")
	}
}

func TestPaddedLength(t *testing.T) {
	cases := []struct{ need, want int }{
		{3, 128}, {128, 128}, {129, 256}, {257, 512},
		{1025, 2048}, {4097, 8192}, {8192, 8192},
	}
	for _, c := range cases {
		if got := paddedLength(c.need); got != c.want {
			t.Errorf("paddedLength(%d) = %d, want %d", c.need, got, c.want)
		}
	}
}
