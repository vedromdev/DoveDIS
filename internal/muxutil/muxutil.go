// Package muxutil returns the yamux settings used by both sides of a tunnel.
package muxutil

import (
	"io"
	"time"

	"github.com/hashicorp/yamux"
)

// Config returns a quiet, tuned yamux configuration.
func Config() *yamux.Config {
	cfg := yamux.DefaultConfig()
	cfg.EnableKeepAlive = true
	cfg.KeepAliveInterval = 30 * time.Second
	cfg.ConnectionWriteTimeout = 10 * time.Second
	cfg.StreamCloseTimeout = 30 * time.Second
	cfg.MaxStreamWindowSize = 1 << 20
	cfg.AcceptBacklog = 256
	cfg.LogOutput = io.Discard
	return cfg
}
