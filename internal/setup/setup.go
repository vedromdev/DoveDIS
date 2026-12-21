// Package setup serves a web page that configures and runs a Parvaz server.
// It is meant for the first setup of a server.
package setup

import (
	"bytes"
	"context"
	"crypto/rand"
	"crypto/subtle"
	"crypto/tls"
	"crypto/x509"
	"embed"
	"encoding/hex"
	"encoding/json"
	"encoding/pem"
	"errors"
	"flag"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"os"
	"os/signal"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"

	"parvaz/internal/certutil"
	"parvaz/internal/config"
	"parvaz/internal/protocol"
	"parvaz/internal/server"
)

//go:embed ui.html
var uiFS embed.FS

const defaultDialTimeout = "10s"

// Settings is the form shown in the setup page.
type Settings struct {
	PublicHost  string        `json:"public_host"`
	TLSPort     int           `json:"tls_port"`
	WSPort      int           `json:"ws_port"`
	WSPath      string        `json:"ws_path"`
	DecoyRoot   string        `json:"decoy_root"`
	DialTimeout string        `json:"dial_timeout,omitempty"`
	CertMode    string        `json:"cert_mode"`
	CertHost    string        `json:"cert_host"`
	CertPath    string        `json:"cert_path"`
	KeyPath     string        `json:"key_path"`
	Users       []config.User `json:"users"`
}

type meta struct {
	PublicHost string `json:"public_host"`
	CertMode   string `json:"cert_mode"`
	CertHost   string `json:"cert_host"`
}

// ClientConfig is a ready-to-use client.json for one user.
type ClientConfig struct {
	Name  string `json:"name"`
	KeyID string `json:"key_id"`
	JSON  string `json:"json"`
}

// ConfigResponse is returned by GET and PUT /api/config.
type ConfigResponse struct {
	Settings
	Pin           string         `json:"pin"`
	SelfSigned    bool           `json:"self_signed"`
	ClientConfigs []ClientConfig `json:"client_configs"`
	ServerIPs     []string       `json:"server_ips"`
}

// StatusResponse is returned by GET /api/status.
type StatusResponse struct {
	Running   bool     `json:"running"`
	TLSAddr   string   `json:"tls_addr,omitempty"`
	WSAddr    string   `json:"ws_addr,omitempty"`
	Pin       string   `json:"pin"`
	Logs      []string `json:"logs"`
	ServerIPs []string `json:"server_ips"`
}

// Manager owns the saved settings and the running Parvaz server.
type Manager struct {
	mu         sync.Mutex
	opMu       sync.Mutex
	dir        string
	settings   Settings
	cfg        config.Server
	pin        string
	sni        string
	selfSigned bool
	running    bool
	tlsAddr    string
	wsAddr     string
	logs       []string
	tlsLn      *trackListener
	wsLn       *trackListener
	wg         sync.WaitGroup
}

type prepared struct {
	settings   Settings
	cfg        config.Server
	pin        string
	sni        string
	selfSigned bool
	srv        *server.Server
}

// NewManager loads the saved configuration from dir, or makes a new one.
func NewManager(dir string) (*Manager, error) {
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return nil, err
	}
	m := &Manager{dir: dir}
	if err := m.load(); err != nil {
		return nil, err
	}
	return m, nil
}

func (m *Manager) configPath() string   { return filepath.Join(m.dir, "server.json") }
func (m *Manager) metaPath() string     { return filepath.Join(m.dir, "setup.json") }
func (m *Manager) selfCertPath() string { return filepath.Join(m.dir, "cert.pem") }
func (m *Manager) selfKeyPath() string  { return filepath.Join(m.dir, "key.pem") }

func (m *Manager) load() error {
	var mt meta
	data, err := os.ReadFile(m.metaPath())
	switch {
	case err == nil:
		if err := json.Unmarshal(data, &mt); err != nil {
			return fmt.Errorf("setup.json: %w", err)
		}
	case !errors.Is(err, os.ErrNotExist):
		return err
	}

	s := Settings{
		PublicHost:  localIPs()[0],
		TLSPort:     443,
		WSPort:      0,
		WSPath:      randomPath(),
		DialTimeout: defaultDialTimeout,
		CertMode:    "selfsigned",
	}
	if mt.PublicHost != "" {
		s.PublicHost = mt.PublicHost
	}
	if mt.CertMode == "selfsigned" || mt.CertMode == "files" {
		s.CertMode = mt.CertMode
	}
	if mt.CertHost != "" {
		s.CertHost = mt.CertHost
	}

	var sc config.Server
	switch err := config.Load(m.configPath(), &sc); {
	case err == nil:
		_, tlsPortStr, splitErr := net.SplitHostPort(sc.Listen)
		if splitErr != nil {
			return fmt.Errorf("server.json: listen: %w", splitErr)
		}
		tlsPort, convErr := strconv.Atoi(tlsPortStr)
		if convErr != nil {
			return fmt.Errorf("server.json: listen port: %w", convErr)
		}
		s.TLSPort = tlsPort
		if sc.WSListen != "" {
			_, wsPortStr, splitErr := net.SplitHostPort(sc.WSListen)
			if splitErr != nil {
				return fmt.Errorf("server.json: ws_listen: %w", splitErr)
			}
			wsPort, convErr := strconv.Atoi(wsPortStr)
			if convErr != nil {
				return fmt.Errorf("server.json: ws_listen port: %w", convErr)
			}
			s.WSPort = wsPort
		}
		if sc.WSPath != "" {
			s.WSPath = sc.WSPath
		}
		s.DecoyRoot = sc.DecoyRoot
		if sc.DialTimeout != "" {
			s.DialTimeout = sc.DialTimeout
		}
		s.Users = append([]config.User(nil), sc.Users...)
		if mt.CertMode == "" {
			if sc.Cert == m.selfCertPath() && sc.Key == m.selfKeyPath() {
				s.CertMode = "selfsigned"
			} else {
				s.CertMode = "files"
			}
		}
		if s.CertMode == "files" {
			s.CertPath = sc.Cert
			s.KeyPath = sc.Key
		}
	case errors.Is(err, os.ErrNotExist):
	default:
		return err
	}

	if len(s.Users) == 0 {
		u, err := newUser("")
		if err != nil {
			return err
		}
		s.Users = []config.User{u}
	}
	m.settings = s
	if _, err := m.applyLocked(s, false); err != nil {
		m.logf("Configuration problem: %v", err)
	}
	return nil
}

func newUser(name string) (config.User, error) {
	keyID := make([]byte, protocol.KeyIDSize)
	psk := make([]byte, protocol.PSKSize)
	if _, err := rand.Read(keyID); err != nil {
		return config.User{}, err
	}
	if _, err := rand.Read(psk); err != nil {
		return config.User{}, err
	}
	return config.User{Name: name, KeyID: config.EncodeKey(keyID), PSK: config.EncodeKey(psk)}, nil
}

func randomPath() string {
	b := make([]byte, 6)
	_, _ = rand.Read(b)
	return "/assets/" + hex.EncodeToString(b) + "/ws"
}

func localIPs() []string {
	seen := make(map[string]bool)
	var out []string
	addrs, err := net.InterfaceAddrs()
	if err == nil {
		for _, a := range addrs {
			ipnet, ok := a.(*net.IPNet)
			if !ok {
				continue
			}
			ip := ipnet.IP
			if ip.IsLoopback() || ip.IsLinkLocalUnicast() || ip.IsLinkLocalMulticast() || !ip.IsGlobalUnicast() {
				continue
			}
			v4 := ip.To4()
			if v4 == nil {
				continue
			}
			s := v4.String()
			if !seen[s] {
				seen[s] = true
				out = append(out, s)
			}
		}
	}
	if len(out) == 0 {
		return []string{"127.0.0.1"}
	}
	return out
}

func cleanHost(h string) string {
	h = strings.TrimSpace(h)
	if strings.HasPrefix(h, "[") && strings.HasSuffix(h, "]") {
		h = h[1 : len(h)-1]
	}
	return h
}

func validHost(h string) bool {
	if h == "" || strings.ContainsAny(h, " /\\?#@") {
		return false
	}
	if net.ParseIP(h) != nil {
		return true
	}
	return !strings.Contains(h, ":")
}

func normalizeSettings(s *Settings) error {
	s.PublicHost = cleanHost(s.PublicHost)
	if !validHost(s.PublicHost) {
		return errors.New("public address must be a host name or IP address, without a port")
	}
	if s.TLSPort < 1 || s.TLSPort > 65535 {
		return errors.New("TLS port must be between 1 and 65535")
	}
	if s.WSPort < 0 || s.WSPort > 65535 {
		return errors.New("reverse proxy port must be 0 (off) or between 1 and 65535")
	}
	if s.WSPort != 0 && s.WSPort == s.TLSPort {
		return errors.New("TLS port and reverse proxy port must be different")
	}
	s.WSPath = strings.TrimSpace(s.WSPath)
	if s.WSPath == "" {
		s.WSPath = "/ws"
	}
	s.DecoyRoot = strings.TrimSpace(s.DecoyRoot)
	s.DialTimeout = strings.TrimSpace(s.DialTimeout)
	if s.DialTimeout == "" {
		s.DialTimeout = defaultDialTimeout
	}
	s.CertMode = strings.ToLower(strings.TrimSpace(s.CertMode))
	if s.CertMode == "" {
		s.CertMode = "selfsigned"
	}
	s.CertHost = cleanHost(s.CertHost)
	s.CertPath = strings.TrimSpace(s.CertPath)
	s.KeyPath = strings.TrimSpace(s.KeyPath)
	switch s.CertMode {
	case "selfsigned":
		if s.CertHost == "" {
			s.CertHost = s.PublicHost
		}
		if !validHost(s.CertHost) {
			return errors.New("certificate name must be a host name or IP address, without a port")
		}
	case "files":
		if s.CertPath == "" || s.KeyPath == "" {
			return errors.New("certificate file and key file are required")
		}
	default:
		return errors.New("certificate mode must be selfsigned or files")
	}
	if len(s.Users) == 0 {
		return errors.New("add at least one user")
	}
	for i := range s.Users {
		s.Users[i].Name = strings.TrimSpace(s.Users[i].Name)
		s.Users[i].KeyID = strings.TrimSpace(s.Users[i].KeyID)
		s.Users[i].PSK = strings.TrimSpace(s.Users[i].PSK)
	}
	return nil
}

func (m *Manager) ensureSelfSigned(host string) (certPath, keyPath string, err error) {
	certPath, keyPath = m.selfCertPath(), m.selfKeyPath()
	if cert, err := readCert(certPath); err == nil && certCoversHost(cert, host) {
		if _, err := tls.LoadX509KeyPair(certPath, keyPath); err == nil {
			return certPath, keyPath, nil
		}
	}
	certPEM, keyPEM, _, err := certutil.SelfSigned(host, 365)
	if err != nil {
		return "", "", err
	}
	if err := os.WriteFile(certPath, certPEM, 0o644); err != nil {
		return "", "", err
	}
	if err := os.WriteFile(keyPath, keyPEM, 0o600); err != nil {
		return "", "", err
	}
	return certPath, keyPath, nil
}

func certCoversHost(cert *x509.Certificate, host string) bool {
	if ip := net.ParseIP(host); ip != nil {
		for _, cip := range cert.IPAddresses {
			if cip.Equal(ip) {
				return true
			}
		}
		return false
	}
	for _, name := range cert.DNSNames {
		if strings.EqualFold(name, host) {
			return true
		}
	}
	return strings.EqualFold(cert.Subject.CommonName, host)
}

func readCert(path string) (*x509.Certificate, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	for {
		block, rest := pem.Decode(data)
		if block == nil {
			return nil, errors.New("no CERTIFICATE block in " + path)
		}
		if block.Type == "CERTIFICATE" {
			return x509.ParseCertificate(block.Bytes)
		}
		data = rest
	}
}

// isSelfSignedCert checks the certificate signature directly. CheckSignatureFrom
// rejects certificates that are not marked as a CA.
func isSelfSignedCert(cert *x509.Certificate) bool {
	if !bytes.Equal(cert.RawIssuer, cert.RawSubject) {
		return false
	}
	return cert.CheckSignature(cert.SignatureAlgorithm, cert.RawTBSCertificate, cert.Signature) == nil
}

func certPrimaryName(cert *x509.Certificate, fallback string) string {
	if len(cert.DNSNames) > 0 {
		return cert.DNSNames[0]
	}
	if len(cert.IPAddresses) > 0 {
		return cert.IPAddresses[0].String()
	}
	if cert.Subject.CommonName != "" {
		return cert.Subject.CommonName
	}
	return fallback
}

func (m *Manager) prepare(s Settings) (prepared, error) {
	if err := normalizeSettings(&s); err != nil {
		return prepared{}, err
	}
	cfg := config.Server{
		Listen:      "0.0.0.0:" + strconv.Itoa(s.TLSPort),
		WSPath:      s.WSPath,
		DecoyRoot:   s.DecoyRoot,
		Users:       append([]config.User(nil), s.Users...),
		DialTimeout: s.DialTimeout,
	}
	if s.WSPort > 0 {
		cfg.WSListen = "127.0.0.1:" + strconv.Itoa(s.WSPort)
	}
	if s.CertMode == "selfsigned" {
		cert, key, err := m.ensureSelfSigned(s.CertHost)
		if err != nil {
			return prepared{}, fmt.Errorf("make certificate: %w", err)
		}
		cfg.Cert, cfg.Key = cert, key
	} else {
		cfg.Cert, cfg.Key = s.CertPath, s.KeyPath
	}
	srv, err := server.New(cfg)
	if err != nil {
		return prepared{}, err
	}
	cert, err := readCert(cfg.Cert)
	if err != nil {
		return prepared{}, err
	}
	pin, err := certutil.SPKIPin(cert.Raw)
	if err != nil {
		return prepared{}, err
	}
	selfSigned := isSelfSignedCert(cert)
	sni := s.PublicHost
	if selfSigned {
		if s.CertMode == "selfsigned" {
			sni = s.CertHost
		} else {
			sni = certPrimaryName(cert, s.PublicHost)
		}
	}
	return prepared{
		settings:   s,
		cfg:        cfg,
		pin:        config.EncodeKey(pin),
		sni:        sni,
		selfSigned: selfSigned,
		srv:        srv,
	}, nil
}

// applyLocked validates s, prepares the certificate and server, and updates m.
// The caller must hold m.mu.
func (m *Manager) applyLocked(s Settings, persist bool) (*server.Server, error) {
	p, err := m.prepare(s)
	if err != nil {
		return nil, err
	}
	if persist {
		if err := m.persist(p.settings, p.cfg); err != nil {
			return nil, err
		}
	}
	m.settings = p.settings
	m.cfg = p.cfg
	m.pin = p.pin
	m.sni = p.sni
	m.selfSigned = p.selfSigned
	return p.srv, nil
}

func (m *Manager) persist(s Settings, cfg config.Server) error {
	mt := meta{PublicHost: s.PublicHost, CertMode: s.CertMode, CertHost: s.CertHost}
	if err := writeJSONFile(m.metaPath(), mt); err != nil {
		return err
	}
	return writeJSONFile(m.configPath(), cfg)
}

func writeJSONFile(path string, v any) error {
	data, err := json.MarshalIndent(v, "", "  ")
	if err != nil {
		return err
	}
	data = append(data, '\n')
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, data, 0o600); err != nil {
		return err
	}
	if err := os.Rename(tmp, path); err != nil {
		_ = os.Remove(tmp)
		return err
	}
	return nil
}

func (m *Manager) logLocked(format string, args ...any) {
	line := time.Now().Format("15:04:05") + " " + fmt.Sprintf(format, args...)
	m.logs = append(m.logs, line)
	if len(m.logs) > 100 {
		m.logs = m.logs[len(m.logs)-100:]
	}
}

func (m *Manager) logf(format string, args ...any) {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.logLocked(format, args...)
}

// Save validates and stores the settings. A running server keeps its old
// settings until it is restarted.
func (m *Manager) Save(s Settings) error {
	m.opMu.Lock()
	defer m.opMu.Unlock()
	m.mu.Lock()
	defer m.mu.Unlock()
	if _, err := m.applyLocked(s, true); err != nil {
		return err
	}
	if m.running {
		m.logLocked("Configuration saved. Restart the server to apply it.")
	} else {
		m.logLocked("Configuration saved")
	}
	return nil
}

// Start stops any running server and starts a new one with the current settings.
func (m *Manager) Start() error {
	m.opMu.Lock()
	defer m.opMu.Unlock()
	m.stopServer()

	m.mu.Lock()
	srv, err := m.applyLocked(m.settings, false)
	if err != nil {
		m.mu.Unlock()
		return err
	}
	cfg := m.cfg
	m.mu.Unlock()

	tlsRaw, err := net.Listen("tcp", cfg.Listen)
	if err != nil {
		return fmt.Errorf("cannot listen on %s: %w (is the port in use, or do you need root for a port below 1024?)", cfg.Listen, err)
	}
	tlsLn := newTrackListener(tlsRaw)
	var wsLn *trackListener
	if cfg.WSListen != "" {
		wsRaw, err := net.Listen("tcp", cfg.WSListen)
		if err != nil {
			_ = tlsRaw.Close()
			return fmt.Errorf("cannot listen on %s: %w", cfg.WSListen, err)
		}
		wsLn = newTrackListener(wsRaw)
	}

	m.mu.Lock()
	m.tlsLn = tlsLn
	m.wsLn = wsLn
	m.running = true
	m.tlsAddr = tlsRaw.Addr().String()
	if wsLn != nil {
		m.wsAddr = wsLn.Addr().String()
	} else {
		m.wsAddr = ""
	}
	m.logLocked("Server started: TLS on %s", cfg.Listen)
	if cfg.WSListen != "" {
		m.logLocked("WebSocket reverse-proxy listener on %s (plain HTTP; put a TLS proxy in front)", cfg.WSListen)
	}
	m.mu.Unlock()

	m.wg.Add(1)
	go func() {
		defer m.wg.Done()
		if err := srv.ServeTLS(tlsLn); err != nil && !errors.Is(err, net.ErrClosed) {
			m.listenerFailed("TLS listener", err)
		}
	}()
	if wsLn != nil {
		m.wg.Add(1)
		go func() {
			defer m.wg.Done()
			if err := srv.ServeWS(wsLn); err != nil && !errors.Is(err, net.ErrClosed) && !errors.Is(err, http.ErrServerClosed) {
				m.listenerFailed("WebSocket listener", err)
			}
		}()
	}
	return nil
}

func (m *Manager) listenerFailed(what string, err error) {
	m.mu.Lock()
	m.running = false
	m.logLocked("%s failed: %v", what, err)
	m.mu.Unlock()
}

func (m *Manager) stopServer() {
	m.mu.Lock()
	wasRunning := m.running || m.tlsLn != nil || m.wsLn != nil
	tlsLn, wsLn := m.tlsLn, m.wsLn
	m.tlsLn, m.wsLn = nil, nil
	m.running = false
	m.tlsAddr, m.wsAddr = "", ""
	m.mu.Unlock()

	if !wasRunning {
		return
	}
	if tlsLn != nil {
		_ = tlsLn.Close()
	}
	if wsLn != nil {
		_ = wsLn.Close()
	}
	m.wg.Wait()

	m.mu.Lock()
	m.logLocked("Server stopped")
	m.mu.Unlock()
}

// Stop stops the running server.
func (m *Manager) Stop() error {
	m.opMu.Lock()
	defer m.opMu.Unlock()
	m.stopServer()
	return nil
}

// Status returns the current server state.
func (m *Manager) Status() StatusResponse {
	m.mu.Lock()
	defer m.mu.Unlock()
	return StatusResponse{
		Running:   m.running,
		TLSAddr:   m.tlsAddr,
		WSAddr:    m.wsAddr,
		Pin:       m.pin,
		Logs:      append([]string(nil), m.logs...),
		ServerIPs: localIPs(),
	}
}

// ConfigResponse returns the saved settings, pin, and ready client configs.
func (m *Manager) ConfigResponse() ConfigResponse {
	m.mu.Lock()
	defer m.mu.Unlock()
	s := m.settings
	s.Users = append([]config.User(nil), m.settings.Users...)
	resp := ConfigResponse{
		Settings:   s,
		Pin:        m.pin,
		SelfSigned: m.selfSigned,
		ServerIPs:  localIPs(),
	}
	for _, u := range s.Users {
		resp.ClientConfigs = append(resp.ClientConfigs, ClientConfig{
			Name:  u.Name,
			KeyID: u.KeyID,
			JSON:  m.clientConfigLocked(u),
		})
	}
	return resp
}

func (m *Manager) clientConfigLocked(u config.User) string {
	verify := "system"
	spki := ""
	if m.selfSigned {
		verify = "pin"
		spki = m.pin
	}
	pad := true
	cc := config.Client{
		Server:         net.JoinHostPort(m.settings.PublicHost, strconv.Itoa(m.settings.TLSPort)),
		SNI:            m.sni,
		Transport:      "tls",
		Fingerprint:    "chrome",
		Verify:         verify,
		SPKISHA256:     spki,
		KeyID:          u.KeyID,
		PSK:            u.PSK,
		Listen:         "127.0.0.1:1080",
		Padding:        &pad,
		ConnectTimeout: "10s",
	}
	data, err := json.MarshalIndent(cc, "", "  ")
	if err != nil {
		return ""
	}
	return string(data)
}

func (m *Manager) routes(token string) http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/" {
			http.NotFound(w, r)
			return
		}
		data, err := uiFS.ReadFile("ui.html")
		if err != nil {
			http.Error(w, "setup page is missing", http.StatusInternalServerError)
			return
		}
		w.Header().Set("Content-Type", "text/html; charset=utf-8")
		w.Header().Set("Cache-Control", "no-store")
		_, _ = w.Write(data)
	})
	auth := func(h http.HandlerFunc) http.HandlerFunc {
		return func(w http.ResponseWriter, r *http.Request) {
			got := r.Header.Get("X-Setup-Token")
			if got == "" {
				got = r.URL.Query().Get("token")
			}
			if subtle.ConstantTimeCompare([]byte(got), []byte(token)) != 1 {
				writeErr(w, http.StatusForbidden, errors.New("invalid setup token: open the URL that the installer printed"))
				return
			}
			h(w, r)
		}
	}
	mux.HandleFunc("/api/config", auth(m.handleConfig))
	mux.HandleFunc("/api/status", auth(m.handleStatus))
	mux.HandleFunc("/api/start", auth(m.handleStart))
	mux.HandleFunc("/api/stop", auth(m.handleStop))
	return mux
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

func writeErr(w http.ResponseWriter, status int, err error) {
	writeJSON(w, status, map[string]string{"error": err.Error()})
}

func (m *Manager) handleConfig(w http.ResponseWriter, r *http.Request) {
	switch r.Method {
	case http.MethodGet:
		writeJSON(w, http.StatusOK, m.ConfigResponse())
	case http.MethodPut:
		r.Body = http.MaxBytesReader(w, r.Body, 1<<20)
		var s Settings
		dec := json.NewDecoder(r.Body)
		dec.DisallowUnknownFields()
		if err := dec.Decode(&s); err != nil {
			writeErr(w, http.StatusBadRequest, fmt.Errorf("bad configuration: %w", err))
			return
		}
		if err := m.Save(s); err != nil {
			writeErr(w, http.StatusBadRequest, err)
			return
		}
		writeJSON(w, http.StatusOK, m.ConfigResponse())
	default:
		w.Header().Set("Allow", "GET, PUT")
		writeErr(w, http.StatusMethodNotAllowed, errors.New("method not allowed"))
	}
}

func (m *Manager) handleStatus(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeErr(w, http.StatusMethodNotAllowed, errors.New("method not allowed"))
		return
	}
	writeJSON(w, http.StatusOK, m.Status())
}

func (m *Manager) handleStart(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, errors.New("method not allowed"))
		return
	}
	if err := m.Start(); err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	writeJSON(w, http.StatusOK, m.Status())
}

func (m *Manager) handleStop(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, errors.New("method not allowed"))
		return
	}
	_ = m.Stop()
	writeJSON(w, http.StatusOK, m.Status())
}

func setupURLs(addr, token string) []string {
	host, port, err := net.SplitHostPort(addr)
	if err != nil {
		return nil
	}
	var hosts []string
	if host == "" || host == "0.0.0.0" || host == "::" {
		hosts = localIPs()
	} else {
		hosts = []string{host}
	}
	urls := make([]string, 0, len(hosts))
	for _, h := range hosts {
		urls = append(urls, "http://"+net.JoinHostPort(h, port)+"/?token="+token)
	}
	return urls
}

// Run starts the setup web page and blocks until the process is stopped.
func Run(args []string) error {
	fs := flag.NewFlagSet("setup", flag.ContinueOnError)
	dir := fs.String("dir", "parvaz-data", "directory for server.json, certificates, and keys")
	listen := fs.String("listen", "0.0.0.0:8088", "address for the setup web page")
	if err := fs.Parse(args); err != nil {
		return err
	}
	m, err := NewManager(*dir)
	if err != nil {
		return err
	}
	tok := make([]byte, 16)
	if _, err := rand.Read(tok); err != nil {
		return err
	}
	token := config.EncodeKey(tok)

	ln, err := net.Listen("tcp", *listen)
	if err != nil {
		return fmt.Errorf("listen %s: %w", *listen, err)
	}
	httpSrv := &http.Server{
		Handler:           m.routes(token),
		ReadHeaderTimeout: 10 * time.Second,
		ErrorLog:          log.New(io.Discard, "", 0),
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	errCh := make(chan error, 1)
	go func() { errCh <- httpSrv.Serve(ln) }()
	for _, u := range setupURLs(ln.Addr().String(), token) {
		fmt.Fprintf(os.Stderr, "Parvaz setup UI: %s\n", u)
	}
	select {
	case <-ctx.Done():
		_ = m.Stop()
		_ = httpSrv.Close()
		return nil
	case err := <-errCh:
		if errors.Is(err, net.ErrClosed) || errors.Is(err, http.ErrServerClosed) {
			return nil
		}
		return err
	}
}

// trackListener remembers accepted connections so Stop can close them.
type trackListener struct {
	net.Listener
	mu     sync.Mutex
	conns  map[net.Conn]struct{}
	closed bool
}

func newTrackListener(ln net.Listener) *trackListener {
	return &trackListener{Listener: ln, conns: make(map[net.Conn]struct{})}
}

func (l *trackListener) Accept() (net.Conn, error) {
	c, err := l.Listener.Accept()
	if err != nil {
		return nil, err
	}
	tc := &trackConn{Conn: c, l: l}
	l.mu.Lock()
	if l.closed {
		l.mu.Unlock()
		_ = c.Close()
		return nil, net.ErrClosed
	}
	l.conns[tc] = struct{}{}
	l.mu.Unlock()
	return tc, nil
}

func (l *trackListener) Close() error {
	l.mu.Lock()
	if l.closed {
		l.mu.Unlock()
		return nil
	}
	l.closed = true
	conns := make([]net.Conn, 0, len(l.conns))
	for c := range l.conns {
		conns = append(conns, c)
	}
	l.conns = make(map[net.Conn]struct{})
	l.mu.Unlock()

	err := l.Listener.Close()
	for _, c := range conns {
		_ = c.Close()
	}
	return err
}

type trackConn struct {
	net.Conn
	l *trackListener
}

func (c *trackConn) Close() error {
	c.l.mu.Lock()
	delete(c.l.conns, c)
	c.l.mu.Unlock()
	return c.Conn.Close()
}
