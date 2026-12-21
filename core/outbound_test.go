package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"os/exec"
	"strings"
	"testing"
	"time"
)

// Use the real mixed listener and two isolated HTTP endpoints. A CONNECT
// proxy answers the inner GET locally and cannot forward it anywhere.
func TestOutboundLoopback(t *testing.T) {
	const child = "SLCLASH_OUTBOUND_PHASE"
	if os.Getenv(child) != "isolated" {
		exe, err := os.Executable()
		if err != nil {
			t.Fatal(err)
		}
		ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
		defer cancel()
		cmd := exec.CommandContext(ctx, exe, "-test.run=^"+t.Name()+"$", "-test.v")
		cmd.Dir = t.TempDir()
		cmd.Env = append(os.Environ(), child+"=isolated", "HOME="+cmd.Dir, "USERPROFILE="+cmd.Dir, "XDG_CONFIG_HOME="+cmd.Dir)
		output, err := cmd.CombinedOutput()
		if err != nil || !bytes.Contains(output, []byte("--- PASS: "+t.Name()+" (")) {
			t.Fatalf("%v\n%s", err, output)
		}
		return
	}
	home, err := os.Getwd()
	if err != nil {
		t.Fatal(err)
	}
	init, err := json.Marshal(InitParams{HomeDir: home})
	if err != nil {
		t.Fatal(err)
	}
	target := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		fmt.Fprint(w, "direct")
	}))
	defer target.Close()
	proxy := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != "CONNECT" || r.Host != target.Listener.Addr().String() {
			http.Error(w, "unexpected destination", 400)
			return
		}
		conn, buf, err := w.(http.Hijacker).Hijack()
		if err != nil {
			t.Error(err)
			return
		}
		defer conn.Close()
		conn.SetDeadline(time.Now().Add(3 * time.Second))
		fmt.Fprint(conn, "HTTP/1.1 200 OK\r\n\r\n")
		if _, err := http.ReadRequest(buf.Reader); err != nil {
			t.Error(err)
			return
		}
		fmt.Fprint(conn, "HTTP/1.1 200 OK\r\nContent-Length: 5\r\nConnection: close\r\n\r\nproxy")
	}))
	defer proxy.Close()
	listener, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	port := listener.Addr().(*net.TCPAddr).Port
	listener.Close()
	mixed, err := url.Parse(fmt.Sprintf("http://127.0.0.1:%d", port))
	if err != nil {
		t.Fatal(err)
	}
	client := &http.Client{Transport: &http.Transport{Proxy: http.ProxyURL(mixed), DisableKeepAlives: true}, Timeout: 5 * time.Second}
	leaf := fmt.Sprintf("{name: PRIVATE_node, type: http, server: 127.0.0.1, port: %d}", proxy.Listener.Addr().(*net.TCPAddr).Port)
	header := fmt.Sprintf("mode: rule\nallow-lan: false\nmixed-port: %d\n", port)
	minimal := header + "proxies: [" + leaf + "]\n"
	run := func(doc, setup, want string) []map[string]any {
		t.Helper()
		writeCandidateFixture(t, home, "config.yaml", doc)
		if msg := handleQuickSetup(string(init), setup); msg != "" {
			t.Fatal(msg)
		}
		if err := handleStartListener(); err != nil {
			t.Fatal(err)
		}
		defer handleStopListener()
		reading := effectiveRuntime(documentSHA([]byte(doc)))
		raw, err := json.Marshal(reading)
		if err != nil || strings.Contains(string(raw), "PRIVATE") {
			t.Fatal("unsafe readback")
		}
		if effectiveRuntime("old") != nil {
			t.Fatal("stale snapshot")
		}
		resp, err := client.Get(target.URL)
		if err != nil {
			t.Fatal(err)
		}
		defer resp.Body.Close()
		data, err := io.ReadAll(resp.Body)
		if err != nil || string(data) != want {
			t.Fatalf("route %s: %s, %v", want, data, err)
		}
		return reading["outboundGroups"].([]map[string]any)
	}
	run(minimal, "{}", "direct")
	run(minimal+"rules: ['MATCH,PRIVATE_node']\n", "{}", "proxy")
	run(minimal, "{}", "direct")
	full := minimal + `proxy-providers:
  PRIVATE_online:
    type: inline
    payload: [` + leaf + `]
proxy-groups:
  - {name: PRIVATE_outer, type: select, proxies: [DIRECT, PRIVATE_inner]}
  - {name: PRIVATE_inner, type: select, use: [PRIVATE_online]}
  - {name: PRIVATE_empty, type: select, include-all-proxies: true, filter: '^no$', empty-fallback: DIRECT}
  - {name: PRIVATE_static, type: select, proxies: [DIRECT], empty-fallback: DIRECT}
rules: ['MATCH,PRIVATE_outer']
`
	rows := run(full, `{"selected-map":{"PRIVATE_outer":"PRIVATE_inner"}}`, "proxy")
	if len(rows) != 5 || rows[0]["selected"] != 8 || rows[1]["dynamic"] != true ||
		rows[1]["selected"] != nil || rows[2]["fallbackOnly"] != true ||
		rows[3]["fallbackOnly"] != nil || rows[3]["selected"] != 0 {
		t.Fatalf("incorrect declaration order, fallback or dynamic member: %v", rows)
	}
	run(full, `{"selected-map":{"PRIVATE_outer":"DIRECT"}}`, "direct")
	if msg := handleQuickSetup(string(init), `{"selected-map":{"PRIVATE_outer":"lost"}}`); msg == "" ||
		effectiveRuntime(documentSHA([]byte(full))) != nil {
		t.Fatal("lost selection was treated as confirmed")
	}
}
