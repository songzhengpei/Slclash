package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net"
	"os"
	"os/exec"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/metacubex/mihomo/component/resolver"
	"github.com/metacubex/mihomo/constant"
	"github.com/miekg/dns"
)

// ApplyConfig changes process globals and launches background workers.
// Keep all fixtures synthetic and listeners on the loopback interface.
func TestRuntimeConsumers(t *testing.T) {
	if os.Getenv("SLCLASH_APPLY_FIXTURES") != "1" {
		ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
		defer cancel()
		cmd := exec.CommandContext(ctx, os.Args[0], "-test.run=^TestRuntimeConsumers$", "-test.v")
		cmd.Env = append(os.Environ(), "SLCLASH_APPLY_FIXTURES=1", "QUIC_GO_DISABLE_GSO=", "QUIC_GO_DISABLE_ECN=false")
		if out, err := cmd.CombinedOutput(); err != nil {
			t.Fatalf("%v\n%s", err, out)
		}
		return
	}
	constant.SetHomeDir(t.TempDir())
	isRunning = true
	t.Run("switch", checkRuntimeSwitch)
	t.Run("flags", checkRuntimeFlags)
	t.Run("tlsTrust", checkTLSTrust)
	t.Run("datagramAdapters", checkDatagramAdapters)
	t.Run("udpPackets", checkUDPExchanges)
	t.Run("relayTrust", checkRelayTrust)
	t.Run("accountWire", checkAccountWire)
	t.Run("sshIdentity", checkSSHIdentity)
	t.Run("dns", checkResolver)
	t.Run("dnsPaths", checkDNSPaths)
	t.Run("encryptedDNS", checkEncryptedDNS)
	t.Run("providerIdentity", checkProviderIdentity)
	t.Run("hostGeneration", checkHostGeneration)
	t.Run("dnsListen", checkDNSListen)
	t.Run("sniff", checkSniffPolicies)
	t.Run("fakeIPChange", checkFakeIPChange)
	t.Run("inbound", checkInbound)
	t.Run("legacy", checkLegacyAndForwards)
	t.Run("controller", checkController)
	t.Run("acceptedPolicy", checkAcceptedPolicy)
	t.Run("lifecycle", checkListenerLifecycle)
	t.Run("range", checkRangeRollback)
	t.Run("routes", checkRoutes)
	t.Run("clock", checkClockSwitch) // shuts down the child
}

func installFixture(t *testing.T, body string) map[string]any {
	t.Helper()
	if !strings.HasPrefix(body, "profile:") {
		body = "profile: {store-selected: false}\n" + body
	}
	buf := []byte(body)
	next, groups, err := prepareDocument(buf)
	if err != nil {
		t.Fatal(err)
	}
	digest := documentSHA(buf)
	if err = installDocumentLocked(next, groups, &SetupParams{}, digest); err != nil {
		t.Fatal(err)
	}
	if err = verifyConfiguredListeners(); err != nil {
		t.Fatal(err)
	}
	activateServicesLocked()
	result := effectiveRuntime(digest)
	if result == nil || effectiveRuntime("wrong") != nil {
		t.Fatal("wrong document identity")
	}
	return result
}

func checkRuntimeSwitch(t *testing.T) {
	baseline := installFixture(t, "experimental: {quic-go-disable-ecn: false}\n")
	changed := installFixture(t, `mode: global
log-level: warning
ipv6: false
allow-lan: true
bind-address: 127.0.0.1
tcp-concurrent: true
unified-delay: true
find-process-mode: off
geodata-mode: true
geodata-loader: standard
geosite-matcher: hybrid
geo-update-interval: 7
inbound-tfo: true
inbound-mptcp: true
keep-alive-idle: 21
keep-alive-interval: 12
disable-keep-alive: true
etag-support: false
routing-mark: 512
interface-name: lo
global-ua: fixture-private
geox-url: {mmdb: "https://fixture-private.invalid/db"}
experimental: {quic-go-disable-gso: true, quic-go-disable-ecn: true}
dns: {enable: true, use-system-hosts: true, nameserver: [127.0.0.1], default-nameserver: [127.0.0.1]}
`)
	live := changed["live"].(map[string]any)
	for key, want := range map[string]any{
		"mode": "global", "log-level": "warning", "ipv6": false, "allow-lan": true, "bind-address": "127.0.0.1",
		"tcp-concurrent": true, "unified-delay": true, "find-process-mode": "off", "geodata-mode": true,
		"geodata-loader": "standard", "geosite-matcher": "mph", "geo-update-interval": 7, "inbound-tfo": true, "inbound-mptcp": true,
		"keep-alive-idle": 21, "keep-alive-interval": 12, "disable-keep-alive": true, "etag-support": false, "routing-mark": 512, "interface-name": "lo",
	} {
		if live[key] != want {
			t.Errorf("%s: got %v want %v", key, live[key], want)
		}
	}
	matches := changed["matchesParsed"].(map[string]any)
	if matches["global-ua"] != true || matches["geox-url"].(map[string]any)["mmdb"] != true {
		t.Error("resource settings did not apply")
	}
	data, err := json.Marshal(changed)
	if err != nil || strings.Contains(string(data), "fixture-private") {
		t.Fatal("private resource values escaped")
	}
	if os.Getenv("QUIC_GO_DISABLE_GSO") != "true" || os.Getenv("QUIC_GO_DISABLE_ECN") != "true" || !resolver.CurrentDNS().DefaultHosts.UseSystemHosts {
		t.Error("initial flags did not apply")
	}
	for _, tc := range []struct {
		yaml string
		want bool
	}{
		{"{}", false}, {"geodata-mode: false", false}, {"geodata-mode: true", true},
		{"base: &b {geodata-mode: true}\n<<: *b", true},
	} {
		preview, err := normalizeRawConfig([]byte(tc.yaml))
		if err != nil || preview.GeodataMode != tc.want {
			t.Errorf("wrong preview for %s", tc.yaml)
		}
	}
	if !effectiveRuntime(changed["digest"].(string))["live"].(map[string]any)["geodata-mode"].(bool) {
		t.Error("preview changed runtime")
	}
	restored := installFixture(t, "experimental: {quic-go-disable-ecn: false}\n")
	for key, want := range baseline["live"].(map[string]any) {
		if got := restored["live"].(map[string]any)[key]; !reflect.DeepEqual(got, want) {
			t.Errorf("stale %s: got %v want %v", key, got, want)
		}
	}
	if os.Getenv("QUIC_GO_DISABLE_GSO") != "" || os.Getenv("QUIC_GO_DISABLE_ECN") != "false" {
		t.Error("stale QUIC process flags")
	}
	if resolver.CurrentDNS().DefaultHosts.UseSystemHosts {
		t.Error("stale system hosts lookup after DNS disabled")
	}
}

func checkResolver(t *testing.T) {
	conn, err := net.ListenPacket("udp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	server := &dns.Server{PacketConn: conn, Handler: dns.HandlerFunc(func(w dns.ResponseWriter, q *dns.Msg) {
		r := new(dns.Msg).SetReply(q)
		kind := q.Question[0].Qtype
		h := dns.RR_Header{Name: q.Question[0].Name, Rrtype: kind, Class: dns.ClassINET, Ttl: 5}
		if kind == dns.TypeA {
			r.Answer = []dns.RR{&dns.A{Hdr: h, A: net.ParseIP("192.0.2.1")}}
		}
		if kind == dns.TypeAAAA {
			r.Answer = []dns.RR{&dns.AAAA{Hdr: h, AAAA: net.ParseIP("2001:db8::1")}}
		}
		_ = w.WriteMsg(r)
	})}
	go func() { _ = server.ActivateAndServe() }()
	defer server.Shutdown()
	for i, flags := range [][2]bool{{true, true}, {false, true}, {true, false}, {false, false}} {
		installFixture(t, fmt.Sprintf(`ipv6: %t
dns:
  enable: true
  ipv6: %t
  use-system-hosts: false
  default-nameserver: [127.0.0.1]
  nameserver: ["%s"]
`, flags[0], flags[1], conn.LocalAddr()))
		for _, kind := range []uint16{dns.TypeA, dns.TypeAAAA} {
			ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
			msg, err := resolver.CurrentDNS().DefaultService.ServeMsg(ctx, new(dns.Msg).SetQuestion(fmt.Sprintf("case%d.invalid.", i), kind))
			cancel()
			if err != nil {
				t.Fatal(err)
			}
			want := kind == dns.TypeA || flags[0] && flags[1]
			if (len(msg.Answer) > 0) != want {
				t.Errorf("flags %v type %d: answer presence should be %v", flags, kind, want)
			}
		}
	}
	installFixture(t, "")
	if resolver.CurrentDNS().DefaultService != nil || resolver.CurrentDNS().DefaultResolver != nil || resolver.CurrentDNS().DirectHostResolver != nil || resolver.CurrentDNS().ProxyServerHostResolver != nil {
		t.Fatal("stale DNS service")
	}
}
