package main

import (
	"encoding/json"
	"github.com/metacubex/mihomo/config"
	"strings"
	"testing"
)

func TestBoundedReadback(t *testing.T) {
	old, digest := currentConfig, activeConfigSHA
	defer func() { currentConfig, activeConfigSHA = old, digest }()
	currentConfig = &config.Config{DNS: &config.DNS{Enable: true}}
	activeConfigSHA = "abc"
	if effectiveRuntime("") != nil || effectiveRuntime("old") != nil {
		t.Fatal("stale read")
	}
	b, err := json.Marshal(effectiveRuntime("abc"))
	if err != nil || !strings.Contains(string(b), "mixed-port") || !strings.Contains(string(b), "dns") || strings.Contains(string(b), "authentication") {
		t.Fatal("invalid readback")
	}
}

func TestRuntimeEvidenceSeparatesGeneralAndDNS(t *testing.T) {
	const secret = "PRIVATE_SENTINEL"
	g := &config.General{
		Inbound:  config.Inbound{Authentication: []string{secret}},
		GlobalUA: secret, GeoXUrl: config.GeoXUrl{Mmdb: "https://example.invalid/" + secret},
		KeepAliveIdle: 17, KeepAliveInterval: 9, DisableKeepAlive: false, ETagSupport: true, Sniffing: true,
	}
	d := &config.DNS{DirectFollowPolicy: true, FallbackLazyQuery: false, ListenRoutingMark: 12}
	snapshot := runtimeSnapshot("test", g, d)
	live := snapshot["live"].(map[string]any)
	if live["keep-alive-idle"] != 17 || live["keep-alive-interval"] != 9 ||
		live["disable-keep-alive"] != false || live["etag-support"] != true ||
		live["sniffer"].(map[string]any)["enable"] != true {
		t.Fatal("general values or types changed")
	}
	dns := snapshot["parsed"].(map[string]any)["dns"].(map[string]any)
	if dns["direct-nameserver-follow-policy"] != true || dns["fallback-lazy-query"] != false ||
		dns["listen-routing-mark"] != 12 || live["dns"] != nil {
		t.Fatal("parsed values are not live observations")
	}
	payload, err := json.Marshal(snapshot)
	if err != nil || strings.Contains(string(payload), secret) {
		t.Fatal("unsafe snapshot")
	}
	if len(runtimeSnapshot("test", g, nil)["parsed"].(map[string]any)) != 0 {
		t.Fatal("missing DNS must be absent")
	}
}
