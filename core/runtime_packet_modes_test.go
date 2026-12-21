package main

import (
	"encoding/json"
	"os"
	"testing"

	"github.com/metacubex/mihomo/adapter"
	"github.com/metacubex/mihomo/adapter/provider"
)

// Share synthetic inputs with Flutter. ParseProxy checks the real constructor,
// but cannot establish packet delivery or expose the negotiated wire version.
func TestPacketModeConstruction(t *testing.T) {
	b, err := os.ReadFile("testdata/runtime_packet_modes.json")
	if err != nil {
		t.Fatal(err)
	}
	var cases []struct {
		Type     string
		Options  map[string]any
		Expected string
	}
	if err = json.Unmarshal(b, &cases); err != nil || len(cases) != 28 {
		t.Fatalf("packet fixtures %d: %v", len(cases), err)
	}
	for _, tc := range cases {
		t.Run(tc.Type, func(t *testing.T) {
			row := map[string]any{"name": "fixture", "type": tc.Type, "server": "127.0.0.1", "port": 443, "udp": true}
			switch tc.Type {
			case "vmess", "vless":
				row["uuid"] = "d7dcb6ab-548a-4522-afc3-41f1c347fe23"
				if tc.Type == "vmess" {
					row["alterId"] = 0
					row["cipher"] = "auto"
				}
			case "ss":
				row["cipher"] = "aes-128-gcm"
				row["password"] = "local-pass"
			case "tuic":
				row["token"] = "sample"
			}
			for k, v := range tc.Options {
				row[k] = v
			}
			proxy, err := adapter.ParseProxy(row)
			if tc.Expected == "invalid" {
				if err == nil {
					proxy.Close()
					t.Fatal("expected rejection")
				}
				return
			}
			if err != nil {
				t.Fatal(err)
			}
			defer proxy.Close()
			if proxy.SupportUDP() != (tc.Expected != "UDP is off") {
				t.Fatal("UDP capability mismatch")
			}
			info := proxy.ProxyInfo()
			switch tc.Expected {
			case "XUDP", "PacketAddr", "standard UDP":
				if info.XUDP != (tc.Expected == "XUDP") {
					t.Fatal("XUDP capability mismatch")
				}
			case "Multiplexing":
				if !info.SMUX || !proxy.SupportUOT() {
					t.Fatal("expected multiplexed UDP")
				}
			case "native UDP", "UDP over TCP v1", "UDP over TCP v2":
				if proxy.SupportUOT() != (tc.Expected != "native UDP") {
					t.Fatal("UoT capability mismatch")
				}
			}
		})
	}
}

// Prove selection precedes construction using one deliberately invalid SS
// version. Neither the provider nor any adapter is initialized for traffic.
func TestPacketProviderSelection(t *testing.T) {
	for _, tc := range []struct {
		name, key, value string
		duplicate, valid bool
	}{
		{"reject-included", "", "", false, false},
		{"exclude-type", "exclude-type", "trojan|SS", false, true},
		{"filter", "filter", "^first$", false, true},
		{"exclude-regex", "exclude-filter", "^second$", false, true},
		{"deduplicate", "", "", true, true},
		{"exclude-before-dedup", "exclude-type", "socks5", true, false},
		{"provider-no-underscore", "exclude_type", "ss", false, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			name := "second"
			if tc.duplicate {
				name = "first"
			}
			src := map[string]any{
				"type":         "inline",
				"health-check": map[string]any{"enable": false},
				"payload": []any{
					map[string]any{"name": "first", "type": "socks5", "server": "127.0.0.1", "port": 443},
					map[string]any{"name": name, "type": "ss", "server": "127.0.0.1", "port": 443, "cipher": "aes-128-gcm", "password": "fixture", "udp-over-tcp-version": 3},
				},
			}
			if tc.key != "" {
				src[tc.key] = tc.value
			}
			p, err := provider.ParseProxyProvider("synthetic", src, nil)
			if err == nil {
				defer p.(*provider.InlineProvider).Close()
			}
			if (err == nil) != tc.valid {
				t.Fatalf("unexpected provider selection: %v", err)
			}
			if tc.valid && (len(p.Proxies()) != 1 || p.Proxies()[0].Name() != "first") {
				t.Fatal("unexpected provider content")
			}
		})
	}
}
