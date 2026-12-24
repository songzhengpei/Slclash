package main

import (
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/metacubex/mihomo/adapter"
	"github.com/metacubex/mihomo/adapter/provider"
	"github.com/metacubex/mihomo/config"
	C "github.com/metacubex/mihomo/constant"
	P "github.com/metacubex/mihomo/constant/provider"
	"github.com/metacubex/mihomo/tunnel"
)

func mediaRequest(p MediaCheckParams) string {
	data, _ := json.Marshal(p)
	return handleMediaCheck(string(data))
}

func openMediaFixture(t *testing.T, digest, path string, want ...string) string {
	t.Helper()
	raw := mediaRequest(MediaCheckParams{BatchOp: "open", ProfilePath: path, Digest: digest})
	var reply struct {
		BatchID    string
		ProxyNames []string
	}
	if err := json.Unmarshal([]byte(raw), &reply); err != nil || reply.BatchID == "" {
		t.Fatalf("open rejected: %s (%v)", raw, err)
	}
	t.Cleanup(func() { releaseMediaBatch(reply.BatchID) })
	if !slices.Equal(reply.ProxyNames, want) {
		t.Fatalf("got %q, want %q", reply.ProxyNames, want)
	}
	return reply.BatchID
}

func installMediaFixture(t *testing.T, leaves map[string]C.Proxy, providers map[string]P.ProxyProvider) {
	t.Helper()
	runLock.Lock()
	defer runLock.Unlock()
	oldLeaves, oldProviders := tunnel.Proxies(), tunnel.Providers()
	oldCfg, oldDigest, oldEpoch, oldIDs := currentConfig, activeConfigSHA, selectionEpoch, selectionIDs
	currentConfig, activeConfigSHA = &config.Config{}, "A"
	advanceSelectionEpoch()
	tunnel.UpdateProxies(leaves, providers)
	t.Cleanup(func() {
		runLock.Lock()
		defer runLock.Unlock()
		tunnel.UpdateProxies(oldLeaves, oldProviders)
		currentConfig, activeConfigSHA, selectionEpoch, selectionIDs = oldCfg, oldDigest, oldEpoch, oldIDs
	})
}

func localMediaProvider(t *testing.T, port int) P.ProxyProvider {
	t.Helper()
	p, err := provider.ParseProxyProvider("live", map[string]any{"type": "inline", "payload": []map[string]any{
		{"name": "N", "type": "http", "server": "127.0.0.1", "port": port},
	}}, nil)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = p.(*provider.InlineProvider).Close() })
	return p
}

func writeMediaFile(t *testing.T, path, body string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(body), 0600); err != nil {
		t.Fatal(err)
	}
}

func mediaProbe(id, name string) string {
	return mediaRequest(MediaCheckParams{BatchOp: "check", BatchID: id, ProxyName: name, Mode: "health"})
}

// CONNECT is terminated at each local listener. No lookup or packet to the
// requested Internet endpoint can leave the test proxy.
func TestRematchIsNotAMediaExit(t *testing.T) {
	spec := map[string]any{"type": "rematch", "name": "again", "target-rematch-name": "nested"}
	proxy, err := adapter.ParseProxy(spec)
	if err != nil {
		t.Fatal(err)
	}
	defer proxy.Close()
	b := mediaBatch{leaves: make(map[string]C.Proxy)}
	b.add(proxy)
	if b.leaves["again"] != nil || isolatedMediaAdapter(spec) {
		t.Fatal("rematch may take part in rules but cannot act as a probe endpoint")
	}
}

func TestMediaBatchSameNameDifferentExit(t *testing.T) {
	var a, b atomic.Int32
	listener := func(counter *atomic.Int32, code int) int {
		s := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if r.Method != http.MethodConnect {
				t.Errorf("unexpected method: %v", r.Method)
			}
			counter.Add(1)
			w.WriteHeader(code)
		}))
		t.Cleanup(s.Close)
		return s.Listener.Addr().(*net.TCPAddr).Port
	}
	portA, portB := listener(&a, 502), listener(&b, 503)
	live := localMediaProvider(t, portA)
	top, err := adapter.ParseProxy(map[string]any{"type": "http", "name": "top", "server": "127.0.0.1", "port": portA})
	if err != nil {
		t.Fatal(err)
	}
	installMediaFixture(t, map[string]C.Proxy{"top": top}, map[string]P.ProxyProvider{"live": live})
	if raw := mediaRequest(MediaCheckParams{BatchOp: "open", Digest: "B"}); raw != mediaUnavailable {
		t.Fatal(raw)
	}
	home := t.TempDir()
	path := filepath.Join(home, "profiles", "2.yaml")
	writeMediaFile(t, path, `proxy-providers:
  offline:
    type: http
    url: https://example.invalid/B
    path: /retired/cache
  extra:
    type: inline
    override: {additional-prefix: "own-"}
    payload: [{type: direct, name: M}]
  absent:
    type: http
    url: https://example.invalid/missing
`)
	generation := strings.Repeat("a", 32)
	marker := filepath.Join(home, ".provider-generations", "2")
	writeMediaFile(t, marker, generation)
	cache := filepath.Join(home, "profiles", "providers", "2", generation, "proxies", "7af9603ecbc2b7b207b8df755425c890")
	writeMediaFile(t, cache, fmt.Sprintf("proxies: [{name: N, type: http, server: 127.0.0.1, port: %d}]", portB))
	active := openMediaFixture(t, "A", "", "N", "top")
	offline := openMediaFixture(t, "", path, "N", "own-M")
	for _, tc := range []struct {
		id, reason   string
		hitsA, hitsB int32
	}{
		{active, "502", 3, 0}, {offline, "503", 3, 3},
	} {
		var result MediaCheckResult
		raw := mediaProbe(tc.id, "N")
		if json.Unmarshal([]byte(raw), &result) != nil || result.BatchID != tc.id || result.Error != "" ||
			result.HTTPS.Success != 0 || result.HTTPS.Total != 3 || !strings.Contains(result.HTTPS.Error, tc.reason) ||
			a.Load() != tc.hitsA || b.Load() != tc.hitsB {
			t.Fatalf("wrong exit: A=%d B=%d %s", a.Load(), b.Load(), raw)
		}
		t.Logf("observed %s from loopback: A=%d B=%d", tc.reason, a.Load(), b.Load())
	}
	if len(live.Proxies()[0].DelayHistory()) != 0 || len(live.Proxies()[0].ExtraDelayHistories()) != 0 {
		t.Fatal("probe changed automatic routing history")
	}
	if raw := mediaProbe(offline, "top"); raw != mediaUnavailable {
		t.Fatal(raw)
	}
	if _, err := getMediaCheckProxy(&MediaCheckParams{ProfilePath: path, ProxyName: "N"}); err == nil {
		t.Fatal("legacy offline fallback borrowed live provider")
	}
	writeMediaFile(t, marker, strings.Repeat("b", 32))
	if raw := mediaRequest(MediaCheckParams{BatchOp: "verify", BatchID: offline}); raw != mediaUnavailable {
		t.Fatal(raw)
	}
	openMediaFixture(t, "", path, "own-M")
	writeMediaFile(t, filepath.Join(home, ".restore-pending"), "pending")
	if raw := mediaRequest(MediaCheckParams{BatchOp: "open", ProfilePath: path}); raw != mediaUnavailable {
		t.Fatal(raw)
	}
}

type changingMediaProvider struct {
	P.ProxyProvider
	version atomic.Uint32
}

func (p *changingMediaProvider) Version() uint32 { return p.version.Load() }

func TestMediaBatchFencesLateProbes(t *testing.T) {
	for _, change := range []string{"same-digest", "A-B-A", "provider-content", "provider-replaced", "closed"} {
		t.Run(change, func(t *testing.T) {
			entered, release := make(chan struct{}, 3), make(chan struct{})
			s := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				entered <- struct{}{}
				<-release
				w.WriteHeader(502)
			}))
			t.Cleanup(s.Close)
			port := s.Listener.Addr().(*net.TCPAddr).Port
			p := &changingMediaProvider{ProxyProvider: localMediaProvider(t, port)}
			replacement := localMediaProvider(t, port)
			installMediaFixture(t, nil, map[string]P.ProxyProvider{"live": p})
			id := openMediaFixture(t, "A", "", "N")
			response := make(chan string, 1)
			go func() { response <- mediaProbe(id, "N") }()
			select {
			case <-entered:
			case <-time.After(5 * time.Second):
				close(release)
				t.Fatal("local proxy never called")
			}
			runLock.Lock()
			switch change {
			case "same-digest":
				advanceSelectionEpoch()
			case "A-B-A":
				activeConfigSHA = "B"
				advanceSelectionEpoch()
				activeConfigSHA = "A"
				advanceSelectionEpoch()
			case "provider-content":
				p.version.Add(1)
			case "provider-replaced":
				tunnel.UpdateProxies(nil, map[string]P.ProxyProvider{"live": replacement})
			case "closed":
				releaseMediaBatch(id)
			}
			runLock.Unlock()
			close(release)
			if raw := <-response; raw != mediaUnavailable {
				t.Fatalf("accepted late result %s", raw)
			}
			if raw := mediaProbe(id, "N"); raw != mediaUnavailable {
				t.Fatalf("redispatched on stale token %s", raw)
			}
		})
	}
}

func TestMediaBatchAmbiguousAndOfflineReplacement(t *testing.T) {
	a, b := localMediaProvider(t, 1), localMediaProvider(t, 2)
	installMediaFixture(t, nil, map[string]P.ProxyProvider{"A": a, "B": b})
	id := openMediaFixture(t, "A", "")
	if got := mediaProbe(id, "N"); got != mediaUnavailable {
		t.Fatal(got)
	}
	path := filepath.Join(t.TempDir(), "profiles", "3.yaml")
	doc := "proxies: [{name: X, type: direct}, {name: Y, type: http, server: 127.0.0.1, port: 3, dialer-proxy: N}]"
	writeMediaFile(t, path, doc)
	id = openMediaFixture(t, "", path, "X")
	stat, err := os.Stat(path)
	if err != nil {
		t.Fatal(err)
	}
	writeMediaFile(t, path, strings.Replace(doc, "X", "Z", 1))
	if err := os.Chtimes(path, stat.ModTime(), stat.ModTime()); err != nil {
		t.Fatal(err)
	}
	if got := mediaRequest(MediaCheckParams{BatchOp: "verify", BatchID: id}); got != mediaUnavailable {
		t.Fatal(got)
	}
}
