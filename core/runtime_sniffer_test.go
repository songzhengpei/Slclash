package main

import (
	"crypto/tls"
	"fmt"
	"io"
	"net"
	"net/netip"
	"testing"
	"time"

	N "github.com/metacubex/mihomo/common/net"
	"github.com/metacubex/mihomo/component/sniffer"
	C "github.com/metacubex/mihomo/constant"
)

// Exercise the actual parser and dispatcher with an in-memory first packet.
// No endpoint, certificate, user traffic, or device process metadata is used.
func checkSniffPolicies(t *testing.T) {
	const name = "fixture.invalid"
	const base = "sniffer:\n  enable: true\n  sniff:\n    HTTP: {ports: [80], override-destination: false}\n    TLS: {ports: [443]}\n"
	for _, tc := range []struct {
		label, extra, host   string
		port                 uint16
		mapped, hit, replace bool
	}{
		{"httpOverride", "", "", 80, false, true, false},
		{"tlsInherited", "", "", 443, false, true, true},
		{"tlsDisabledOverride", "override-destination: false", "", 443, false, true, false},
		{"portExcluded", "", "", 8080, false, false, false},
		{"pureIPDisabled", "parse-pure-ip: false", "", 80, false, false, false},
		{"knownHost", "", "known.invalid", 80, false, false, false},
		{"forced", "force-domain: ['known.invalid']", "known.invalid", 80, false, true, false},
		{"mapped", "", "known.invalid", 80, true, true, false},
		{"mappingDisabled", "force-dns-mapping: false", "known.invalid", 80, true, false, false},
		{"skipOrigin", "skip-src-address: ['192.0.2.0/24']", "", 80, false, false, false},
		{"skipTarget", "skip-dst-address: ['198.51.100.0/24']", "", 443, false, false, false},
		{"skipDetected", "skip-domain: ['fixture.invalid']", "", 80, false, false, false},
	} {
		t.Run(tc.label, func(t *testing.T) {
			doc := base + "  " + tc.extra + "\n"
			sample := installFixture(t, doc)
			if sample["live"].(map[string]any)["sniffer"].(map[string]any)["enable"] != true {
				t.Fatal("missing sniffer activation")
			}
			dispatch, err := sniffer.NewDispatcher(currentConfig.Sniffer)
			if err != nil {
				t.Fatal(err)
			}
			server, client := net.Pipe()
			defer server.Close()
			defer client.Close()
			client.SetDeadline(time.Now().Add(3 * time.Second))
			done := make(chan struct{})
			go func() {
				defer close(done)
				if tc.port == 443 {
					_ = tls.Client(client, &tls.Config{ServerName: name}).Handshake()
				} else {
					_, _ = io.WriteString(client, fmt.Sprintf("GET / HTTP/1.1\r\nHost: %s\r\n\r\n", name))
				}
			}()
			ip := netip.MustParseAddr("198.51.100.1")
			m := C.Metadata{SrcIP: netip.MustParseAddr("192.0.2.1"), DstIP: ip, DstPort: tc.port, Host: tc.host, NetWork: C.TCP}
			if tc.mapped {
				m.DNSMode = C.DNSMapping
			}
			got := dispatch.TCPSniff(N.NewBufferedConn(server), &m)
			server.Close()
			<-done
			if got != tc.hit || (m.SniffHost == name) != tc.hit {
				t.Fatalf("wrong sniff result %v", got)
			}
			if tc.replace {
				if m.Host != name || m.DstIP.IsValid() {
					t.Fatal("wrong destination override")
				}
			} else if m.Host != tc.host || m.DstIP != ip {
				t.Fatal("destination unexpectedly changed")
			}
		})
	}
	sample := installFixture(t, "sniffer: {enable: false}\n")
	if sample["live"].(map[string]any)["sniffer"].(map[string]any)["enable"] != false {
		t.Fatal("sniffer remained enabled")
	}
}
