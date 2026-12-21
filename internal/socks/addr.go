// Package socks implements a small SOCKS5 proxy (CONNECT and UDP ASSOCIATE)
// and the address encoding shared with the Parvaz server.
package socks

import (
	"bytes"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"net"
	"strings"
)

// SOCKS5 constants.
const (
	Version         = 5
	CmdConnect      = 1
	CmdUDPAssociate = 3

	AtypIPv4   = 1
	AtypDomain = 3
	AtypIPv6   = 4

	RepSuccess        = 0
	RepGeneralFailure = 1
	RepNotAllowed     = 2

	// MaxPacket is the largest UDP packet that can be framed with a uint16 length.
	MaxPacket = 65535
)

// Stream command bytes used inside a Parvaz stream.
const (
	StreamTCP = 1
	StreamUDP = 2
)

// ReadDest reads an ATYP + address + port from r.
// It returns the host, the port, and the exact raw bytes consumed.
func ReadDest(r io.Reader) (host string, port uint16, raw []byte, err error) {
	var atyp [1]byte
	if _, err := io.ReadFull(r, atyp[:]); err != nil {
		return "", 0, nil, err
	}
	raw = append(raw, atyp[0])
	switch atyp[0] {
	case AtypIPv4:
		ip := make([]byte, net.IPv4len)
		if _, err := io.ReadFull(r, ip); err != nil {
			return "", 0, nil, err
		}
		raw = append(raw, ip...)
		host = net.IP(ip).String()
	case AtypIPv6:
		ip := make([]byte, net.IPv6len)
		if _, err := io.ReadFull(r, ip); err != nil {
			return "", 0, nil, err
		}
		raw = append(raw, ip...)
		host = net.IP(ip).String()
	case AtypDomain:
		var ln [1]byte
		if _, err := io.ReadFull(r, ln[:]); err != nil {
			return "", 0, nil, err
		}
		if ln[0] == 0 {
			return "", 0, nil, errors.New("socks: empty domain")
		}
		name := make([]byte, int(ln[0]))
		if _, err := io.ReadFull(r, name); err != nil {
			return "", 0, nil, err
		}
		raw = append(raw, ln[0])
		raw = append(raw, name...)
		host = string(name)
	default:
		return "", 0, nil, fmt.Errorf("socks: unsupported address type %d", atyp[0])
	}
	var pb [2]byte
	if _, err := io.ReadFull(r, pb[:]); err != nil {
		return "", 0, nil, err
	}
	raw = append(raw, pb[:]...)
	port = binary.BigEndian.Uint16(pb[:])
	return host, port, raw, nil
}

// ParseDest parses an address at the start of p and returns the remainder.
func ParseDest(p []byte) (host string, port uint16, rest []byte, err error) {
	br := bytes.NewReader(p)
	host, port, raw, err := ReadDest(br)
	if err != nil {
		return "", 0, nil, err
	}
	return host, port, p[len(raw):], nil
}

// AppendDest encodes host and port as ATYP + address + port.
func AppendDest(dst []byte, host string, port uint16) ([]byte, error) {
	host = strings.TrimSpace(host)
	if strings.HasPrefix(host, "[") && strings.HasSuffix(host, "]") {
		host = host[1 : len(host)-1]
	}
	if ip := net.ParseIP(host); ip != nil {
		if ip4 := ip.To4(); ip4 != nil {
			dst = append(dst, AtypIPv4)
			dst = append(dst, ip4...)
		} else {
			dst = append(dst, AtypIPv6)
			dst = append(dst, ip.To16()...)
		}
	} else {
		if len(host) == 0 {
			return nil, errors.New("socks: empty host")
		}
		if len(host) > 255 {
			return nil, errors.New("socks: domain is longer than 255 bytes")
		}
		dst = append(dst, AtypDomain, byte(len(host)))
		dst = append(dst, host...)
	}
	dst = append(dst, byte(port>>8), byte(port))
	return dst, nil
}

// ParseUDPDatagram parses a SOCKS5 UDP request header (RSV, FRAG, ATYP, DST, PORT, DATA).
func ParseUDPDatagram(p []byte) (host string, port uint16, payload []byte, err error) {
	if len(p) < 4 {
		return "", 0, nil, errors.New("socks: short UDP datagram")
	}
	if p[0] != 0 || p[1] != 0 {
		return "", 0, nil, errors.New("socks: invalid UDP reserved field")
	}
	if p[2] != 0 {
		return "", 0, nil, errors.New("socks: fragmented UDP datagrams are not supported")
	}
	host, port, rest, err := ParseDest(p[3:])
	if err != nil {
		return "", 0, nil, err
	}
	return host, port, rest, nil
}

// AppendUDPDatagram builds a SOCKS5 UDP datagram.
func AppendUDPDatagram(dst []byte, host string, port uint16, payload []byte) ([]byte, error) {
	dst = append(dst, 0, 0, 0)
	dst, err := AppendDest(dst, host, port)
	if err != nil {
		return nil, err
	}
	return append(dst, payload...), nil
}

// WritePacket writes one length-prefixed UDP datagram onto a Parvaz stream.
func WritePacket(w io.Writer, p []byte) error {
	if len(p) > MaxPacket {
		return errors.New("socks: UDP packet is too large")
	}
	var hdr [2]byte
	binary.BigEndian.PutUint16(hdr[:], uint16(len(p)))
	if err := writeAll(w, hdr[:]); err != nil {
		return err
	}
	return writeAll(w, p)
}

// ReadPacket reads one length-prefixed UDP datagram from a Parvaz stream.
func ReadPacket(r io.Reader, max int) ([]byte, error) {
	var hdr [2]byte
	if _, err := io.ReadFull(r, hdr[:]); err != nil {
		return nil, err
	}
	n := int(binary.BigEndian.Uint16(hdr[:]))
	if n > max {
		return nil, fmt.Errorf("socks: UDP packet of %d bytes exceeds limit %d", n, max)
	}
	p := make([]byte, n)
	if _, err := io.ReadFull(r, p); err != nil {
		return nil, err
	}
	return p, nil
}

func writeAll(w io.Writer, p []byte) error {
	for len(p) > 0 {
		n, err := w.Write(p)
		if err != nil {
			return err
		}
		if n <= 0 {
			return io.ErrShortWrite
		}
		p = p[n:]
	}
	return nil
}
