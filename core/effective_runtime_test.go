package main

import (
	"encoding/json"
	"strings"
	"testing"
)

func TestEffectiveRuntimeRequiresDigestAndRedacts(t *testing.T) {
	old, groups, sha := currentConfig, currentGroups, activeConfigSHA
	t.Cleanup(func() { currentConfig, currentGroups, activeConfigSHA = old, groups, sha })
	doc := []byte(`secret: sentinel
authentication: [user:sentinel]
global-ua: sentinel
proxies: [{name: sentinel, type: direct}]
proxy-groups: [{name: select1, type: select, proxies: [sentinel]}]
rules: ["MATCH,DIRECT"]
dns:
  enable: true
  respect-rules: true
  nameserver: [https://sentinel.example/dns-query]
  proxy-server-nameserver: [1.1.1.1]
`)
	var err error
	currentConfig, currentGroups, err = prepareDocument(doc)
	if err != nil {
		t.Fatal(err)
	}
	activeConfigSHA = documentSHA(doc)
	if effectiveRuntime("") != nil || effectiveRuntime("wrong") != nil {
		t.Fatal("unverified snapshot")
	}
	snap := effectiveRuntime(activeConfigSHA)
	wire, err := json.Marshal(snap)
	if err != nil || strings.Contains(string(wire), "sentinel") || len(snap) != 3 {
		t.Fatalf("unexpected snapshot %s", wire)
	}
	live := snap["live"].(map[string]any)
	fields := strings.Fields("mixed-port port socks-port mode log-level ipv6 allow-lan tcp-concurrent unified-delay find-process-mode keep-alive-interval geodata-loader sniffer")
	if len(live) != len(fields) {
		t.Fatal("unexpected live fields")
	}
	for _, key := range fields {
		if _, ok := live[key]; !ok {
			t.Fatal(key)
		}
	}
	if len(live["sniffer"].(map[string]bool)) != 1 {
		t.Fatal("sniffer fields")
	}
	parsed := snap["parsed"].(map[string]any)
	dns := parsed["dns"].(map[string]any)
	if len(parsed) != 1 || len(dns) != 5 || dns["respect-rules"] != true {
		t.Fatal("unexpected DNS snapshot")
	}
	counts := snap["parsedCounts"].(map[string]int)
	if len(counts) != 3 || counts["rules"] != 1 || counts["proxies"] != 1 || counts["proxy-groups"] != 1 {
		t.Fatal(counts)
	}
}
