// Package server terminates Parvaz tunnels and serves a decoy HTTP site to
// everything that does not authenticate.
package server

import (
	"bufio"
	"bytes"
	"context"
	"crypto/tls"
	"errors"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/gorilla/websocket"
	"github.com/hashicorp/yamux"

	"parvaz/internal/config"
	"parvaz/internal/muxutil"
	"parvaz/internal/protocol"
	"parvaz/internal/socks"
	"parvaz/internal/wsstream"
)

const (
	handshakeTimeout  = 10 * time.Second
	streamReadTimeout = 15 * time.Second
)

// Server is a Parvaz server.
type Server struct {
	cfg         config.Server
	users       map[[protocol.KeyIDSize]byte][]byte
	wsPath      string
	dialTimeout time.Duration
	tlsConfig   *tls.Config
	decoy       http.Handler
	httpSrv     *http.Server
	upgrader    websocket.Upgrader
}

// New validates cfg, loads the certificate, and builds the server.
func New(cfg config.Server) (*Server, error) {
	if strings.TrimSpace(cfg.Listen) == "" {
		return nil, errors.New("server.listen is required")
	}
	if cfg.Cert == "" || cfg.Key == "" {
		return nil, errors.New("server.cert and server.key are required")
	}
	if len(cfg.Users) == 0 {
		return nil, errors.New("server.users must contain at least one user")
	}

	users := make(map[[protocol.KeyIDSize]byte][]byte, len(cfg.Users))
	for i, u := range cfg.Users {
		keyID, err := config.DecodeKey(u.KeyID, protocol.KeyIDSize, fmt.Sprintf("users[%d].key_id", i))
		if err != nil {
			return nil, err
		}
		psk, err := config.DecodeKey(u.PSK, protocol.PSKSize, fmt.Sprintf("users[%d].psk", i))
		if err != nil {
			return nil, err
		}
		var id [protocol.KeyIDSize]byte
		copy(id[:], keyID)
		if _, exists := users[id]; exists {
			return nil, fmt.Errorf("users[%d]: duplicate key_id", i)
		}
		users[id] = psk
	}

	cert, err := tls.LoadX509KeyPair(cfg.Cert, cfg.Key)
	if err != nil {
		return nil, fmt.Errorf("load TLS certificate: %w", err)
	}
	tlsConfig := &tls.Config{
		Certificates: []tls.Certificate{cert},
		MinVersion:   tls.VersionTLS13,
		MaxVersion:   tls.VersionTLS13,
		NextProtos:   []string{"http/1.1"},
	}

	wsPath := cfg.WSPath
	if wsPath == "" {
		wsPath = "/ws"
	}
	if !strings.HasPrefix(wsPath, "/") || strings.ContainsAny(wsPath, "?#") {
		return nil, errors.New("server.ws_path must start with '/' and must not contain '?' or '#'")
	}

	dialTimeout, err := config.ParseDuration(cfg.DialTimeout, 10*time.Second, "server.dial_timeout")
	if err != nil {
		return nil, err
	}
	decoy, err := newDecoy(cfg.DecoyRoot)
	if err != nil {
		return nil, err
	}

	s := &Server{
		cfg:         cfg,
		users:       users,
		wsPath:      wsPath,
		dialTimeout: dialTimeout,
		tlsConfig:   tlsConfig,
		decoy:       decoy,
		upgrader: websocket.Upgrader{
			CheckOrigin:     func(*http.Request) bool { return true },
			ReadBufferSize:  4096,
			WriteBufferSize: 4096,
		},
	}
	s.httpSrv = &http.Server{
		Handler:           http.HandlerFunc(s.routeHTTP),
		ReadHeaderTimeout: 10 * time.Second,
		IdleTimeout:       60 * time.Second,
		MaxHeaderBytes:    1 << 20,
		ErrorLog:          log.New(io.Discard, "", 0),
	}
	return s, nil
}

// WSPath returns the effective WebSocket path.
func (s *Server) WSPath() string { return s.wsPath }

// ServeTLS accepts TLS connections on ln until ln is closed. Authenticated
// clients switch to the Parvaz protocol; everything else reaches the decoy
// HTTP server (including the optional WebSocket endpoint).
func (s *Server) ServeTLS(ln net.Listener) error {
	httpLn := newChanListener(ln.Addr())
	go func() { _ = s.httpSrv.Serve(httpLn) }()
	defer httpLn.Close()

	for {
		raw, err := ln.Accept()
		if err != nil {
			return err
		}
		go s.handleTLS(raw, httpLn)
	}
}

// ServeWS serves the decoy site and the WebSocket endpoint over plain HTTP.
// Put it behind a TLS reverse proxy or CDN; it is never a direct client entry
// point because the PSK handshake still protects it end to end.
func (s *Server) ServeWS(ln net.Listener) error {
	return s.httpSrv.Serve(ln)
}

func (s *Server) handleTLS(raw net.Conn, httpLn *chanListener) {
	conn := tls.Server(raw, s.tlsConfig)
	_ = conn.SetReadDeadline(time.Now().Add(handshakeTimeout))
	br := bufio.NewReader(conn)
	prefix, err := br.Peek(4)
	if err != nil {
		_ = conn.Close()
		return
	}
	bc := &bufferedConn{Conn: conn, r: br}

	if isHTTPMethod(prefix) {
		_ = conn.SetReadDeadline(time.Time{})
		if !httpLn.enqueue(bc) {
			_ = conn.Close()
		}
		return
	}

	secure, err := protocol.ServerHandshake(bc, s.lookup)
	if err != nil {
		if errors.Is(err, protocol.ErrRejected) {
			_, _ = bc.Write(badRequestResponse)
		}
		_ = conn.Close()
		return
	}
	_ = conn.SetDeadline(time.Time{})
	s.serveSession(secure)
}

func (s *Server) routeHTTP(w http.ResponseWriter, r *http.Request) {
	if r.URL.Path == s.wsPath && websocket.IsWebSocketUpgrade(r) {
		s.handleWS(w, r)
		return
	}
	s.decoy.ServeHTTP(w, r)
}

func (s *Server) handleWS(w http.ResponseWriter, r *http.Request) {
	ws, err := s.upgrader.Upgrade(w, r, nil)
	if err != nil {
		return
	}
	wsc := wsstream.New(ws)
	_ = wsc.SetDeadline(time.Now().Add(handshakeTimeout))
	secure, err := protocol.ServerHandshake(wsc, s.lookup)
	if err != nil {
		_ = ws.Close()
		return
	}
	_ = wsc.SetDeadline(time.Time{})
	s.serveSession(secure)
}

func (s *Server) lookup(keyID []byte) ([]byte, bool) {
	if len(keyID) != protocol.KeyIDSize {
		return nil, false
	}
	var id [protocol.KeyIDSize]byte
	copy(id[:], keyID)
	psk, ok := s.users[id]
	return psk, ok
}

func (s *Server) serveSession(conn net.Conn) {
	sess, err := yamux.Server(conn, muxutil.Config())
	if err != nil {
		_ = conn.Close()
		return
	}
	defer sess.Close()
	for {
		stream, err := sess.AcceptStream()
		if err != nil {
			return
		}
		go s.handleStream(stream)
	}
}

func (s *Server) handleStream(stream *yamux.Stream) {
	defer stream.Close()
	_ = stream.SetReadDeadline(time.Now().Add(streamReadTimeout))

	var cmd [1]byte
	if _, err := io.ReadFull(stream, cmd[:]); err != nil {
		return
	}
	switch cmd[0] {
	case socks.StreamTCP:
		s.handleTCPStream(stream)
	case socks.StreamUDP:
		if _, err := stream.Write([]byte{socks.RepSuccess}); err != nil {
			return
		}
		_ = stream.SetReadDeadline(time.Time{})
		s.serveUDP(stream)
	}
}

func (s *Server) handleTCPStream(stream *yamux.Stream) {
	host, port, _, err := socks.ReadDest(stream)
	if err != nil {
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), s.dialTimeout)
	defer cancel()
	target, err := (&net.Dialer{}).DialContext(ctx, "tcp", net.JoinHostPort(host, strconv.Itoa(int(port))))
	if err != nil {
		_, _ = stream.Write([]byte{socks.RepGeneralFailure})
		return
	}
	defer target.Close()
	_ = stream.SetReadDeadline(time.Time{})
	if _, err := stream.Write([]byte{socks.RepSuccess}); err != nil {
		return
	}
	socks.Relay(target, stream)
}

func (s *Server) serveUDP(stream net.Conn) {
	udp, err := net.ListenUDP("udp", &net.UDPAddr{Port: 0})
	if err != nil {
		return
	}
	defer udp.Close()

	// Remember which target IPs the client sent to. Replies from other IPs
	// are dropped, so outside packets cannot be injected into the tunnel.
	var allowedMu sync.Mutex
	allowed := make(map[string]struct{})

	done := make(chan struct{}, 2)

	// Client -> targets.
	go func() {
		defer func() { done <- struct{}{} }()
		for {
			packet, err := socks.ReadPacket(stream, socks.MaxPacket)
			if err != nil {
				_ = udp.Close()
				return
			}
			host, port, payload, err := socks.ParseUDPDatagram(packet)
			if err != nil {
				continue
			}
			addr, err := net.ResolveUDPAddr("udp", net.JoinHostPort(host, strconv.Itoa(int(port))))
			if err != nil {
				continue
			}
			allowedMu.Lock()
			allowed[ipKey(addr.IP)] = struct{}{}
			allowedMu.Unlock()
			_, _ = udp.WriteToUDP(payload, addr)
		}
	}()

	// Targets -> client.
	go func() {
		defer func() { done <- struct{}{} }()
		buf := make([]byte, socks.MaxPacket)
		for {
			n, src, err := udp.ReadFromUDP(buf)
			if err != nil {
				_ = stream.Close()
				return
			}
			if src == nil {
				continue
			}
			allowedMu.Lock()
			_, ok := allowed[ipKey(src.IP)]
			allowedMu.Unlock()
			if !ok {
				continue
			}
			out, err := socks.AppendUDPDatagram(nil, src.IP.String(), uint16(src.Port), buf[:n])
			if err != nil || len(out) > socks.MaxPacket {
				continue
			}
			if err := socks.WritePacket(stream, out); err != nil {
				_ = udp.Close()
				return
			}
		}
	}()

	<-done
	_ = udp.Close()
	_ = stream.Close()
}

func ipKey(ip net.IP) string {
	if v4 := ip.To4(); v4 != nil {
		return v4.String()
	}
	if v6 := ip.To16(); v6 != nil {
		return v6.String()
	}
	return ip.String()
}

var httpMethods = [][]byte{
	[]byte("GET "), []byte("POST"), []byte("HEAD"), []byte("PUT "),
	[]byte("OPTI"), []byte("CONN"), []byte("TRAC"), []byte("PATC"), []byte("DELE"),
}

func isHTTPMethod(prefix []byte) bool {
	for _, m := range httpMethods {
		if bytes.Equal(prefix, m) {
			return true
		}
	}
	return false
}

const badRequestBody = "<!DOCTYPE html><html><head><title>400 Bad Request</title></head><body><center><h1>400 Bad Request</h1></center></body></html>"

var badRequestResponse = []byte(fmt.Sprintf(
	"HTTP/1.1 400 Bad Request\r\nContent-Type: text/html\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s",
	len(badRequestBody), badRequestBody,
))
