package e2e

import (
	"bytes"
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/pem"
	"fmt"
	"io"
	"log"
	"math/big"
	"net"
	"net/http"
	"net/http/httputil"
	"net/url"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
	"time"

	"parvaz/internal/client"
	"parvaz/internal/config"
	"parvaz/internal/protocol"
	"parvaz/internal/server"
	"parvaz/internal/socks"
)

type testCert struct {
	certPath string
	keyPath  string
	pin      string
}

func makeTestCert(t *testing.T) testCert {
	t.Helper()
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	serial, err := rand.Int(rand.Reader, new(big.Int).Lsh(big.NewInt(1), 128))
	if err != nil {
		t.Fatal(err)
	}
	tmpl := &x509.Certificate{
		SerialNumber:          serial,
		Subject:               pkix.Name{CommonName: "decoy.example"},
		DNSNames:              []string{"decoy.example"},
		NotBefore:             time.Now().Add(-time.Hour),
		NotAfter:              time.Now().Add(24 * time.Hour),
		KeyUsage:              x509.KeyUsageDigitalSignature | x509.KeyUsageKeyEncipherment,
		ExtKeyUsage:           []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth},
		BasicConstraintsValid: true,
	}
	der, err := x509.CreateCertificate(rand.Reader, tmpl, tmpl, &key.PublicKey, key)
	if err != nil {
		t.Fatal(err)
	}
	keyDER, err := x509.MarshalECPrivateKey(key)
	if err != nil {
		t.Fatal(err)
	}
	dir := t.TempDir()
	certPath := filepath.Join(dir, "cert.pem")
	keyPath := filepath.Join(dir, "key.pem")
	if err := os.WriteFile(certPath, pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: der}), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(keyPath, pem.EncodeToMemory(&pem.Block{Type: "EC PRIVATE KEY", Bytes: keyDER}), 0o600); err != nil {
		t.Fatal(err)
	}
	cert, err := x509.ParseCertificate(der)
	if err != nil {
		t.Fatal(err)
	}
	sum := sha256.Sum256(cert.RawSubjectPublicKeyInfo)
	return testCert{certPath: certPath, keyPath: keyPath, pin: config.EncodeKey(sum[:])}
}

func randomBytes(t *testing.T, n int) []byte {
	t.Helper()
	b := make([]byte, n)
	if _, err := rand.Read(b); err != nil {
		t.Fatal(err)
	}
	return b
}

type env struct {
	socksAddr string
	client    *client.Client
}

func startEnv(t *testing.T, transport string, tc testCert, keyID, psk []byte, viaProxy bool) env {
	t.Helper()
	srv, err := server.New(config.Server{
		Listen:    "127.0.0.1:0",
		Cert:      tc.certPath,
		Key:       tc.keyPath,
		WSPath:    "/assets/ws",
		DecoyRoot: "",
		Users: []config.User{{
			Name:  "test",
			KeyID: config.EncodeKey(keyID),
			PSK:   config.EncodeKey(psk),
		}},
	})
	if err != nil {
		t.Fatalf("server.New: %v", err)
	}
	srvLn, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	srvDone := make(chan struct{})
	go func() {
		_ = srv.ServeTLS(srvLn)
		close(srvDone)
	}()
	t.Cleanup(func() {
		_ = srvLn.Close()
		select {
		case <-srvDone:
		case <-time.After(2 * time.Second):
		}
	})

	clientServer := srvLn.Addr().String()
	if viaProxy {
		wsLn, err := net.Listen("tcp", "127.0.0.1:0")
		if err != nil {
			t.Fatal(err)
		}
		wsDone := make(chan struct{})
		go func() {
			_ = srv.ServeWS(wsLn)
			close(wsDone)
		}()
		t.Cleanup(func() {
			_ = wsLn.Close()
			select {
			case <-wsDone:
			case <-time.After(2 * time.Second):
			}
		})
		clientServer = startTLSReverseProxy(t, tc, wsLn.Addr().String())
	}

	cl, err := client.New(config.Client{
		Server:         clientServer,
		SNI:            "allowed.example", // deliberately unrelated to the certificate CN
		Transport:      transport,
		WSPath:         "/assets/ws",
		WSHost:         "decoy.example",
		Fingerprint:    "chrome",
		Verify:         "pin",
		SPKISHA256:     tc.pin,
		KeyID:          config.EncodeKey(keyID),
		PSK:            config.EncodeKey(psk),
		Listen:         "127.0.0.1:0",
		ConnectTimeout: "5s",
	})
	if err != nil {
		t.Fatalf("client.New: %v", err)
	}
	localLn, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	go func() { _ = cl.Serve(ctx, localLn) }()
	t.Cleanup(func() {
		cancel()
		_ = localLn.Close()
		_ = cl.Close()
	})
	return env{socksAddr: localLn.Addr().String(), client: cl}
}

func startEchoTCP(t *testing.T) string {
	t.Helper()
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = ln.Close() })
	go func() {
		for {
			conn, err := ln.Accept()
			if err != nil {
				return
			}
			go func(c net.Conn) {
				defer c.Close()
				_, _ = io.Copy(c, c)
			}(conn)
		}
	}()
	return ln.Addr().String()
}

// startHalfCloseTCP reads until the client half-closes, then replies and closes.
func startHalfCloseTCP(t *testing.T) string {
	t.Helper()
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = ln.Close() })
	go func() {
		for {
			conn, err := ln.Accept()
			if err != nil {
				return
			}
			go func(c net.Conn) {
				defer c.Close()
				body, err := io.ReadAll(c)
				if err != nil {
					return
				}
				_, _ = fmt.Fprintf(c, "echo:%s", body)
			}(conn)
		}
	}()
	return ln.Addr().String()
}

func startEchoUDP(t *testing.T) *net.UDPAddr {
	t.Helper()
	conn, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1), Port: 0})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = conn.Close() })
	go func() {
		buf := make([]byte, 65535)
		for {
			n, addr, err := conn.ReadFromUDP(buf)
			if err != nil {
				return
			}
			_, _ = conn.WriteToUDP(buf[:n], addr)
		}
	}()
	return conn.LocalAddr().(*net.UDPAddr)
}

func dialSOCKS(t *testing.T, addr string) net.Conn {
	t.Helper()
	conn, err := net.DialTimeout("tcp", addr, 3*time.Second)
	if err != nil {
		t.Fatalf("dial socks: %v", err)
	}
	_ = conn.SetDeadline(time.Now().Add(10 * time.Second))
	if _, err := conn.Write([]byte{5, 1, 0}); err != nil {
		t.Fatal(err)
	}
	var greet [2]byte
	if _, err := io.ReadFull(conn, greet[:]); err != nil {
		t.Fatalf("greeting reply: %v", err)
	}
	if greet != [2]byte{5, 0} {
		t.Fatalf("greeting reply = %v, want [5 0]", greet)
	}
	return conn
}

func openConnect(t *testing.T, conn net.Conn, host string, port int) {
	t.Helper()
	req := []byte{5, socks.CmdConnect, 0}
	req, err := socks.AppendDest(req, host, uint16(port))
	if err != nil {
		t.Fatal(err)
	}
	if _, err := conn.Write(req); err != nil {
		t.Fatal(err)
	}
	var reply [10]byte
	if _, err := io.ReadFull(conn, reply[:]); err != nil {
		t.Fatalf("connect reply: %v", err)
	}
	if reply[1] != socks.RepSuccess {
		t.Fatalf("connect reply code = %d, want 0", reply[1])
	}
}

func splitHostPort(t *testing.T, addr string) (string, int) {
	t.Helper()
	host, portStr, err := net.SplitHostPort(addr)
	if err != nil {
		t.Fatal(err)
	}
	port, err := strconv.Atoi(portStr)
	if err != nil {
		t.Fatal(err)
	}
	return host, port
}

func TestEndToEnd(t *testing.T) {
	for _, transport := range []string{"tls", "ws"} {
		t.Run(transport, func(t *testing.T) {
			tc := makeTestCert(t)
			keyID := randomBytes(t, protocol.KeyIDSize)
			psk := randomBytes(t, protocol.PSKSize)
			e := startEnv(t, transport, tc, keyID, psk, false)

			echoAddr := startEchoTCP(t)
			echoHost, echoPort := splitHostPort(t, echoAddr)

			t.Run("tcp", func(t *testing.T) {
				conn := dialSOCKS(t, e.socksAddr)
				defer conn.Close()
				// Use a domain name so the server performs DNS resolution.
				openConnect(t, conn, echoHost, echoPort)
				payload := []byte("hello parvaz over tcp")
				if _, err := conn.Write(payload); err != nil {
					t.Fatal(err)
				}
				got := make([]byte, len(payload))
				if _, err := io.ReadFull(conn, got); err != nil {
					t.Fatalf("read echo: %v", err)
				}
				if !bytes.Equal(got, payload) {
					t.Fatalf("echo = %q, want %q", got, payload)
				}
			})

			t.Run("tcp-half-close", func(t *testing.T) {
				hcAddr := startHalfCloseTCP(t)
				hcHost, hcPort := splitHostPort(t, hcAddr)
				conn := dialSOCKS(t, e.socksAddr)
				defer conn.Close()
				openConnect(t, conn, hcHost, hcPort)
				_ = conn.SetDeadline(time.Now().Add(10 * time.Second))
				payload := []byte("request-then-eof")
				if _, err := conn.Write(payload); err != nil {
					t.Fatal(err)
				}
				tcp, ok := conn.(*net.TCPConn)
				if !ok {
					t.Fatal("socks connection is not TCP")
				}
				if err := tcp.CloseWrite(); err != nil {
					t.Fatal(err)
				}
				got, err := io.ReadAll(conn)
				if err != nil {
					t.Fatalf("read after half-close: %v", err)
				}
				want := "echo:" + string(payload)
				if string(got) != want {
					t.Fatalf("reply = %q, want %q", got, want)
				}
			})

			t.Run("udp", func(t *testing.T) {
				udpEcho := startEchoUDP(t)

				ctrl := dialSOCKS(t, e.socksAddr)
				defer ctrl.Close()
				_ = ctrl.SetDeadline(time.Now().Add(10 * time.Second))
				if _, err := ctrl.Write([]byte{5, socks.CmdUDPAssociate, 0, 1, 0, 0, 0, 0, 0, 0}); err != nil {
					t.Fatal(err)
				}
				var reply [10]byte
				if _, err := io.ReadFull(ctrl, reply[:]); err != nil {
					t.Fatalf("udp associate reply: %v", err)
				}
				if reply[1] != socks.RepSuccess {
					t.Fatalf("udp associate reply code = %d", reply[1])
				}
				relayIP := net.IP(reply[4:8])
				relayPort := int(reply[8])<<8 | int(reply[9])
				relayAddr := &net.UDPAddr{IP: relayIP, Port: relayPort}

				udp, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1), Port: 0})
				if err != nil {
					t.Fatal(err)
				}
				defer udp.Close()
				_ = udp.SetDeadline(time.Now().Add(10 * time.Second))

				payload := []byte("hello parvaz over udp")
				packet, err := socks.AppendUDPDatagram(nil, "127.0.0.1", uint16(udpEcho.Port), payload)
				if err != nil {
					t.Fatal(err)
				}
				if _, err := udp.WriteToUDP(packet, relayAddr); err != nil {
					t.Fatal(err)
				}
				buf := make([]byte, 65535)
				n, _, err := udp.ReadFromUDP(buf)
				if err != nil {
					t.Fatalf("read udp reply: %v", err)
				}
				host, port, gotPayload, err := socks.ParseUDPDatagram(buf[:n])
				if err != nil {
					t.Fatalf("parse udp reply: %v", err)
				}
				if !bytes.Equal(gotPayload, payload) {
					t.Fatalf("udp payload = %q, want %q", gotPayload, payload)
				}
				if port != uint16(udpEcho.Port) || host != "127.0.0.1" {
					t.Fatalf("udp source = %s:%d, want 127.0.0.1:%d", host, port, udpEcho.Port)
				}
			})
		})
	}
}

// TestWSReverseProxy uses the plain HTTP ws_listen path behind a TLS reverse
// proxy. The proxy offers HTTP/2, like nginx and Caddy do, so this also checks
// that the WebSocket client asks for HTTP/1.1 only.
func TestWSReverseProxy(t *testing.T) {
	tc := makeTestCert(t)
	keyID := randomBytes(t, protocol.KeyIDSize)
	psk := randomBytes(t, protocol.PSKSize)
	e := startEnv(t, "ws", tc, keyID, psk, true)

	echoAddr := startEchoTCP(t)
	echoHost, echoPort := splitHostPort(t, echoAddr)
	conn := dialSOCKS(t, e.socksAddr)
	defer conn.Close()
	openConnect(t, conn, echoHost, echoPort)
	payload := []byte("hello parvaz through the reverse proxy")
	if _, err := conn.Write(payload); err != nil {
		t.Fatal(err)
	}
	got := make([]byte, len(payload))
	if _, err := io.ReadFull(conn, got); err != nil {
		t.Fatalf("read echo: %v", err)
	}
	if !bytes.Equal(got, payload) {
		t.Fatalf("echo = %q, want %q", got, payload)
	}
}

func startTLSReverseProxy(t *testing.T, tc testCert, targetAddr string) string {
	t.Helper()
	cert, err := tls.LoadX509KeyPair(tc.certPath, tc.keyPath)
	if err != nil {
		t.Fatal(err)
	}
	target, err := url.Parse("http://" + targetAddr)
	if err != nil {
		t.Fatal(err)
	}
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	srv := &http.Server{
		Handler: httputil.NewSingleHostReverseProxy(target),
		TLSConfig: &tls.Config{
			Certificates: []tls.Certificate{cert},
			MinVersion:   tls.VersionTLS13,
			MaxVersion:   tls.VersionTLS13,
			NextProtos:   []string{"h2", "http/1.1"},
		},
		ReadHeaderTimeout: 10 * time.Second,
		ErrorLog:          log.New(io.Discard, "", 0),
	}
	done := make(chan struct{})
	go func() {
		_ = srv.ServeTLS(ln, "", "")
		close(done)
	}()
	t.Cleanup(func() {
		_ = ln.Close()
		_ = srv.Close()
		select {
		case <-done:
		case <-time.After(2 * time.Second):
		}
	})
	return ln.Addr().String()
}

func TestProbeResistance(t *testing.T) {
	tc := makeTestCert(t)
	keyID := randomBytes(t, protocol.KeyIDSize)
	psk := randomBytes(t, protocol.PSKSize)
	srv, err := server.New(config.Server{
		Listen: "127.0.0.1:0",
		Cert:   tc.certPath,
		Key:    tc.keyPath,
		WSPath: "/assets/ws",
		Users:  []config.User{{KeyID: config.EncodeKey(keyID), PSK: config.EncodeKey(psk)}},
	})
	if err != nil {
		t.Fatal(err)
	}
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = ln.Close() })
	go func() { _ = srv.ServeTLS(ln) }()

	dialTLS := func(t *testing.T) *tls.Conn {
		t.Helper()
		conn, err := tls.DialWithDialer(&net.Dialer{Timeout: 3 * time.Second}, "tcp", ln.Addr().String(), &tls.Config{
			ServerName:         "decoy.example",
			InsecureSkipVerify: true,
			MinVersion:         tls.VersionTLS13,
			NextProtos:         []string{"http/1.1"},
		})
		if err != nil {
			t.Fatalf("probe TLS dial: %v", err)
		}
		_ = conn.SetDeadline(time.Now().Add(5 * time.Second))
		return conn
	}

	t.Run("ordinary-http-gets-decoy", func(t *testing.T) {
		conn := dialTLS(t)
		defer conn.Close()
		if _, err := io.WriteString(conn, "GET / HTTP/1.1\r\nHost: decoy.example\r\nConnection: close\r\n\r\n"); err != nil {
			t.Fatal(err)
		}
		body, err := io.ReadAll(conn)
		if err != nil {
			t.Fatal(err)
		}
		if !bytes.HasPrefix(body, []byte("HTTP/1.1 200 OK")) {
			t.Fatalf("decoy response = %q", body)
		}
		if !bytes.Contains(body, []byte("Welcome")) {
			t.Fatalf("decoy page body missing: %q", body)
		}
	})

	t.Run("random-prefix-gets-http-400", func(t *testing.T) {
		conn := dialTLS(t)
		defer conn.Close()
		// Send more bytes than one init packet so the server rejects immediately.
		if _, err := conn.Write(make([]byte, 200)); err != nil {
			t.Fatal(err)
		}
		body, err := io.ReadAll(conn)
		if err != nil {
			t.Fatal(err)
		}
		if !bytes.HasPrefix(body, []byte("HTTP/1.1 400 Bad Request")) {
			t.Fatalf("probe response = %q, want an HTTP 400", body)
		}
	})

	t.Run("wrong-psk-fails", func(t *testing.T) {
		wrongClient, err := client.New(config.Client{
			Server:         ln.Addr().String(),
			SNI:            "allowed.example",
			Verify:         "pin",
			SPKISHA256:     tc.pin,
			Fingerprint:    "chrome",
			KeyID:          config.EncodeKey(keyID),
			PSK:            config.EncodeKey(randomBytes(t, protocol.PSKSize)),
			ConnectTimeout: "5s",
		})
		if err != nil {
			t.Fatal(err)
		}
		ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
		defer cancel()
		stream, err := wrongClient.OpenStream(ctx)
		if err == nil {
			_ = stream.Close()
			t.Fatal("wrong PSK unexpectedly opened a stream")
		}
	})
}

func TestUDPWireHelpers(t *testing.T) {
	packet, err := socks.AppendUDPDatagram(nil, "example.com", 53, []byte("dns"))
	if err != nil {
		t.Fatal(err)
	}
	host, port, payload, err := socks.ParseUDPDatagram(packet)
	if err != nil {
		t.Fatal(err)
	}
	if host != "example.com" || port != 53 || string(payload) != "dns" {
		t.Fatalf("parsed %s:%d %q", host, port, payload)
	}
	if strings.Contains(host, ":") {
		t.Fatal("unexpected IPv6 host for domain")
	}
}
