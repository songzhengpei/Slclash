package main

import (
	"context"
	"crypto/x509"
	"encoding/pem"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/metacubex/mihomo/component/ca"
	"github.com/metacubex/mihomo/component/resolver"
	C "github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/transport/restls"
	"github.com/metacubex/mihomo/transport/vmess"
	"github.com/metacubex/mihomo/tunnel"
)

func checkTLSTrust(t *testing.T) {
	server := httptest.NewUnstartedServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.TLS == nil || r.Method != http.MethodConnect || r.Host != "192.0.2.1:443" {
			t.Error("unexpected request")
			w.WriteHeader(400)
			return
		}
		w.WriteHeader(http.StatusOK)
		w.(http.Flusher).Flush()
	}))
	server.Config.ErrorLog = log.New(io.Discard, "", 0)
	server.StartTLS()
	defer server.Close()
	cert := string(pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: server.Certificate().Raw}))
	port := server.Listener.Addr().(*net.TCPAddr).Port
	doc := func(trust bool, name string) string {
		text := fmt.Sprintf("proxies: [{type: http, name: endpoint, server: 127.0.0.1, port: %d, tls: true, sni: %s}]\n", port, name)
		if trust {
			text += fmt.Sprintf("tls: {custom-certifactes: [%q]}\n", cert)
		}
		return text
	}
	dial := func(proxy C.Proxy) bool {
		if proxy == nil {
			return false
		}
		ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
		defer cancel()
		conn, err := proxy.DialContext(ctx, &C.Metadata{NetWork: C.TCP, DstIP: netip.MustParseAddr("192.0.2.1"), DstPort: 443})
		if err != nil {
			return false
		}
		conn.Close()
		return true
	}
	probe := func(endpoint string) bool { return dial(tunnel.Proxies()[endpoint]) }
	offlineDir := t.TempDir()
	for i, tc := range []struct {
		trust bool
		name  string
		ok    bool
	}{
		{false, "example.com", false},
		{true, "example.com", true},
		{true, "wrong.invalid", false},
		{false, "example.com", false},
		{true, "example.com", true},
	} {
		input := doc(tc.trust, tc.name)
		input += fmt.Sprintf("proxy-providers: {source: {type: inline, payload: [{type: http, name: dynamic, server: 127.0.0.1, port: %d, tls: true, sni: %s}]}}\nproxy-groups: [{name: pick, type: select, use: [source]}]\n", port, tc.name)
		// Probe another profile while the previous one is still live.
		before := ca.GetCertPool()
		writeCandidateFixture(t, offlineDir, "1.yaml", input)
		path := filepath.Join(offlineDir, "1.yaml")
		single, err := getMediaCheckProxy(&MediaCheckParams{ProfilePath: path, ProxyName: "endpoint"})
		batch := mediaBatch{leaves: map[string]C.Proxy{}}
		if err != nil || single == nil || dial(single) != tc.ok || !batch.loadOffline(path) || batch.leaves["endpoint"] == nil || batch.leaves["dynamic"] == nil || dial(batch.leaves["endpoint"]) != tc.ok || dial(batch.leaves["dynamic"]) != tc.ok || ca.GetCertPool() != before {
			t.Fatalf("offline TLS step %d failed", i)
		}
		installFixture(t, input)
		if probe("pick") != tc.ok {
			t.Errorf("provider TLS step %d failed", i)
		}
		if actual := probe("endpoint"); actual != tc.ok {
			t.Errorf("TLS step %d: connected %t want %t", i, actual, tc.ok)
		}
	}
	active := ca.GetCertPool()
	// Delayed handshakes must not follow the published pool across generations.
	detached, err := ca.NewCertPool(nil)
	if err != nil {
		t.Fatal(err)
	}
	for _, roots := range []*x509.CertPool{detached, active} {
		cfg := vmess.TLSConfig{Host: "example.com", RootCAs: roots}
		rest, err := restls.NewRestlsConfigWithRoots("example.com", "test", "tls13", "", "", roots)
		if err != nil || rest.RootCAs != roots || rest.Clone().RootCAs != roots {
			t.Fatal("RESTLS lost trust snapshot", err)
		}
		std, err := cfg.ToStdConfig()
		if err != nil || std.RootCAs != roots || std.InsecureSkipVerify {
			t.Fatal("delayed TLS lost trust snapshot")
		}
	}

	if _, _, err := prepareDocument([]byte(doc(false, "example.com"))); err != nil || ca.GetCertPool() != active || !probe("endpoint") {
		t.Fatal("preview disturbed current TLS")
	}
	if _, _, err := prepareDocument([]byte("tls: {custom-certifactes: [PRIVATE_MALFORMED_CERT]}\n")); err == nil || strings.Contains(err.Error(), "PRIVATE") || ca.GetCertPool() != active {
		t.Fatal("invalid CA material accepted, leaked or published")
	}
	// The failed install temporarily removes custom trust. Recovery must
	// restore both the published roots and the previously submitted proxies.
	dnsConfig := fmt.Sprintf("dns: {enable: true, nameserver: [%q], use-system-hosts: false}\n", server.URL+"/dns-query")
	original := "profile: {store-selected: false}\n" + doc(true, "example.com") + dnsConfig
	installFixture(t, original)
	previousInit := isInit
	isInit = true
	defer func() { isInit = previousInit }()
	busy, occupied := loopbackSocket(t)
	defer busy.Close()
	const name = ".settings-0123456789abcdef0123456789abcdef.yaml"
	next := doc(false, "example.com") + fmt.Sprintf("external-controller: 127.0.0.1:%d\n", occupied)
	writeCandidateFixture(t, C.Path.HomeDir(), "config.yaml", original)
	writeCandidateFixture(t, C.Path.HomeDir(), name, next)
	result := applyCandidateLocked(candidateRequest{name, documentSHA([]byte(next)), "{}", ""})
	if result.Rollback != "restored" || resolver.CurrentDNS().DefaultService == nil || result.Stage != "listeners" || !probe("endpoint") || !ca.GetCertPool().Equal(active) {
		t.Fatal("failed to restore trust after listener failure", result.Stage, result.Rollback)
	}
	// No matching on-disk predecessor. Do not leave rejected trust active.
	writeCandidateFixture(t, C.Path.HomeDir(), "config.yaml", "{}")
	rejected := doc(true, "example.com") + dnsConfig + fmt.Sprintf("external-controller: 127.0.0.1:%d\n", occupied)
	writeCandidateFixture(t, C.Path.HomeDir(), name, rejected)
	result = applyCandidateLocked(candidateRequest{name, documentSHA([]byte(rejected)), "{}", ""})
	baseline, _ := ca.NewCertPool(nil)
	if result.Rollback != "failed" || result.Stage != "listeners" || !ca.GetCertPool().Equal(baseline) {
		t.Fatal("failed rollback left trust active", result.Stage, result.Rollback)
	}
	if state := resolver.CurrentDNS(); state.DefaultService != nil || state.DefaultResolver != nil || state.DirectHostResolver != nil || state.ProxyServerHostResolver != nil || state.DefaultHostMapper != nil {
		t.Error("failed rollback left rejected DNS published")
	}
	installFixture(t, "")
}
