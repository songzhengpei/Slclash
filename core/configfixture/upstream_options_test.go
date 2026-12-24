package configfixture

import (
	"encoding/json"
	"testing"

	"github.com/metacubex/mihomo/adapter"
	"github.com/metacubex/mihomo/common/convert"
	"github.com/metacubex/mihomo/config"
	"github.com/metacubex/mihomo/constant"
)

func TestUpstreamMobileOptions(t *testing.T) {
	raw, err := config.UnmarshalRawConfig([]byte(`
dns:
  enhanced-mode: fake-ip
  fake-ip-disable-mapping: true
proxies:
  - {name: snell6, type: snell, server: 192.0.2.1, port: 443, version: 6, psk: fake-test-credential, userkey: test-id}
  - name: relay
    type: gost-relay
    server: 192.0.2.1
    port: 443
    ws: true
    ws-opts:
      path: /relay
      headers: {Host: relay.example}
  - name: http2
    type: vless
    uuid: 00000000-0000-4000-8000-000000000001
    server: 192.0.2.1
    port: 443
    network: xhttp
    xhttp-opts:
      mode: stream-up
      max-receive-buffer-per-stream: 8388608
      download-settings:
        max-receive-buffer-per-stream: 0
`))
	if err != nil {
		t.Fatal(err)
	}
	if raw.Tun.Stack != constant.TunMips {
		t.Fatalf("Mihomo now defaults to %s; review the Android TUN default and picker", raw.Tun.Stack)
	}
	body, err := json.Marshal(raw)
	if err != nil {
		t.Fatal(err)
	}
	var bridge struct {
		DNS     map[string]any
		Proxies []map[string]any
	}
	if err = json.Unmarshal(body, &bridge); err != nil {
		t.Fatal(err)
	}
	if bridge.DNS["fake-ip-disable-mapping"] != true || len(bridge.Proxies) != 3 {
		t.Fatal("bridge lost DNS or proxy settings")
	}
	for _, item := range bridge.Proxies {
		proxy, err := adapter.ParseProxy(item)
		if err != nil {
			t.Fatalf("%s: %v", item["name"], err)
		}
		proxy.Close()
	}
	snell, relay, window := bridge.Proxies[0], bridge.Proxies[1], bridge.Proxies[2]["xhttp-opts"].(map[string]any)
	if snell["userkey"] != "test-id" || relay["ws"] != true || relay["ws-opts"].(map[string]any)["headers"].(map[string]any)["Host"] != "relay.example" {
		t.Fatal("proxy options were lost")
	}
	if window["max-receive-buffer-per-stream"] != float64(8388608) || window["download-settings"].(map[string]any)["max-receive-buffer-per-stream"] != float64(0) {
		t.Fatal("explicit default must not be replaced with inherited window")
	}
	snell["version"] = 4
	if p, err := adapter.ParseProxy(snell); err == nil {
		p.Close()
		t.Fatal("v4 silently accepted a v6-only userkey")
	}
}

func TestHysteriaImportEscapedAuthAndIPv6Hopping(t *testing.T) {
	nodes, err := convert.ConvertsV2Ray([]byte("hy2://example%2Buser@[2001:db8::1]:443,5000-6000/#hop"))
	if err != nil || len(nodes) != 1 {
		t.Fatalf("import failed: %v", err)
	}
	node := nodes[0]
	if node["password"] != "example+user" || node["server"] != "2001:db8::1" || node["ports"] != "443,5000-6000" {
		t.Fatal("invalid userinfo, address or port range")
	}
}
