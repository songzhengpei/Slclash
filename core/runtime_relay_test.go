package main

import (
	"context"
	"crypto/tls"
	"crypto/x509"
	"encoding/binary"
	"encoding/pem"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http/httptest"
	"net/netip"
	"path/filepath"
	"testing"
	"time"

	C "github.com/metacubex/mihomo/constant"
)

// Keep the relay address fixed across the switch. The test server acknowledges
// the CONNECT frame locally and never opens a connection to its target.
func checkRelayTrust(t *testing.T) {
	defer installFixture(t, "")
	source := httptest.NewTLSServer(nil)
	cert := pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: source.Certificate().Raw})
	config := source.TLS.Clone()
	source.Close()
	ln, port := loopbackSocket(t)
	defer ln.Close()
	done := make(chan struct{})
	go func() {
		defer close(done)
		for {
			c, err := ln.Accept()
			if err != nil {
				return
			}
			handleRelayRequest(t, tls.Server(c, config))
		}
	}()
	defer func() { ln.Close(); <-done }()
	doc := func(trust bool) string {
		if !trust {
			return ""
		}
		return fmt.Sprintf("tls: {custom-certifactes: [%q]}\n", cert)
	}
	offline := t.TempDir()
	for _, trusted := range []bool{false, true} {
		for _, udp := range []bool{false, true} {
			t.Run(fmt.Sprintf("trusted=%t/udp=%t", trusted, udp), func(t *testing.T) {
				installFixture(t, doc(trusted))
				body := doc(trusted) + fmt.Sprintf("proxies: [{name: local, type: gost-relay, server: 127.0.0.1, port: %d, tls: true, sni: example.com, udp: true, username: local-user}]\n", port)
				writeCandidateFixture(t, offline, "1.yaml", body)
				proxy, err := getMediaCheckProxy(&MediaCheckParams{ProfilePath: filepath.Join(offline, "1.yaml"), ProxyName: "local"})
				if err != nil {
					t.Fatal(err)
				}
				defer proxy.Close()
				installFixture(t, doc(!trusted))
				ctx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
				defer cancel()
				m := &C.Metadata{NetWork: C.TCP, DstIP: netip.MustParseAddr("192.0.2.1"), DstPort: 443}
				if udp {
					m.NetWork = C.UDP
					var c net.PacketConn
					c, err = proxy.ListenPacketContext(ctx, m)
					if err == nil {
						c.Close()
					}
				} else {
					var c net.Conn
					c, err = proxy.DialContext(ctx, m)
					if err == nil {
						c.Close()
					}
				}
				var unknown x509.UnknownAuthorityError
				if trusted && err != nil || !trusted && !errors.As(err, &unknown) {
					t.Fatalf("unexpected relay trust after profile switch: %v", err)
				}
			})
		}
	}
}

func handleRelayRequest(t *testing.T, c *tls.Conn) {
	defer c.Close()
	c.SetDeadline(time.Now().Add(4 * time.Second))
	if err := c.Handshake(); err != nil {
		return
	}
	var h [4]byte
	if _, err := io.ReadFull(c, h[:]); err != nil {
		t.Error(err)
		return
	}
	data := make([]byte, binary.BigEndian.Uint16(h[2:]))
	if _, err := io.ReadFull(c, data); err != nil {
		t.Error(err)
		return
	}
	if h[0] != 1 || h[1] != 1 && h[1] != 129 || len(data) < 15 || data[0] != 1 || data[3] != 10 || string(data[4:14]) != "local-user" || data[14] != 0 {
		t.Error("expected a relay request with username-only authentication")
		return
	}
	if _, err := c.Write([]byte{1, 0, 0, 0}); err != nil {
		t.Error(err)
	}
}
