package main

import (
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"slices"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/metacubex/mihomo/tunnel"
)

// A CONNECT stand-in answers inside the tunnel. Never dial the requested
// address. A direct request and each replacement proxy have distinct replies.
func localHTTPProxy(t *testing.T, target string, status int) int {
	t.Helper()
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodConnect || r.Host != target {
			t.Errorf("unexpected CONNECT %s %s", r.Method, r.Host)
			w.WriteHeader(400)
			return
		}
		conn, rw, err := w.(http.Hijacker).Hijack()
		if err != nil {
			t.Error(err)
			return
		}
		defer conn.Close()
		conn.SetDeadline(time.Now().Add(3 * time.Second))
		if _, err = io.WriteString(conn, "HTTP/1.1 200 Connection established\r\n\r\n"); err != nil {
			t.Error(err)
			return
		}
		req, err := http.ReadRequest(rw.Reader)
		if err != nil {
			t.Error(err)
			return
		}
		defer req.Body.Close()
		if req.Method != "GET" || req.Host != target || req.URL.Path != "/route" {
			t.Error("wrong inner request")
			return
		}
		if _, err = fmt.Fprintf(conn, "HTTP/1.1 %d %s\r\nContent-Length: 0\r\nConnection: close\r\n\r\n", status, http.StatusText(status)); err != nil {
			t.Error(err)
		}
	}))
	t.Cleanup(server.Close)
	return server.Listener.Addr().(*net.TCPAddr).Port
}

func checkRoutes(t *testing.T) {
	origin := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/route" {
			t.Error("wrong direct request")
		}
		w.WriteHeader(204)
	}))
	defer origin.Close()
	target := origin.Listener.Addr().String()
	dst := origin.Listener.Addr().(*net.TCPAddr).Port
	a := localHTTPProxy(t, target, 202)
	b := localHTTPProxy(t, target, 203)
	socket, port := loopbackSocket(t)
	proxy := &url.URL{Scheme: "http", Host: socket.Addr().String()}
	socket.Close()
	client := &http.Client{Transport: &http.Transport{Proxy: http.ProxyURL(proxy), DisableKeepAlives: true}, Timeout: 4 * time.Second}
	expect := func(t *testing.T, want int) {
		t.Helper()
		response, err := client.Get(origin.URL + "/route")
		if err != nil {
			t.Fatal(err)
		}
		response.Body.Close()
		if response.StatusCode != want {
			t.Fatalf("route returned %d want %d", response.StatusCode, want)
		}
	}
	const base = "port: %d\nmode: rule\nfind-process-mode: off\n"
	const tree = base + `proxy-providers:
  source:
    type: inline
    payload: [{name: hop, type: http, server: 127.0.0.1, port: %d}]
proxy-groups: [{name: pick, type: select, use: [source]}]
rule-providers:
  ports:
    type: inline
    behavior: classical
    payload: ['DST-PORT,%d']
sub-rules:
  branch: ['RULE-SET,ports,pick']
rules: [%s]
`
	const branch = "'SUB-RULE,(AND,((NETWORK,TCP))),branch', 'MATCH,DIRECT'"
	for _, tc := range []struct {
		name, doc string
		want      int
	}{
		{"minimal", fmt.Sprintf(base, port), 204},
		{"matching-provider", fmt.Sprintf(tree, port, a, dst, branch), 202},
		{"reordered", fmt.Sprintf(tree, port, a, dst, "'MATCH,DIRECT', "+branch), 204},
		{"provider-refresh", fmt.Sprintf(tree, port, b, dst, branch), 203},
		{"rule-refresh", fmt.Sprintf(tree, port, b, a, branch), 204},
		{"restore", fmt.Sprintf(tree, port, a, dst, branch), 202},
		{"removed", fmt.Sprintf(base, port), 204},
	} {
		t.Run(tc.name, func(t *testing.T) {
			installFixture(t, tc.doc)
			expect(t, tc.want)
		})
	}
	// Keep the declaration, name and member count unchanged. Only the
	// provider publishes a different endpoint. Never reuse a client socket.
	for _, kind := range []string{"select", "url-test", "fallback", "load-balance"} {
		t.Run("group-refresh-"+kind, func(t *testing.T) {
			var node atomic.Int64
			node.Store(int64(a))
			feed := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				if n := node.Load(); n != 0 {
					fmt.Fprintf(w, "proxies: [{name: hop, type: http, server: 127.0.0.1, port: %d}]", n)
				} else {
					http.Error(w, "offline", 503)
				}
			}))
			defer feed.Close()
			const remote = base + `proxy-providers:
  source: {type: http, url: '%s/nodes', proxy: DIRECT}
proxy-groups: [{name: pick, type: %s, use: [source]}]
rules: ['MATCH,pick']
`
			first := installFixture(t, fmt.Sprintf(remote, port, feed.URL, kind))
			nodes := tunnel.Providers()["source"]
			if nodes == nil || nodes.Count() != 1 {
				t.Fatal("missing provider")
			}
			expect(t, 202)
			node.Store(int64(b))
			if err := nodes.Update(); err != nil {
				t.Fatal(err)
			}
			// Do not let a UI read or group listing refresh the route first.
			expect(t, 203)
			if nodes.Count() != 1 {
				t.Fatal("provider lost its member")
			}
			after := effectiveRuntime(first["digest"].(string))
			if counts, ok := after["proxyProviderSizes"].([]int); !ok || !slices.Equal(counts, []int{1}) {
				t.Fatal("missing provider observation")
			}
			node.Store(0)
			if err := nodes.Update(); err == nil {
				t.Fatal("offline update accepted")
			}
			expect(t, 203)
			node.Store(int64(a))
			if err := nodes.Update(); err != nil {
				t.Fatal(err)
			}
			expect(t, 202)
		})
	}
	t.Run("live-refresh", func(t *testing.T) {
		var node, match atomic.Int64
		node.Store(int64(a))
		match.Store(int64(dst))
		feed := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			switch r.URL.Path {
			case "/nodes":
				if n := node.Load(); n != 0 {
					fmt.Fprintf(w, "proxies: [{name: hop, type: http, server: 127.0.0.1, port: %d}]", n)
				} else {
					http.Error(w, "offline", 503)
				}
			case "/rules", "/cold":
				if match.Load() == -1 {
					fmt.Fprintf(w, "payload: ['DST-PORT,%d']\n", dst)
					return
				}
				if match.Load() == 0 {
					fmt.Fprintf(w, "payload: ['DST-PORT,%d']", dst)
					return
				}
				fmt.Fprintf(w, "payload:\n  - 'DST-PORT,%d'\n", match.Load())
			default:
				http.NotFound(w, r)
			}
		}))
		defer feed.Close()
		const remote = base + `proxy-providers:
  source: {type: http, url: '%s/nodes', proxy: DIRECT}
proxy-groups: [{name: pick, type: select, use: [source]}]
rule-providers:
  ports: {type: http, behavior: classical, url: '%s/%s', proxy: DIRECT}
rules: ['RULE-SET,ports,pick','MATCH,DIRECT']
`
		first := installFixture(t, fmt.Sprintf(remote, port, feed.URL, feed.URL, "rules"))
		digest := first["digest"].(string)
		verify := func(n int) {
			t.Helper()
			actual := effectiveRuntime(digest)
			if actual == nil {
				t.Fatal("missing observation")
			}
			proxy, _ := actual["proxyProviderSizes"].([]int)
			rule, _ := actual["ruleProviderSizes"].([]int)
			if !slices.Equal(proxy, []int{1}) || !slices.Equal(rule, []int{n}) {
				t.Fatalf("wrong sizes %v %v", proxy, rule)
			}
			raw, err := json.Marshal(actual)
			if err != nil || strings.Contains(string(raw), feed.URL) || strings.Contains(string(raw), `"source"`) || strings.Contains(string(raw), `"ports"`) {
				t.Fatal("provider details in observation")
			}
		}
		verify(1)
		expect(t, 202)
		nodes := tunnel.Providers()["source"]
		rules := tunnel.RuleProviders()["ports"]
		if nodes == nil || rules == nil {
			t.Fatal("missing provider")
		}
		node.Store(int64(b))
		if err := nodes.Update(); err != nil {
			t.Fatal(err)
		}
		expect(t, 203)
		node.Store(0)
		if err := nodes.Update(); err == nil {
			t.Fatal("503 reported as updated")
		}
		expect(t, 203)
		// A one-line YAML payload is valid YAML but the pinned streaming
		// provider requires block entries. A bad refresh keeps the old rules.
		match.Store(0)
		if err := rules.Update(); err == nil {
			t.Fatal("invalid rules reported as updated")
		}
		expect(t, 203)
		verify(1)
		// With a trailing newline the pinned parser accepts the same
		// bytes as an empty set. The following MATCH then determines routing.
		match.Store(-1)
		if err := rules.Update(); err != nil || rules.Count() != 0 {
			t.Fatalf("expected empty set: count %d, err %v", rules.Count(), err)
		}
		expect(t, 204)
		verify(0)
		match.Store(int64(a))
		if err := rules.Update(); err != nil {
			t.Fatal(err)
		}
		expect(t, 204)
		match.Store(int64(dst))
		if err := rules.Update(); err != nil {
			t.Fatal(err)
		}
		expect(t, 203)
		// Without a cache the same error leaves the rule set empty. Do
		// not treat successful installation as provider availability.
		node.Store(int64(b))
		match.Store(0)
		next := installFixture(t, fmt.Sprintf(remote, port, feed.URL, feed.URL, "cold"))
		if effectiveRuntime(digest) != nil {
			t.Fatal("stale observation after switch")
		}
		digest = next["digest"].(string)
		verify(0)
		expect(t, 204)
		match.Store(int64(dst))
		cold := tunnel.RuleProviders()["ports"]
		if cold == nil {
			t.Fatal("missing cold provider")
		}
		if err := cold.Update(); err != nil {
			t.Fatal(err)
		}
		expect(t, 203)
		verify(1)
		removed := installFixture(t, fmt.Sprintf(base, port))
		if removed["proxyProviderSizes"] != nil || removed["ruleProviderSizes"] != nil {
			t.Fatal("phantom provider")
		}
		expect(t, 204)
	})
}

func TestProviderObservationOrder(t *testing.T) {
	m := map[string]map[string]any{"\ue000": nil, "🪐": nil, "α": nil, "例": nil, "z": nil}
	if !slices.Equal(providerKeys(m), []string{"z", "α", "例", "\ue000", "🪐"}) {
		t.Fatal("provider order differs from Unicode code point order")
	}
	for i := 0; i < 513; i++ {
		m[fmt.Sprint(i)] = nil
	}
	if providerKeys(m) != nil {
		t.Fatal("unbounded provider reply")
	}
}
