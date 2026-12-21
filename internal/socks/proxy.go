package socks

import (
	"context"
	"io"
	"net"
	"sync/atomic"
	"time"
)

// StreamOpener opens one proxied stream to the Parvaz server.
type StreamOpener interface {
	OpenStream(ctx context.Context) (net.Conn, error)
}

const requestTimeout = 30 * time.Second

// Serve accepts SOCKS5 connections on ln until ln is closed.
func Serve(ln net.Listener, opener StreamOpener) error {
	for {
		conn, err := ln.Accept()
		if err != nil {
			return err
		}
		go handleConn(conn, opener)
	}
}

func handleConn(local net.Conn, opener StreamOpener) {
	defer local.Close()
	_ = local.SetDeadline(time.Now().Add(requestTimeout))

	// Greeting: VER, NMETHODS, METHODS.
	var head [2]byte
	if _, err := io.ReadFull(local, head[:]); err != nil || head[0] != Version {
		return
	}
	methods := make([]byte, int(head[1]))
	if _, err := io.ReadFull(local, methods); err != nil {
		return
	}
	ok := false
	for _, m := range methods {
		if m == 0 {
			ok = true
			break
		}
	}
	if !ok {
		_, _ = local.Write([]byte{Version, 0xff})
		return
	}
	if _, err := local.Write([]byte{Version, 0x00}); err != nil {
		return
	}

	// Request: VER, CMD, RSV, ATYP, DST.ADDR, DST.PORT.
	var req [3]byte
	if _, err := io.ReadFull(local, req[:]); err != nil || req[0] != Version || req[2] != 0 {
		return
	}
	cmd := req[1]
	host, port, _, err := ReadDest(local)
	if err != nil {
		_ = sendReply(local, RepGeneralFailure, nil, 0)
		return
	}

	switch cmd {
	case CmdConnect:
		handleConnect(local, opener, host, port)
	case CmdUDPAssociate:
		handleUDPAssociate(local, opener)
	default:
		_ = sendReply(local, RepNotAllowed, nil, 0)
	}
}

func handleConnect(local net.Conn, opener StreamOpener, host string, port uint16) {
	ctx, cancel := context.WithTimeout(context.Background(), requestTimeout)
	defer cancel()

	stream, err := opener.OpenStream(ctx)
	if err != nil {
		_ = sendReply(local, RepGeneralFailure, nil, 0)
		return
	}
	defer stream.Close()

	req, err := AppendDest([]byte{StreamTCP}, host, port)
	if err != nil {
		_ = sendReply(local, RepGeneralFailure, nil, 0)
		return
	}
	if _, err := stream.Write(req); err != nil {
		_ = sendReply(local, RepGeneralFailure, nil, 0)
		return
	}
	var status [1]byte
	if _, err := io.ReadFull(stream, status[:]); err != nil {
		_ = sendReply(local, RepGeneralFailure, nil, 0)
		return
	}
	if status[0] != 0 {
		_ = sendReply(local, status[0], nil, 0)
		return
	}
	// The per-request deadline must not kill a long-lived proxied connection.
	_ = stream.SetDeadline(time.Time{})
	_ = local.SetDeadline(time.Time{})
	if err := sendReply(local, RepSuccess, nil, 0); err != nil {
		return
	}
	Relay(local, stream)
}

func handleUDPAssociate(local net.Conn, opener StreamOpener) {
	udp, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1), Port: 0})
	if err != nil {
		_ = sendReply(local, RepGeneralFailure, nil, 0)
		return
	}
	defer udp.Close()

	ctx, cancel := context.WithTimeout(context.Background(), requestTimeout)
	defer cancel()
	stream, err := opener.OpenStream(ctx)
	if err != nil {
		_ = sendReply(local, RepGeneralFailure, nil, 0)
		return
	}
	defer stream.Close()

	if _, err := stream.Write([]byte{StreamUDP}); err != nil {
		_ = sendReply(local, RepGeneralFailure, nil, 0)
		return
	}
	var status [1]byte
	if _, err := io.ReadFull(stream, status[:]); err != nil || status[0] != 0 {
		_ = sendReply(local, RepGeneralFailure, nil, 0)
		return
	}
	_ = stream.SetDeadline(time.Time{})
	_ = local.SetDeadline(time.Time{})

	relayPort := udp.LocalAddr().(*net.UDPAddr).Port
	if err := sendReply(local, RepSuccess, net.IPv4(127, 0, 0, 1), relayPort); err != nil {
		return
	}

	// RFC 1928: the association lives while the TCP control connection is open.
	go func() {
		_, _ = io.Copy(io.Discard, local)
		_ = udp.Close()
		_ = stream.Close()
	}()

	var clientAddr atomic.Pointer[net.UDPAddr]

	// Outbound datagrams: local client -> server.
	go func() {
		buf := make([]byte, MaxPacket)
		for {
			n, addr, err := udp.ReadFromUDP(buf)
			if err != nil {
				return
			}
			cur := clientAddr.Load()
			if cur == nil {
				// Remember the first sender; other local processes cannot
				// inject datagrams into this association.
				if !clientAddr.CompareAndSwap(nil, addr) {
					cur = clientAddr.Load()
				}
			}
			if cur != nil && !sameUDPAddr(addr, cur) {
				continue
			}
			if err := WritePacket(stream, buf[:n]); err != nil {
				_ = udp.Close()
				_ = stream.Close()
				return
			}
		}
	}()

	// Inbound datagrams: server -> local client.
	for {
		packet, err := ReadPacket(stream, MaxPacket)
		if err != nil {
			return
		}
		if len(packet) == 0 {
			continue
		}
		if addr := clientAddr.Load(); addr != nil {
			_, _ = udp.WriteToUDP(packet, addr)
		}
	}
}

func sameUDPAddr(a, b *net.UDPAddr) bool {
	return a != nil && b != nil && a.Port == b.Port && a.IP.Equal(b.IP)
}

func sendReply(w io.Writer, rep byte, ip net.IP, port int) error {
	addr := []byte{Version, rep, 0, AtypIPv4, 0, 0, 0, 0, 0, 0}
	if ip4 := ip.To4(); ip4 != nil {
		copy(addr[4:8], ip4)
		addr[8] = byte(port >> 8)
		addr[9] = byte(port)
	}
	_, err := w.Write(addr)
	return err
}

// Relay copies bytes in both directions. A clean EOF on one side only closes
// that write half, so request/response protocols that half-close still work.
func Relay(a, b net.Conn) {
	done := make(chan struct{}, 2)
	go relayHalf(b, a, done)
	go relayHalf(a, b, done)
	<-done
	<-done
}

func relayHalf(dst, src net.Conn, done chan<- struct{}) {
	_, err := io.Copy(dst, src)
	if err != nil {
		_ = dst.Close()
		_ = src.Close()
	} else {
		closeWrite(dst)
	}
	done <- struct{}{}
}

type closeWriter interface {
	CloseWrite() error
}

func closeWrite(c net.Conn) {
	if cw, ok := c.(closeWriter); ok {
		_ = cw.CloseWrite()
		return
	}
	// A yamux Stream has no CloseWrite. Its Close sends FIN and keeps reads
	// open, which is exactly the half-close we need.
	_ = c.Close()
}
