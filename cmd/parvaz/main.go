// Command parvaz is the server, client, and key/certificate helper for the
// Parvaz proxy protocol.
package main

import (
	"context"
	"crypto/rand"
	"encoding/json"
	"encoding/pem"
	"errors"
	"flag"
	"fmt"
	"log"
	"net"
	"os"
	"os/signal"
	"syscall"

	"parvaz/internal/certutil"
	"parvaz/internal/client"
	"parvaz/internal/config"
	"parvaz/internal/protocol"
	"parvaz/internal/server"
	"parvaz/internal/setup"
)

const version = "0.1.0"

func main() {
	log.SetFlags(0)
	if len(os.Args) < 2 {
		usage()
		os.Exit(2)
	}
	var err error
	switch os.Args[1] {
	case "server":
		err = runServer(os.Args[2:])
	case "client":
		err = runClient(os.Args[2:])
	case "keygen":
		err = runKeygen(os.Args[2:])
	case "pin":
		err = runPin(os.Args[2:])
	case "cert":
		err = runCert(os.Args[2:])
	case "setup":
		err = setup.Run(os.Args[2:])
	case "version", "-v", "--version":
		fmt.Println("parvaz " + version)
		return
	case "help", "-h", "--help":
		usage()
		return
	default:
		usage()
		os.Exit(2)
	}
	if err != nil {
		log.Printf("error: %v", err)
		os.Exit(1)
	}
}

func usage() {
	fmt.Fprint(os.Stderr, `parvaz - experimental censorship-resistant proxy protocol

Usage:
  parvaz server -config server.json
  parvaz client -config client.json
  parvaz keygen [-name NAME]
  parvaz pin -cert cert.pem
  parvaz cert -host example.com [-out cert.pem] [-key key.pem] [-days 365]
  parvaz setup [-dir parvaz-data] [-listen 0.0.0.0:8088]
  parvaz version
`)
}

func runServer(args []string) error {
	fs := flag.NewFlagSet("server", flag.ContinueOnError)
	cfgPath := fs.String("config", "server.json", "path to server JSON config")
	if err := fs.Parse(args); err != nil {
		return err
	}
	var cfg config.Server
	if err := config.Load(*cfgPath, &cfg); err != nil {
		return err
	}
	srv, err := server.New(cfg)
	if err != nil {
		return err
	}
	tlsLn, err := net.Listen("tcp", cfg.Listen)
	if err != nil {
		return fmt.Errorf("listen %s: %w", cfg.Listen, err)
	}
	defer tlsLn.Close()
	log.Printf("parvaz server: TLS listening on %s (ws_path %s)", tlsLn.Addr(), srv.WSPath())

	var wsLn net.Listener
	if cfg.WSListen != "" {
		wsLn, err = net.Listen("tcp", cfg.WSListen)
		if err != nil {
			return fmt.Errorf("ws_listen %s: %w", cfg.WSListen, err)
		}
		defer wsLn.Close()
		log.Printf("parvaz server: plain HTTP/WS listening on %s (put a TLS reverse proxy or CDN in front)", wsLn.Addr())
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	errCh := make(chan error, 2)
	go func() { errCh <- srv.ServeTLS(tlsLn) }()
	if wsLn != nil {
		go func() { errCh <- srv.ServeWS(wsLn) }()
	}
	select {
	case <-ctx.Done():
		return nil
	case err := <-errCh:
		if errors.Is(err, net.ErrClosed) {
			return nil
		}
		return err
	}
}

func runClient(args []string) error {
	fs := flag.NewFlagSet("client", flag.ContinueOnError)
	cfgPath := fs.String("config", "client.json", "path to client JSON config")
	if err := fs.Parse(args); err != nil {
		return err
	}
	var cfg config.Client
	if err := config.Load(*cfgPath, &cfg); err != nil {
		return err
	}
	cl, err := client.New(cfg)
	if err != nil {
		return err
	}
	ln, err := net.Listen("tcp", cl.ListenAddr())
	if err != nil {
		return fmt.Errorf("listen %s: %w", cl.ListenAddr(), err)
	}
	log.Printf("parvaz client: SOCKS5 listening on %s -> %s", ln.Addr(), cfg.Server)
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	err = cl.Serve(ctx, ln)
	_ = cl.Close()
	return err
}

func runKeygen(args []string) error {
	fs := flag.NewFlagSet("keygen", flag.ContinueOnError)
	name := fs.String("name", "", "optional user label")
	if err := fs.Parse(args); err != nil {
		return err
	}
	keyID := make([]byte, protocol.KeyIDSize)
	psk := make([]byte, protocol.PSKSize)
	if _, err := rand.Read(keyID); err != nil {
		return err
	}
	if _, err := rand.Read(psk); err != nil {
		return err
	}
	enc := json.NewEncoder(os.Stdout)
	enc.SetIndent("", "  ")
	return enc.Encode(config.User{
		Name:  *name,
		KeyID: config.EncodeKey(keyID),
		PSK:   config.EncodeKey(psk),
	})
}

func runPin(args []string) error {
	fs := flag.NewFlagSet("pin", flag.ContinueOnError)
	certPath := fs.String("cert", "cert.pem", "path to a PEM certificate")
	if err := fs.Parse(args); err != nil {
		return err
	}
	data, err := os.ReadFile(*certPath)
	if err != nil {
		return err
	}
	for {
		block, rest := pem.Decode(data)
		if block == nil {
			return errors.New("no CERTIFICATE block found")
		}
		if block.Type == "CERTIFICATE" {
			pin, err := certutil.SPKIPin(block.Bytes)
			if err != nil {
				return err
			}
			fmt.Println(config.EncodeKey(pin))
			return nil
		}
		data = rest
	}
}

func runCert(args []string) error {
	fs := flag.NewFlagSet("cert", flag.ContinueOnError)
	host := fs.String("host", "", "DNS name or IP address for the certificate (required)")
	out := fs.String("out", "cert.pem", "output certificate path")
	keyOut := fs.String("key", "key.pem", "output private key path")
	days := fs.Int("days", 365, "validity in days")
	if err := fs.Parse(args); err != nil {
		return err
	}
	if *host == "" {
		return errors.New("-host is required")
	}
	if *days < 1 || *days > 3650 {
		return errors.New("-days must be between 1 and 3650")
	}
	certPEM, keyPEM, pin, err := certutil.SelfSigned(*host, *days)
	if err != nil {
		return err
	}
	if err := os.WriteFile(*out, certPEM, 0o644); err != nil {
		return err
	}
	if err := os.WriteFile(*keyOut, keyPEM, 0o600); err != nil {
		return err
	}
	fmt.Fprintf(os.Stderr, "wrote %s and %s (self-signed; use pin verification or replace it with an ACME certificate)\n", *out, *keyOut)
	fmt.Println(config.EncodeKey(pin))
	return nil
}
