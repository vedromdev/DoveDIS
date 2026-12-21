// Package config holds the JSON configuration shared by the server and client.
package config

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"strings"
	"time"
)

// User is one PSK identity on the server.
type User struct {
	Name  string `json:"name,omitempty"`
	KeyID string `json:"key_id"`
	PSK   string `json:"psk"`
}

// Server is the server configuration.
type Server struct {
	Listen      string `json:"listen"`
	WSListen    string `json:"ws_listen,omitempty"`
	Cert        string `json:"cert"`
	Key         string `json:"key"`
	WSPath      string `json:"ws_path,omitempty"`
	DecoyRoot   string `json:"decoy_root,omitempty"`
	Users       []User `json:"users"`
	DialTimeout string `json:"dial_timeout,omitempty"`
}

// Client is the client configuration.
type Client struct {
	Server         string `json:"server"`
	SNI            string `json:"sni,omitempty"`
	Transport      string `json:"transport,omitempty"`
	WSPath         string `json:"ws_path,omitempty"`
	WSHost         string `json:"ws_host,omitempty"`
	Fingerprint    string `json:"fingerprint,omitempty"`
	Verify         string `json:"verify,omitempty"`
	SPKISHA256     string `json:"spki_sha256,omitempty"`
	KeyID          string `json:"key_id"`
	PSK            string `json:"psk"`
	Listen         string `json:"listen,omitempty"`
	Padding        *bool  `json:"padding,omitempty"`
	ConnectTimeout string `json:"connect_timeout,omitempty"`
}

// Load reads a JSON config file and rejects unknown fields.
func Load(path string, v any) error {
	data, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	dec := json.NewDecoder(bytes.NewReader(data))
	dec.DisallowUnknownFields()
	if err := dec.Decode(v); err != nil {
		return fmt.Errorf("%s: %w", path, err)
	}
	if err := dec.Decode(&struct{}{}); !errors.Is(err, io.EOF) {
		return fmt.Errorf("%s: unexpected data after the JSON object", path)
	}
	return nil
}

// EncodeKey encodes bytes as unpadded base64url.
func EncodeKey(b []byte) string {
	return base64.RawURLEncoding.EncodeToString(b)
}

// DecodeKey decodes base64url or standard base64 and checks the exact byte length.
func DecodeKey(s string, size int, what string) ([]byte, error) {
	s = strings.TrimSpace(s)
	encodings := []*base64.Encoding{
		base64.RawURLEncoding,
		base64.URLEncoding,
		base64.RawStdEncoding,
		base64.StdEncoding,
	}
	var lastErr error
	for _, enc := range encodings {
		b, err := enc.DecodeString(s)
		if err != nil {
			lastErr = err
			continue
		}
		if len(b) != size {
			return nil, fmt.Errorf("%s: must be %d bytes, got %d", what, size, len(b))
		}
		return b, nil
	}
	return nil, fmt.Errorf("%s: invalid base64: %v", what, lastErr)
}

// ParseDuration parses an optional Go duration string and applies a default.
func ParseDuration(s string, def time.Duration, what string) (time.Duration, error) {
	if strings.TrimSpace(s) == "" {
		return def, nil
	}
	d, err := time.ParseDuration(s)
	if err != nil {
		return 0, fmt.Errorf("%s: %w", what, err)
	}
	if d <= 0 {
		return 0, fmt.Errorf("%s: must be positive", what)
	}
	return d, nil
}
