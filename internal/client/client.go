// Package client dials a Parvaz server and exposes a local SOCKS5 proxy.
package client

import (
	"context"
	"crypto/sha256"
	"crypto/subtle"
	"crypto/x509"
	"errors"
	"fmt"
	"net"
	"net/http"
	"net/url"
	"strings"
	"sync"
	"time"

	"github.com/gorilla/websocket"
	"github.com/hashicorp/yamux"
	utls "github.com/refraction-networking/utls"

	"parvaz/internal/config"
	"parvaz/internal/muxutil"
	"parvaz/internal/protocol"
	"parvaz/internal/socks"
	"parvaz/internal/wsstream"
)

const (
	protocolHandshakeTimeout = 10 * time.Second
	chromeUserAgent          = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
)

// Client is a Parvaz client with one lazily reconnected mux session.
type Client struct {
	server         string
	sni            string
	transport      string
	wsHost         string
	wsPath         string
	fingerprint    string
	verify         string
	keyID          []byte
	psk            []byte
	pin            []byte
	pad            bool
	listen         string
	connectTimeout time.Duration

	mu   sync.Mutex
	sess *yamux.Session
}

// New validates cfg and builds a client.
func New(cfg config.Client) (*Client, error) {
	if strings.TrimSpace(cfg.Server) == "" {
		return nil, errors.New("client.server is required")
	}
	host, _, err := net.SplitHostPort(cfg.Server)
	if err != nil {
		return nil, fmt.Errorf("client.server must be host:port: %w", err)
	}
	sni := strings.TrimSpace(cfg.SNI)
	if sni == "" {
		sni = host
	}

	keyID, err := config.DecodeKey(cfg.KeyID, protocol.KeyIDSize, "client.key_id")
	if err != nil {
		return nil, err
	}
	psk, err := config.DecodeKey(cfg.PSK, protocol.PSKSize, "client.psk")
	if err != nil {
		return nil, err
	}

	transport := strings.ToLower(strings.TrimSpace(cfg.Transport))
	if transport == "" {
		transport = "tls"
	}
	if transport != "tls" && transport != "ws" {
		return nil, fmt.Errorf("client.transport must be \"tls\" or \"ws\", got %q", cfg.Transport)
	}
	wsPath := cfg.WSPath
	if wsPath == "" {
		wsPath = "/ws"
	}
	if transport == "ws" && (!strings.HasPrefix(wsPath, "/") || strings.ContainsAny(wsPath, "?#")) {
		return nil, errors.New("client.ws_path must start with '/' and must not contain '?' or '#'")
	}
	wsHost := strings.TrimSpace(cfg.WSHost)
	if wsHost == "" {
		wsHost = sni
	}

	fingerprint := strings.ToLower(strings.TrimSpace(cfg.Fingerprint))
	if fingerprint == "" {
		fingerprint = "chrome"
	}
	if _, err := utlsHelloID(fingerprint); err != nil {
		return nil, err
	}

	verify := strings.ToLower(strings.TrimSpace(cfg.Verify))
	if verify == "" {
		if strings.TrimSpace(cfg.SPKISHA256) != "" {
			verify = "pin"
		} else {
			verify = "system"
		}
	}
	var pin []byte
	switch verify {
	case "system":
		// Use the operating system trust store and check the SNI hostname.
	case "pin":
		pin, err = config.DecodeKey(cfg.SPKISHA256, 32, "client.spki_sha256")
		if err != nil {
			return nil, err
		}
	default:
		return nil, errors.New("client.verify must be \"system\" or \"pin\"")
	}

	listen := cfg.Listen
	if listen == "" {
		listen = "127.0.0.1:1080"
	}
	pad := true
	if cfg.Padding != nil {
		pad = *cfg.Padding
	}
	connectTimeout, err := config.ParseDuration(cfg.ConnectTimeout, 10*time.Second, "client.connect_timeout")
	if err != nil {
		return nil, err
	}

	return &Client{
		server:         cfg.Server,
		sni:            sni,
		transport:      transport,
		wsHost:         wsHost,
		wsPath:         wsPath,
		fingerprint:    fingerprint,
		verify:         verify,
		keyID:          keyID,
		psk:            psk,
		pin:            pin,
		pad:            pad,
		listen:         listen,
		connectTimeout: connectTimeout,
	}, nil
}

// ListenAddr returns the local SOCKS5 listen address.
func (c *Client) ListenAddr() string { return c.listen }

// Serve runs the SOCKS5 proxy on ln until ctx is canceled or ln is closed.
func (c *Client) Serve(ctx context.Context, ln net.Listener) error {
	done := make(chan struct{})
	defer close(done)
	go func() {
		select {
		case <-ctx.Done():
			_ = ln.Close()
		case <-done:
		}
	}()
	err := socks.Serve(ln, c)
	if ctx.Err() != nil && errors.Is(err, net.ErrClosed) {
		return nil
	}
	return err
}

// Close closes the current mux session, if any.
func (c *Client) Close() error {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.sess != nil {
		err := c.sess.Close()
		c.sess = nil
		return err
	}
	return nil
}

// OpenStream opens one yamux stream over the shared TLS session. If a cached
// session is dead, it dials once more.
func (c *Client) OpenStream(ctx context.Context) (net.Conn, error) {
	var lastErr error
	for attempt := 0; attempt < 2; attempt++ {
		sess, err := c.session(ctx)
		if err != nil {
			return nil, err
		}
		stream, err := sess.OpenStream()
		if err == nil {
			if deadline, ok := ctx.Deadline(); ok {
				_ = stream.SetDeadline(deadline)
			}
			return stream, nil
		}
		lastErr = err
		c.dropSession(sess)
	}
	return nil, lastErr
}

func (c *Client) session(ctx context.Context) (*yamux.Session, error) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.sess != nil && !c.sess.IsClosed() {
		return c.sess, nil
	}
	if c.sess != nil {
		_ = c.sess.Close()
		c.sess = nil
	}
	conn, err := c.dialTunnel(ctx)
	if err != nil {
		return nil, err
	}
	sess, err := yamux.Client(conn, muxutil.Config())
	if err != nil {
		_ = conn.Close()
		return nil, err
	}
	c.sess = sess
	return sess, nil
}

func (c *Client) dropSession(sess *yamux.Session) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.sess == sess {
		_ = c.sess.Close()
		c.sess = nil
	}
}

func (c *Client) dialTunnel(ctx context.Context) (net.Conn, error) {
	dialCtx, cancel := context.WithTimeout(ctx, c.connectTimeout)
	defer cancel()

	raw, err := (&net.Dialer{KeepAlive: 30 * time.Second}).DialContext(dialCtx, "tcp", c.server)
	if err != nil {
		return nil, fmt.Errorf("parvaz: connect to server: %w", err)
	}
	tlsConn, err := c.handshakeTLS(dialCtx, raw)
	if err != nil {
		_ = raw.Close()
		return nil, err
	}

	var conn net.Conn = tlsConn
	if c.transport == "ws" {
		conn, err = c.upgradeWebSocket(dialCtx, tlsConn)
		if err != nil {
			_ = tlsConn.Close()
			return nil, err
		}
	}

	if err := conn.SetDeadline(time.Now().Add(protocolHandshakeTimeout)); err != nil {
		_ = conn.Close()
		return nil, err
	}
	secure, err := protocol.ClientHandshake(conn, c.keyID, c.psk, c.pad)
	if err != nil {
		_ = conn.Close()
		return nil, err
	}
	if err := secure.SetDeadline(time.Time{}); err != nil {
		_ = secure.Close()
		return nil, err
	}
	return secure, nil
}

func (c *Client) handshakeTLS(ctx context.Context, raw net.Conn) (*utls.UConn, error) {
	helloID, err := utlsHelloID(c.fingerprint)
	if err != nil {
		return nil, err
	}
	// Offer what Chrome offers on the direct TLS path. The Parvaz server
	// selects http/1.1. For WebSocket, offer only http/1.1, so a reverse proxy
	// or CDN never selects HTTP/2 for the upgrade request.
	nextProtos := []string{"h2", "http/1.1"}
	if c.transport == "ws" {
		nextProtos = []string{"http/1.1"}
	}
	tlsCfg := &utls.Config{
		ServerName: c.sni,
		MinVersion: utls.VersionTLS13,
		MaxVersion: utls.VersionTLS13,
		NextProtos: nextProtos,
	}
	if c.verify == "pin" {
		tlsCfg.InsecureSkipVerify = true
		pin := c.pin
		tlsCfg.VerifyPeerCertificate = func(rawCerts [][]byte, _ [][]*x509.Certificate) error {
			return verifyPinnedCert(rawCerts, pin)
		}
	}
	uconn, err := newUConn(raw, tlsCfg, helloID, nextProtos)
	if err != nil {
		return nil, fmt.Errorf("parvaz: TLS setup: %w", err)
	}
	if deadline, ok := ctx.Deadline(); ok {
		_ = raw.SetDeadline(deadline)
	}
	if err := uconn.HandshakeContext(ctx); err != nil {
		return nil, fmt.Errorf("parvaz: TLS handshake: %w", err)
	}
	_ = raw.SetDeadline(time.Time{})
	return uconn, nil
}

// newUConn builds a uTLS connection with a preset fingerprint and replaces its
// ALPN list. uTLS fingerprints carry a fixed ALPN list, so a custom spec is the
// only way to offer http/1.1 alone for WebSocket upgrades.
func newUConn(raw net.Conn, cfg *utls.Config, helloID utls.ClientHelloID, nextProtos []string) (*utls.UConn, error) {
	spec, err := utls.UTLSIdToSpec(helloID)
	if err != nil {
		return nil, err
	}
	exts := make([]utls.TLSExtension, 0, len(spec.Extensions)+1)
	found := false
	for _, ext := range spec.Extensions {
		if _, ok := ext.(*utls.ALPNExtension); ok {
			if !found {
				exts = append(exts, &utls.ALPNExtension{AlpnProtocols: nextProtos})
				found = true
			}
			continue
		}
		exts = append(exts, ext)
	}
	if !found {
		exts = append(exts, &utls.ALPNExtension{AlpnProtocols: nextProtos})
	}
	spec.Extensions = exts
	uconn := utls.UClient(raw, cfg, utls.HelloCustom)
	if err := uconn.ApplyPreset(&spec); err != nil {
		return nil, err
	}
	return uconn, nil
}

func (c *Client) upgradeWebSocket(ctx context.Context, tlsConn net.Conn) (net.Conn, error) {
	u, err := url.Parse("ws://" + c.wsHost + c.wsPath)
	if err != nil {
		return nil, fmt.Errorf("parvaz: invalid ws_host/ws_path: %w", err)
	}
	headers := http.Header{}
	headers.Set("User-Agent", chromeUserAgent)
	headers.Set("Origin", "https://"+c.wsHost)
	headers.Set("Accept-Language", "en-US,en;q=0.9")

	dialer := websocket.Dialer{
		HandshakeTimeout: c.connectTimeout,
		ReadBufferSize:   4096,
		WriteBufferSize:  4096,
		NetDialContext: func(context.Context, string, string) (net.Conn, error) {
			// TLS (with the requested fingerprint and pin check) is already done.
			return tlsConn, nil
		},
	}
	ws, resp, err := dialer.DialContext(ctx, u.String(), headers)
	if resp != nil && resp.Body != nil {
		_ = resp.Body.Close()
	}
	if err != nil {
		return nil, fmt.Errorf("parvaz: websocket upgrade: %w", err)
	}
	return wsstream.New(ws), nil
}

func verifyPinnedCert(rawCerts [][]byte, want []byte) error {
	if len(rawCerts) == 0 {
		return errors.New("parvaz: server sent no certificate")
	}
	cert, err := x509.ParseCertificate(rawCerts[0])
	if err != nil {
		return fmt.Errorf("parvaz: parse server certificate: %w", err)
	}
	now := time.Now()
	const skew = 5 * time.Minute
	if now.Before(cert.NotBefore.Add(-skew)) || now.After(cert.NotAfter.Add(skew)) {
		return errors.New("parvaz: pinned certificate is expired or not yet valid")
	}
	sum := sha256.Sum256(cert.RawSubjectPublicKeyInfo)
	if subtle.ConstantTimeCompare(sum[:], want) != 1 {
		return errors.New("parvaz: certificate SPKI pin mismatch (wrong server or MITM)")
	}
	return nil
}

func utlsHelloID(name string) (utls.ClientHelloID, error) {
	switch name {
	case "chrome":
		return utls.HelloChrome_Auto, nil
	case "firefox":
		return utls.HelloFirefox_Auto, nil
	case "safari":
		return utls.HelloSafari_Auto, nil
	case "edge":
		return utls.HelloEdge_Auto, nil
	case "ios":
		return utls.HelloIOS_Auto, nil
	default:
		return utls.ClientHelloID{}, fmt.Errorf("client.fingerprint: unknown value %q (use chrome, firefox, safari, edge, or ios)", name)
	}
}
