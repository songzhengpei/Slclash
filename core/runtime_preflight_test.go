package main

import "testing"

func TestRuntimeOfflinePreflight(t *testing.T) {
	active := currentConfig
	for input, want := range map[string]string{
		"vmess-config: bad":                                                                   "vmess-config",
		"ss-config: bad":                                                                      "ss-config",
		"tuic-server: {enable: true, listen: ''}":                                             "tuic-server.listen",
		"tuic-server: {enable: false, listen: ''}":                                            "",
		"vmess-config: 'vmess://local:PRIVATE@127.0.0.1:1234'":                                "",
		"tunnels: [{network: [], address: '127.0.0.1:1', target: 'test.invalid:80'}]":         "tunnels[0].network",
		"tunnels: [{network: [other], address: '127.0.0.1:1', target: 'test.invalid:80'}]":    "tunnels[0].network",
		"tunnels: [{network: [tcp], address: '127.0.0.1:1', target: 'bad'}]":                  "tunnels[0].target",
		"tunnels: [{network: [tcp], address: 'bad', target: 'test.invalid:80'}]":              "tunnels[0].address",
		"tunnels: ['tcp/udp,127.0.0.1:88,test.invalid:80,DIRECT']":                            "",
		"ntp: {enable: true, interval: 153722868}":                                            "ntp.interval",
		"ntp: {enable: true, interval: 153722867}":                                            "",
		"ntp: {enable: false, interval: 153722868}":                                           "",
		"ntp: {enable: true, interval: 0}":                                                    "",
		"listeners: [{type: tunnel, NAME: t, NETWORK: [tcp], target: '127.0.0.1:80'}]":        "",
		"listeners: [{type: tunnel, name: t, Network: [tcp], NETWORK: [udp]}]":                "listeners[0].network",
		"listeners: [{type: http, NAME: x, Name: y}]":                                         "listeners[0].name",
		"listeners: [{type: tunnel, name: t, network: []}]":                                   "listeners[0].network",
		"listeners: [{type: tunnel, name: t, network: [tcp, bad]}]":                           "listeners[0].network",
		"listeners: [{type: tunnel, name: t, network: [udp, udp]}]":                           "listeners[0].network",
		"listeners: [{type: tunnel, name: t, network: [udp, tcp], target: '127.0.0.1:80'}]":   "",
		"rules: [\"IP-CIDR,not-a-cidr,DIRECT\"]":                                              "rules[0]",
		"rules: [\"DST-PORT,99999,DIRECT\"]":                                                  "rules[0]",
		"rules: [\"AND,((RULE-SET,private),(DOMAIN,example.org)),DIRECT\"]":                   "rules[0]",
		"rules: [\"AND,((GEOIP,CN),(DOMAIN,example.org)),DIRECT\"]":                           "",
		"proxy-groups: [{type: select, name: G, proxies: []}]":                                "proxy-groups[0].proxies",
		"proxy-groups: [{type: select, name: G, proxies: [DIRECT], empty-fallback: missing}]": "proxy-groups[0].empty-fallback",
		"proxy-groups: [{type: select, name: G, include-all: true}]":                          "",

		"proxy-groups: [{type: relay, name: removed, proxies: [DIRECT]}]":                 "proxy-groups[0].type",
		"proxy-providers: {a: {type: inline, payload: [{type: unknown, name: PRIVATE}]}}": "proxy-providers.payload",
		"proxy-providers: {a: {type: inline, payload: [{type: direct, name: x}]}}":        "",

		"proxies: [invalid":                           "yaml",
		"proxies: [{type: unknown, name: PRIVATE}]":   "proxies[0].type",
		"listeners: [{type: unknown, name: PRIVATE}]": "listeners[0].type",
		"dns: {enable: true, nameserver: []}":         "dns.nameserver",
		"rules: [\"MATCH,PRIVATE\"]":                  "rules[0]",
		"rules: [\"RULE-SET,PRIVATE,DIRECT\"]":        "rules[0]",
		"rules: [\"NOPE,foo,DIRECT\"]":                "rules[0]",
		"proxy-groups: [{type: select, name: a, proxies: [b]}, {type: select, name: b, proxies: [a]}]":                                                      "proxy-groups.proxies",
		"proxy-groups: [{type: select, name: a, use: [PRIVATE]}]":                                                                                           "proxy-groups[0].use",
		"proxy-groups: [{type: select, name: a, proxies: [DIRECT]}]\nrules: [\"MATCH,a\"]":                                                                  "",
		"proxy-providers: {a: {type: http, url: https://example.invalid/PRIVATE}}\nproxy-groups: [{type: select, name: b, use: [a]}]\nrules: [\"MATCH,b\"]": "",
	} {
		if got := runtimePreflight(writeValidationConfig(t, input)); got != want {
			t.Errorf("fixture %q got %q want %q", input, got, want)
		}
		if currentConfig != active {
			t.Fatal("preflight replaced the active config")
		}
	}
}
