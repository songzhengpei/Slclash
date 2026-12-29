package main

import (
	"encoding/base64"
	"encoding/json"
	"reflect"
	"testing"

	"github.com/metacubex/mihomo/config"
	C "github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/tunnel/statistic"
)

type insightTracker struct {
	dashboardTracker
	info *statistic.TrackerInfo
}

func (tr insightTracker) Info() *statistic.TrackerInfo { return tr.info }

type declaredRule struct {
	insightRule
	name string
}

func (r declaredRule) Adapter() string { return r.name }

type declaredTarget struct {
	C.Proxy
	kind C.AdapterType
}

func (p declaredTarget) Type() C.AdapterType { return p.kind }

func TestDashboardDeclaredTargets(t *testing.T) {
	proxies := map[string]C.Proxy{}
	var rules []C.Rule
	for name, kind := range map[string]C.AdapterType{
		"group": C.Selector, "node": C.Vmess, "local": C.Direct,
		"deny": C.Reject, "drop": C.RejectDrop, "pass": C.Pass,
		"rematch": C.Rematch, "other": C.Compatible, "unknown": C.AdapterType(999),
	} {
		proxies[name] = declaredTarget{kind: kind}
		rules = append(rules, declaredRule{insightRule{kind: C.RuleSet, hits: 2}, name})
	}
	rules = append(rules, declaredRule{insightRule{kind: C.SubRules, hits: 3}, "group"},
		declaredRule{insightRule{kind: C.Domain, hits: 7}, "missing"})
	want := map[string]uint64{"policy": 4, "direct": 2, "reject": 4, "other": 18}
	if got := dashboardTargets(rules, proxies); !reflect.DeepEqual(got, want) {
		t.Fatalf("declared hits %v, expected %v", got, want)
	}
	if dashboardTargets(append(rules, nil), proxies) != nil {
		t.Fatal("partial counters")
	}
	if len(dashboardTargets(nil, nil)) != 4 {
		t.Fatal("empty rules are a valid zero sample")
	}
	for _, query := range []string{"ruleHits composition", "ruleHits composition sha256=stale"} {
		if len(handleDashboardInsights(query)) != 0 {
			t.Fatal("unconfirmed generation")
		}
	}
}

func TestDashboardConnectionGrouping(t *testing.T) {
	manager := new(statistic.Manager)
	for i, name := range []string{"a", "b", "b", "c", "d"} {
		info := &statistic.TrackerInfo{Chain: C.Chain{name, "group"}, Metadata: &C.Metadata{NetWork: C.NetWork(i % 3), Host: "private.local"}}
		info.UploadTotal.Store(int64(i + 1))
		info.DownloadTotal.Store(10)
		manager.Join(insightTracker{dashboardTracker{id: string(rune('a' + i))}, info})
	}
	out := map[string]any{}
	dashboardConnections(out, manager, true, true)
	if !reflect.DeepEqual(out, map[string]any{"connections": 5, "tcp": 2, "udp": 2, "ranking": []dashboardRank{{"b", 25}, {"d", 15}, {"c", 14}}}) {
		t.Fatalf("bad aggregate %#v", out)
	}
	out = map[string]any{}
	dashboardConnections(out, manager, true, false)
	if _, ok := out["ranking"]; ok {
		t.Fatal("unexpected sensitive field")
	}
}

type insightRule struct {
	C.RuleWrapper
	kind C.RuleType
	hits uint64
}

func (r insightRule) RuleType() C.RuleType { return r.kind }
func (r insightRule) HitCount() uint64     { return r.hits }
func TestDashboardRuleGroups(t *testing.T) {
	rules := []C.Rule{insightRule{kind: C.Domain, hits: 3}, insightRule{kind: C.GEOSITE, hits: 1}, insightRule{kind: C.IPCIDR, hits: 5}, insightRule{kind: C.RuleSet, hits: 9}}
	if !reflect.DeepEqual(dashboardRules(rules), map[string]uint64{"domain": 4, "ip": 5, "other": 9}) {
		t.Fatal("wrong grouping")
	}
	if dashboardRules(append(rules, nil)) != nil {
		t.Fatal("incomplete rules must not report fake totals")
	}
}

func TestDashboardInsightsWithPreparedHomeRules(t *testing.T) {
	binding := homeBinding{
		Revision: "0123456789abcdef0123456789abcdef",
		Scope:    "1:scope",
		Targets:  []string{"100.64.0.0/10", "192.168.10.0/24", "router.tailnet.ts.net"},
	}
	rawBinding, err := json.Marshal(binding)
	if err != nil {
		t.Fatalf("marshal binding: %v", err)
	}
	doc := []byte(homeHeader + base64.URLEncoding.EncodeToString(rawBinding) + "\nmode: rule\n")
	cfg := &config.Config{
		DNS: &config.DNS{},
		Proxies: map[string]C.Proxy{
			"DIRECT": declaredTarget{kind: C.Direct},
		},
		Rules: []C.Rule{
			declaredRule{insightRule{kind: C.Domain, hits: 3}, "DIRECT"},
		},
	}
	home, err := prepareHome(doc, cfg)
	if err != nil || home == nil {
		t.Fatalf("prepareHome failed: home=%v err=%v", home, err)
	}
	if len(cfg.Rules) != 4 {
		t.Fatalf("expected 4 rules after prepareHome, got %d", len(cfg.Rules))
	}
	targets := dashboardTargets(cfg.Rules, cfg.Proxies)
	if targets == nil {
		t.Fatal("dashboardTargets returned nil with Tailscale home rules")
	}
	if targets["direct"] != 3 {
		t.Fatalf("unexpected direct hits: %v", targets)
	}
	groups := dashboardRules(cfg.Rules)
	if groups == nil {
		t.Fatal("dashboardRules returned nil with Tailscale home rules")
	}
	if groups["domain"] != 3 {
		t.Fatalf("unexpected domain hits: %v", groups)
	}
}
