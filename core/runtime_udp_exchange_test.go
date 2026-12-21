package main

import (
	"bytes"
	"context"
	"crypto/x509"
	"encoding/pem"
	"fmt"
	"net"
	"net/http/httptest"
	"net/netip"
	"testing"
	"time"

	C "github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/tunnel"
	"github.com/metacubex/mihomo/tunnel/statistic"
)

// A successful stream or a UDP control handshake alone does not establish
// packet delivery. Exercise the real listener, rule engine and return path.
func checkUDPExchanges(t *testing.T) {
	defer installFixture(t, "")
	server := httptest.NewTLSServer(nil)
	keyDER, err := x509.MarshalPKCS8PrivateKey(server.TLS.Certificates[0].PrivateKey)
	cert := pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: server.Certificate().Raw})
	server.Close()
	if err != nil {
		t.Fatal(err)
	}
	key := pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: keyDER})
	const id = "d7dcb6ab-548a-4522-afc3-41f1c347fe23"
	const login = "username: alice, password: local-pass"
	const users = "users: {alice: local-pass}"
	const list = "users: [{" + login + "}]"
	const uuids = "users: [{username: alice, uuid: " + id + "}]"
	const vmess = "uuid: " + id + ", alterId: 0, cipher: auto, udp: true"
	const vless = "uuid: " + id + ", udp: true"
	const ss = "cipher: aes-128-gcm, password: local-pass, udp: true"
	const dual = "token: [local-token], users: {" + id + ": local-pass}"
	const v5 = "uuid: " + id + ", password: local-pass"
	// Keep the optional JLS fallback inside the fixture even on a handshake failure.
	fallback, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		t.Fatal(err)
	}
	defer fallback.Close()
	quicUsers := fmt.Sprintf("%s, jls-upstream: {addr: '%s'}, alpn: [h3]", list, fallback.LocalAddr())
	for _, tc := range []struct {
		name, listener, proxy, in, out string
		tls                            bool
	}{
		{"socks", "socks", "socks5", list + ", udp: true", login + ", udp: true", false},
		{"socks-fallback", "socks", "socks5", list + ", udp: true", login + ", udp: true", false},
		{"socks-tls", "socks", "socks5", list + ", udp: true", login + ", tls: true, udp: true", true},
		{"mixed", "mixed", "socks5", list + ", udp: true", login + ", udp: true", false},
		{"ss", "shadowsocks", "ss", ss, ss, false},
		{"ss-uot", "shadowsocks", "ss", ss, ss + ", udp-over-tcp: true", false},
		{"ss-uot-v2", "shadowsocks", "ss", ss, ss + ", udp-over-tcp: true, udp-over-tcp-version: 2", false},
		{"snell", "snell", "snell", "psk: sample, version: 3, udp: true", "psk: sample, version: 3, udp: true", false},
		{"vmess", "vmess", "vmess", uuids, vmess, false},
		{"vmess-xudp", "vmess", "vmess", uuids, vmess + ", packet-encoding: xudp", false},
		{"vmess-packetaddr", "vmess", "vmess", uuids, vmess + ", packet-encoding: packetaddr", false},
		{"vless-packetaddr", "vless", "vless", uuids, vless + ", tls: true, packet-encoding: packetaddr", true},
		{"vless", "vless", "vless", uuids, vless + ", tls: true", true},
		{"vless-xudp", "vless", "vless", uuids, vless + ", tls: true, packet-encoding: xudp", true},
		{"trojan", "trojan", "trojan", list, "password: local-pass, udp: true", true},
		{"tuic-v4", "tuic", "tuic", dual, "token: local-token", true},
		{"tuic-v5", "tuic", "tuic", dual, v5, true},
		{"tuic-stream", "tuic", "tuic", dual, v5 + ", udp-over-stream: true", true},
		{"tuic-stream-v2", "tuic", "tuic", dual, v5 + ", udp-over-stream: true, udp-over-stream-version: 2", true},
		{"hysteria2", "hysteria2", "hysteria2", users, "password: local-pass", true},
		{"mieru-tcp", "mieru", "mieru", users + ", transport: TCP", login + ", transport: TCP, udp: true", false},
		{"mieru-udp", "mieru", "mieru", users + ", transport: UDP", login + ", transport: UDP, udp: true", false},
		{"anytls", "anytls", "anytls", users, "password: local-pass, udp: true", true},
		{"trusttunnel-h2", "trusttunnel", "trusttunnel", list + ", network: [tcp]", login + ", udp: true", true},
		{"trusttunnel-quic", "trusttunnel", "trusttunnel", list + ", network: [udp]", login + ", quic: true, udp: true", true},
		{"shadowquic", "shadowquic", "shadowquic", quicUsers, login + ", alpn: [h3]", false},
		{"sudoku", "sudoku", "sudoku", "key: test-key", "key: test-key", false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			in, out := tc.in, tc.out
			if tc.tls {
				in += fmt.Sprintf(", certificate: %q, private-key: %q", cert, key)
				if tc.proxy != "socks5" {
					out += ", sni: example.com"
				}
			}
			port := packetTestPort(t)
			// With an HTTP first match, UDP must continue to the named inbound rule.
			rules := fmt.Sprintf("'AND,((IN-NAME,local-in),(IN-PORT,%d)),DIRECT', 'IN-NAME,local-in,DIRECT', 'MATCH,REJECT'", port)
			extra := ""
			if tc.name == "socks-fallback" {
				rules = "'MATCH,tcp-only', " + rules
				extra = fmt.Sprintf(", {name: tcp-only, type: http, server: 127.0.0.1, port: %d}", port)
			}
			body := fmt.Sprintf(`listeners: [{name: local-in, type: %s, listen: 127.0.0.1, port: %d, %s}]
proxies: [{name: local-out, type: %s, server: 127.0.0.1, port: %d, %s}%s]
rules: [%s]
`, tc.listener, port, in, tc.proxy, port, out, extra, rules)
			if tc.tls {
				body += fmt.Sprintf("tls: {custom-certifactes: [%q]}\n", cert)
			}
			installFixture(t, body)
			if extra != "" {
				if first := tunnel.Proxies()["tcp-only"]; first == nil || first.SupportUDP() {
					t.Fatal("expected a TCP-only first match")
				}
			}
			proxy := tunnel.Proxies()["local-out"]
			if proxy == nil || !proxy.SupportUDP() {
				t.Fatal("missing UDP-capable proxy")
			}
			exchangePackets(t, proxy, port)
			if extra != "" {
				rules := tunnel.Rules()
				if len(rules) < 2 || rules[0].RuleType() != C.MATCH || rules[0].Adapter() != "tcp-only" {
					t.Fatal("missing first rule")
				}
				first, ok := rules[0].(C.RuleWrapper)
				if !ok || first.HitCount() == 0 {
					t.Fatalf("first rule was not matched (%T)", rules[0])
				}
			}
		})
	}
}

// A listener can need either or both transports. Pick a port free for both.
func packetTestPort(t *testing.T) int {
	t.Helper()
	for attempt := 0; attempt < 10; attempt++ {
		tcp, port := loopbackSocket(t)
		sock, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1), Port: port})
		tcp.Close()
		if err == nil {
			sock.Close()
			return port
		}
	}
	t.Fatal("no shared loopback TCP/UDP port available")
	return 0
}

func exchangePackets(t *testing.T, proxy C.Proxy, port int) {
	t.Helper()
	addr := netip.MustParseAddr("127.0.0.1")
	server, err := net.ListenUDP("udp4", net.UDPAddrFromAddrPort(netip.AddrPortFrom(addr, 0)))
	if err != nil {
		t.Fatal(err)
	}
	defer server.Close()
	dst := server.LocalAddr().(*net.UDPAddr)
	ctx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
	defer cancel()
	meta := &C.Metadata{NetWork: C.UDP, DstIP: addr, DstPort: uint16(dst.Port)}
	previous := make(map[string]bool)
	statistic.DefaultManager.Range(func(tr statistic.Tracker) bool { previous[tr.ID()] = true; return true })
	raw, err := proxy.ListenPacketContext(ctx, meta)
	if err != nil {
		t.Fatal(err)
	}
	// Isolate this outbound from the inbound rule's separate DIRECT connection.
	manager := new(statistic.Manager)
	c := statistic.NewUDPTracker(raw, manager, meta, nil, 0, 0, true)
	defer c.Close()
	deadline, _ := ctx.Deadline()
	server.SetDeadline(deadline)
	c.SetDeadline(deadline)
	var buf [2048]byte
	var upload, download int64
	var inbound *statistic.TrackerInfo
	for seq, size := range []int{13, 513, 1137} {
		req := bytes.Repeat([]byte{byte(seq + 1)}, size)
		req[0], req[1] = 0, 0xff
		if n, e := c.WriteTo(bytes.Clone(req), dst); e != nil || n < size {
			t.Fatalf("write %d/%d: %v", n, size, e)
		}
		n, src, e := server.ReadFromUDP(buf[:])
		if e != nil || !src.IP.IsLoopback() || !bytes.Equal(buf[:n], req) {
			t.Fatalf("origin packet %d: %v", seq, e)
		}
		// The kernel may deliver the datagram before the sending goroutine
		// has returned from WriteTo. Pin the new tracker while the route is
		// live, before replying, and wait only for its atomic byte counter.
		if inbound == nil {
			statistic.DefaultManager.Range(func(tr statistic.Tracker) bool {
				if previous[tr.ID()] {
					return true
				}
				info := tr.Info()
				if info.Metadata.NetWork == C.UDP && info.Metadata.DstPort == uint16(dst.Port) && info.Metadata.InName == "local-in" {
					inbound = info
					return false
				}
				return true
			})
			if inbound == nil {
				t.Fatal("missing inbound tracker")
			}
			if inbound.Metadata.InPort != uint16(port) || inbound.Rule != C.AND.String() || inbound.Chain.String() != "DIRECT" {
				t.Errorf("got inbound port %d (want %d), rule %s via %s", inbound.Metadata.InPort, port, inbound.Rule, inbound.Chain.String())
			}
		}
		upload += int64(len(req))
		for inbound.UploadTotal.Load() < upload && time.Now().Before(deadline) {
			time.Sleep(time.Millisecond)
		}
		if u := inbound.UploadTotal.Load(); u != upload {
			t.Fatalf("inbound upload after packet %d = %d, want %d", seq, u, upload)
		}
		resp := append([]byte{0x7e}, req...)
		if _, e = server.WriteToUDP(resp, src); e != nil {
			t.Fatal(e)
		}
		n, from, e := c.ReadFrom(buf[:])
		if e != nil || from == nil || from.String() != dst.String() || !bytes.Equal(buf[:n], resp) {
			t.Fatalf("response packet %d (%d bytes, from %v): %v", seq, n, from, e)
		}
		download += int64(len(resp))
		if d := inbound.DownloadTotal.Load(); d != download {
			t.Fatalf("inbound download after packet %d = %d, want %d", seq, d, download)
		}
	}
	for name, totals := range map[string]func() (int64, int64){
		"all": manager.Total, "proxied": manager.ProxyTotal,
		"connection": func() (int64, int64) { return c.UploadTotal.Load(), c.DownloadTotal.Load() },
	} {
		if u, d := totals(); u != upload || d != download {
			t.Errorf("%s bytes = (%d,%d), want (%d,%d)", name, u, d, upload, download)
		}
	}
}
