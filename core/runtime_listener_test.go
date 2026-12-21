package main

import (
	"bufio"
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/metacubex/mihomo/constant"
)

func loopbackSocket(t *testing.T) (net.Listener, int) {
	t.Helper()
	l, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	return l, l.Addr().(*net.TCPAddr).Port
}

// The only HTTP origin is our own local server. A 204 confirms forwarding,
// not just a TCP handshake with a possibly unrelated port owner.
func checkInbound(t *testing.T) {
	isInit = true
	origin := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Proxy-Authorization") != "" {
			t.Error("proxy credentials leaked to origin")
		}
		w.WriteHeader(204)
	}))
	defer origin.Close()
	free, port := loopbackSocket(t)
	occupied, busy := loopbackSocket(t)
	defer occupied.Close()
	free.Close()
	body := fmt.Sprintf(`listeners:
  - name: private-fixture
    type: http
    listen: 127.0.0.1
    port: %d
    users: [{username: fixture, password: local}]
rules: ['MATCH,DIRECT']
`, port)
	fetch := func(auth bool) int {
		t.Helper()
		conn, err := net.DialTimeout("tcp", fmt.Sprintf("127.0.0.1:%d", port), time.Second)
		if err != nil {
			t.Fatal(err)
		}
		defer conn.Close()
		conn.SetDeadline(time.Now().Add(3 * time.Second))
		r, err := http.NewRequest("GET", origin.URL, nil)
		if err != nil {
			t.Fatal(err)
		}
		if auth {
			r.SetBasicAuth("fixture", "local")
			r.Header.Set("Proxy-Authorization", r.Header.Get("Authorization"))
			r.Header.Del("Authorization")
		}
		if err := r.WriteProxy(conn); err != nil {
			t.Fatal(err)
		}
		res, err := http.ReadResponse(bufio.NewReader(conn), r)
		if err != nil {
			t.Fatal(err)
		}
		res.Body.Close()
		return res.StatusCode
	}
	installFixture(t, body)
	installFixture(t, fmt.Sprintf("port: %d\n", port))
	if got := fetch(false); got != 204 {
		t.Fatalf("custom to standard port: %d", got)
	}
	snapshot := installFixture(t, body)
	verify := func(want bool) {
		t.Helper()
		raw, err := json.Marshal(effectiveRuntime(snapshot["digest"].(string)))
		if err != nil || strings.Contains(string(raw), "private-fixture") || !strings.Contains(string(raw), fmt.Sprintf(`"inboundStarted":[%t]`, want)) {
			t.Fatal("incorrect or sensitive listener receipt")
		}
	}
	verify(true)
	stopListenerLocked()
	verify(false)
	if err := startListenerLocked(); err != nil {
		t.Fatal(err)
	}
	verify(true)
	if got := fetch(false); got != 407 {
		t.Fatalf("missing auth got %d", got)
	}
	if got := fetch(true); got != 204 {
		t.Fatalf("valid auth got %d", got)
	}
	home := constant.Path.HomeDir()
	writeCandidateFixture(t, home, "config.yaml", "profile: {store-selected: false}\n"+body)
	const name = ".settings-1234567890abcdef1234567890abcdef.yaml"
	udp, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1), Port: port})
	if err != nil {
		t.Fatal(err)
	}
	defer udp.Close()
	for _, broken := range []string{
		strings.Replace(body, "type: http", "type: mixed", 1),
		fmt.Sprintf("port: %d\nlisteners: [{name: private-fixture, type: http, listen: 127.0.0.1, port: %d}]\n", port, busy),
		strings.Replace(body, fmt.Sprintf("port: %d", port), fmt.Sprintf("port: %d", busy), 1),
		fmt.Sprintf("port: %d\n", busy),
		strings.Replace(body, "    users:", "    certificate: invalid-fixture\n    private-key: invalid-fixture\n    users:", 1),
	} {
		writeCandidateFixture(t, home, name, broken)
		got := applyCandidateLocked(candidateRequest{StagedName: name, ExpectedSHA256: documentSHA([]byte(broken)), SetupData: "{}"})
		if got.Stage != "listeners" || got.Rollback != "restored" || strings.Contains(got.Message, "private-fixture") {
			t.Fatalf("failed listener accepted or not restored: %s / %s", got.Stage, got.Rollback)
		}
		verify(true)
		if status := fetch(true); status != 204 {
			t.Fatalf("rollback lost forwarding: %d", status)
		}
	}
	// Omitted users inherit global authentication. An explicit empty
	// array opts out, which should remain distinct during a profile change.
	inherited := "authentication: ['fixture:local']\n" + strings.Replace(body, "    users: [{username: fixture, password: local}]\n", "", 1)
	installFixture(t, inherited)
	if got := fetch(false); got != 407 {
		t.Fatalf("global authentication got %d", got)
	}
	installFixture(t, strings.Replace(inherited, "    type: http", "    type: http\n    users: []", 1))
	if got := fetch(false); got != 204 {
		t.Fatalf("empty users got %d", got)
	}
	installFixture(t, "")
	probe, err := net.Listen("tcp4", fmt.Sprintf("127.0.0.1:%d", port))
	if err != nil {
		t.Fatal("removed listener still owns socket")
	}
	probe.Close()
}

func checkListenerLifecycle(t *testing.T) {
	origin := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { w.WriteHeader(204) }))
	defer origin.Close()
	var sockets []net.Listener
	var ports []int
	for i := 0; i < 3; i++ {
		l, p := loopbackSocket(t)
		sockets = append(sockets, l)
		ports = append(ports, p)
	}
	for _, l := range sockets {
		l.Close()
	}
	stopListenerLocked()
	doc := fmt.Sprintf(`port: %d
listeners:
  - {NAME: edge, type: http, LISTEN: 127.0.0.1, port: %d}
tunnels:
  - network: [tcp]
    address: 127.0.0.1:%d
    target: %s
rules: ['MATCH,DIRECT']
`, ports[0], ports[1], ports[2], origin.Listener.Addr())
	installFixture(t, doc)
	for i := 0; i < 2; i++ {
		for _, p := range ports {
			l, err := net.Listen("tcp4", fmt.Sprintf("127.0.0.1:%d", p))
			if err != nil {
				t.Fatalf("unexpected listener during stop %d: %v", i, err)
			}
			l.Close()
		}
		if err := startListenerLocked(); err != nil {
			t.Fatal(err)
		}
		client := http.Client{Transport: &http.Transport{DisableKeepAlives: true}, Timeout: 3 * time.Second}
		res, err := client.Get(fmt.Sprintf("http://127.0.0.1:%d", ports[2]))
		if err != nil {
			t.Fatalf("tunnel on start %d: %v", i, err)
		}
		res.Body.Close()
		if res.StatusCode != 204 {
			t.Fatal("wrong tunnel target")
		}
		if i == 1 {
			installFixture(t, fmt.Sprintf("listeners: [{name: next, type: http, listen: 127.0.0.1, port: %d}]\n", ports[2]))
		}
		stopListenerLocked()
	}
}

func checkRangeRollback(t *testing.T) {
	isRunning = true
	first, a := loopbackSocket(t)
	second, b := loopbackSocket(t)
	if a > b {
		a, b = b, a
		first, second = second, first
	}
	first.Close()
	defer second.Close()
	// With KCP enabled Shadowsocks only requests UDP. The TCP listener
	// above must be able to coexist at the same number.
	installFixture(t, fmt.Sprintf(`listeners:
  - name: udp-only
    type: shadowsocks
    cipher: aes-128-gcm
    password: fixture
    listen: 127.0.0.1
    port: %d
    kcp-tun: {enable: true}
`, b))
	installFixture(t, "")
	for _, kind := range []string{"vless", "vmess"} {
		body := fmt.Sprintf(`listeners:
  - name: test
    type: %s
    listen: 127.0.0.1
    port: "%d/%d"
    users: [{uuid: 'd7dcb6ab-548a-4522-afc3-41f1c347fe23'}]
    allow-insecure: true
`, kind, a, b)
		next, groups, err := prepareDocument([]byte(body))
		if err != nil {
			t.Fatal(err)
		}
		if err = installDocumentLocked(next, groups, &SetupParams{}, "failed"); err == nil || activeConfigSHA != "" {
			t.Fatal("accepted partial range")
		}
		probe, err := net.Listen("tcp4", fmt.Sprintf("127.0.0.1:%d", a))
		if err != nil {
			t.Fatalf("%s left an active port", kind)
		}
		probe.Close()
	}
}

func TestInboundLogLine(t *testing.T) {
	for _, s := range []string{
		"Start Tuic server error: open /private-fixture/key",
		"Start Vmess server error: private-fixture",
		"Start ShadowSocks server error: private-fixture",
		"Tuic proxy listening at: private-fixture",
		"Vmess proxy listening at: private-fixture",
		"ShadowSocks proxy listening at: private-fixture",
		"Listener private-fixture listen err: invalid certificate",
		"HTTP[private-fixture] proxy listening at: 127.0.0.1",
		"Snell[private-fixture] inbound listening at: 127.0.0.1",
		"Tunnel[private-fixture](local)proxy listening at: 127.0.0.1",
		"Start tunnel private-fixture error: bind",
		"Tunnel(tcp/private-fixture) proxy local listening at: 127.0.0.1",
	} {
		if strings.Contains(inboundLogLine(s), "private-fixture") {
			t.Error("exposed listener metadata")
		}
	}
	const ordinary = "Start initial configuration"
	if inboundLogLine(ordinary) != ordinary {
		t.Error("unexpected log change")
	}
}
