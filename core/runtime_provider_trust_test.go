package main

import (
	"encoding/pem"
	"fmt"
	"io"
	"log"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"

	"github.com/metacubex/mihomo/adapter/provider"
	"github.com/metacubex/mihomo/component/profile/cachefile"
	"github.com/metacubex/mihomo/tunnel"
)

// A retained provider can begin a download after another document was
// installed. Neither its request headers nor its quota belong to that document.
func checkProviderIdentity(t *testing.T) {
	var reads atomic.Int32
	var wrongUA, broken atomic.Bool
	feed := httptest.NewUnstartedServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		reads.Add(1)
		if r.UserAgent() != "owner" {
			wrongUA.Store(true)
		}
		if broken.Load() {
			w.Header().Set("Subscription-Userinfo", "total=1")
			fmt.Fprint(w, "{")
			return
		}
		if r.Header.Get("X-Fixture") == "first" {
			w.Header().Set("Subscription-Userinfo", "upload=5; download=7; total=99")
		}
		if r.URL.Path == "/rules" {
			fmt.Fprint(w, "payload:\n  - 'DST-PORT,1234'\n")
			return
		}
		fmt.Fprint(w, "proxies: [{name: hop, type: http, server: 127.0.0.1, port: 1234}]\n")
	}))
	feed.Config.ErrorLog = log.New(io.Discard, "", 0)
	feed.StartTLS()
	defer feed.Close()
	defer installFixture(t, "")
	roots := fmt.Sprintf("tls: {custom-certifactes: [%q]}\n", string(pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: feed.Certificate().Raw})))
	doc := func(path, header string) string {
		return fmt.Sprintf(`global-ua: owner
proxy-providers:
  same: {type: http, url: "%s/nodes", path: "proxies/%s", header: {X-Fixture: [%s]}, proxy: DIRECT}
proxy-groups: [{name: pick, type: select, use: [same]}]
rule-providers:
  ports: {type: http, behavior: classical, url: "%s/rules", proxy: DIRECT}
rules: ['RULE-SET,ports,pick','MATCH,DIRECT']
`, feed.URL, path, header, feed.URL)
	}
	for _, trust := range []bool{false, true} {
		t.Run(fmt.Sprintf("retained-%t", trust), func(t *testing.T) {
			text, next := doc("delayed", "first"), ""
			if trust {
				text += roots
			} else {
				next = roots
			}
			// Parsing constructs the providers, without downloading a byte.
			before := reads.Load()
			cfg, _, err := prepareDocument([]byte(text))
			if err != nil {
				t.Fatal(err)
			}
			if reads.Load() != before {
				t.Fatal("provider downloaded during parse")
			}
			installFixture(t, next+"global-ua: other\n")
			for _, p := range []interface{ Update() error }{cfg.Providers["same"], cfg.RuleProviders["ports"]} {
				start := reads.Load()
				err := p.Update()
				if err != nil && strings.Contains(err.Error(), feed.URL) {
					t.Error("provider leaked download URL")
				}
				if (err == nil) != trust || (reads.Load() > start) != trust {
					t.Errorf("%T: wrong trust after profile change, trusted=%v requests=%d", p, trust, reads.Load()-start)
				}
			}
		})
	}
	t.Run("quota", func(t *testing.T) {
		cachefile.Cache().SetSubscriptionInfo("same", "total=88")
		for i, tc := range []struct {
			path, header string
			want         int64
		}{
			{"a", "first", 99}, {"b", "second", 0}, {"a", "first", 99}, {"a", "second", 0},
		} {
			installFixture(t, roots+doc(tc.path, tc.header))
			p, ok := tunnel.Providers()["same"].(*provider.ProxySetProvider)
			if !ok || p.Count() != 1 {
				t.Fatalf("step %d: provider not ready", i)
			}
			info := getProxySetSubscriptionInfo(p)
			if i == 0 {
				broken.Store(true)
				err := p.Update()
				broken.Store(false)
				after := getProxySetSubscriptionInfo(p)
				if err == nil || after == nil || after.Total != 99 {
					t.Error("invalid refresh overwrote accepted metadata")
				}
			}
			if tc.want == 0 && info != nil {
				t.Errorf("step %d: quota crossed provider identity", i)
			}
			if tc.want > 0 && (info == nil || info.Total != tc.want) {
				t.Errorf("step %d: owner lost its quota", i)
			}
		}
	})
	t.Run("retirement", func(t *testing.T) {
		installFixture(t, roots+doc("retire", "first"))
		old := []interface{ Update() error }{tunnel.Providers()["same"], tunnel.RuleProviders()["ports"]}
		stopListenerLocked()
		if err := old[0].Update(); err != nil {
			t.Fatal("pause retired an accepted provider", err)
		}
		if err := startListenerLocked(); err != nil {
			t.Fatal(err)
		}
		installFixture(t, "")
		for _, p := range old {
			start := reads.Load()
			if err := p.Update(); err == nil || reads.Load() != start {
				t.Errorf("retired %T downloaded after replacement", p)
			}
		}
	})
	if wrongUA.Load() {
		t.Fatal("provider used another profile user agent")
	}
}
