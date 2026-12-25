package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/metacubex/mihomo/listener"
	"github.com/metacubex/mihomo/tunnel"
)

const candidateBaseline = "mode: rule\nmixed-port: 0\nproxy-groups:\n  - {name: route, type: select, proxies: [DIRECT, REJECT]}\nrules:\n  - MATCH,route\n"
const candidateSetup = `{"selected-map":{"route":"REJECT"},"test-url":"https://test.invalid/"}`
const candidateSource = "proxy-providers:\n  primary: {type: http, path: primary.yaml, url: 'http://%zz/primary'}\n"
const candidateGroup = "proxy-groups:\n  - {name: online, type: select, use: [primary]}\nrules:\n  - MATCH,online\n"
const candidateRules = "rule-providers:\n  domains: {type: http, path: domains.yaml, behavior: domain, url: 'http://%zz/domains'}\nrules:\n  - RULE-SET,domains,DIRECT\n  - MATCH,REJECT\n"

func writeCandidateFixture(t *testing.T, home, name, data string) {
	t.Helper()
	if err := os.WriteFile(filepath.Join(home, name), []byte(data), 0600); err != nil {
		t.Fatal(err)
	}
}

// Run the Go entry points with the real hub and a private cache. Reuse only
// the confirmed files across processes, never Mihomo singletons or watchers.
// Malformed HTTP escapes fail before DNS; no node health checks are enabled.
func TestCandidateRecovery(t *testing.T) {
	const child = "SLCLASH_CANDIDATE_SCENARIO"
	if os.Getenv(child) == "" {
		exe, err := os.Executable()
		if err != nil {
			t.Fatal(err)
		}
		home := t.TempDir()
		run := func(scenario string) {
			t.Helper()
			ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
			defer cancel()
			cmd := exec.CommandContext(ctx, exe, "-test.run=^"+t.Name()+"$", "-test.v")
			cmd.Dir = home
			cmd.Env = append(os.Environ(), child+"="+scenario, "HOME="+home, "USERPROFILE="+home, "XDG_CONFIG_HOME="+home)
			out, err := cmd.CombinedOutput()
			if err != nil || !bytes.Contains(out, []byte("--- PASS: "+t.Name()+" (")) {
				t.Fatalf("%s failed: %v\n%s", scenario, err, out)
			}
		}
		writeCandidateFixture(t, home, "config.yaml", candidateBaseline)
		run("stopped")
		run("reject")
		run("restart")
		writeCandidateFixture(t, home, "config.yaml", candidateSource+candidateGroup)
		writeCandidateFixture(t, home, "primary.yaml", "proxies:\n  - {name: saved, type: socks5, server: 192.0.2.1, port: 1080}\n")
		run("warm")
		if err := os.Remove(filepath.Join(home, "primary.yaml")); err != nil {
			t.Fatal(err)
		}
		run("cold")
		writeCandidateFixture(t, home, "config.yaml",
			"mode: rule\nmixed-port: 0\n"+
				"proxy-providers:\n"+
				"  flower:\n"+
				"    type: inline\n"+
				"    payload:\n"+
				"      - {name: hk-1, type: socks5, server: 192.0.2.4, port: 1080}\n"+
				"proxy-groups:\n"+
				"  - {name: route, type: select, default-selected: REJECT, proxies: [DIRECT, REJECT]}\n"+
				"  - {name: keep, type: select, proxies: [DIRECT, REJECT]}\n"+
				"  - {name: 'Edge 01', type: select, proxies: ['⚡ E01 · 自动主力', DIRECT]}\n"+
				"  - {name: '⚡ E01 · 自动主力', type: fallback, hidden: true, proxies: ['leaf-hk']}\n"+
				"  - {name: 'leaf-hk', type: url-test, hidden: true, use: [flower], filter: '^hk-'}\n"+
				"rules:\n"+
				"  - DOMAIN,keep.test,keep\n"+
				"  - DOMAIN,edge.test,Edge 01\n"+
				"  - MATCH,route\n")
		run("stale-cold")
		return
	}
	home, err := os.Getwd()
	if err != nil {
		t.Fatal(err)
	}
	initData, err := json.Marshal(InitParams{HomeDir: home})
	if err != nil {
		t.Fatal(err)
	}
	scenario := os.Getenv(child)
	const name = ".settings-0123456789abcdef0123456789abcdef.yaml"
	request := func(doc, hot string) candidateRequest {
		t.Helper()
		writeCandidateFixture(t, home, name, doc)
		return candidateRequest{name, documentSHA([]byte(doc)), "{}", hot}
	}
	apply := func(req candidateRequest, stage, rollback string) candidateResult {
		t.Helper()
		wire, err := json.Marshal(req)
		if err != nil {
			t.Fatal(err)
		}
		var got candidateResult
		reply := handleApplyCandidate(string(wire))
		if err := json.Unmarshal([]byte(reply), &got); err != nil || got.Stage != stage || got.Rollback != rollback || (got.Message == "") != (stage == "applied") {
			t.Fatalf("expected %s/%s: %s, %v", stage, rollback, reply, err)
		}
		return got
	}
	if scenario == "stopped" {
		// Flutter can initialize the kernel without applying a document. The
		// file alone is no proof that A was ever live in this new process.
		if !handleInitClash(string(initData)) || currentConfig != nil || isRunning {
			t.Fatal("expected an initialized but stopped kernel")
		}
		apply(request(candidateSource+candidateGroup, ""), "dependencies", "failed")
		if isRunning || activeConfigSHA != "" {
			t.Fatal("claimed a restored generation before native recovery")
		}
		// Android may explicitly authorize a reinstall from its confirmed slot.
		reinstall := request(candidateBaseline, "")
		reinstall.SetupData = candidateSetup
		apply(reinstall, "applied", "none")
		if isRunning || activeConfigSHA != documentSHA([]byte(candidateBaseline)) ||
			liveChoices(currentConfig)["route"] != "REJECT" || defaultTestURL != "https://test.invalid/" {
			t.Fatal("did not reinstall the confirmed generation while stopped")
		}
		if raw, err := os.ReadFile(filepath.Join(home, "config.yaml")); err != nil || string(raw) != candidateBaseline {
			t.Fatalf("stopped apply changed the confirmed document: %v", err)
		}
		return
	}
	setup := candidateSetup
	if scenario == "warm" || scenario == "cold" {
		setup = `{"selected-map":{"online":"saved"}}`
	} else if scenario == "stale-cold" {
		setup = `{"selected-map":{"route":"missing","keep":"REJECT","Edge 01":"低倍率"}}`
	}
	msg := handleQuickSetup(string(initData), setup)
	if scenario == "cold" {
		if !strings.Contains(msg, "online") || activeConfigSHA != "" || isRunning {
			t.Fatalf("lost provider on restart: message=%q digest=%q running=%t", msg, activeConfigSHA, isRunning)
		}
		return
	}
	if msg != "" {
		t.Fatal(msg)
	}
	if scenario == "stale-cold" {
		choices := liveChoices(currentConfig)
		if choices["route"] != "REJECT" || choices["keep"] != "REJECT" || choices["Edge 01"] != "⚡ E01 · 自动主力" {
			t.Fatalf("cold stale selection fallback mismatch: %v", choices)
		}
		return
	}
	if scenario == "warm" {
		if liveChoices(currentConfig)["online"] != "saved" {
			t.Fatal("cached provider member was not restored")
		}
		return
	}
	if err := handleStartListener(); err != nil {
		t.Fatal(err)
	}
	defer handleStopListener()

	assertBaseline := func() {
		t.Helper()
		raw, err := os.ReadFile(filepath.Join(home, "config.yaml"))
		if err != nil || string(raw) != candidateBaseline || activeConfigSHA != documentSHA(raw) {
			t.Fatalf("lost confirmed generation: %v, active %q", err, activeConfigSHA)
		}
		if !isRunning || currentConfig.General.Mode != tunnel.Rule || currentConfig.General.MixedPort != 0 || listener.GetPorts().MixedPort != 0 ||
			defaultTestURL != "https://test.invalid/" || liveChoices(currentConfig)["route"] != "REJECT" {
			t.Fatalf("lost live settings: %+v, choices=%v, URL=%q", currentConfig.General, liveChoices(currentConfig), defaultTestURL)
		}
	}
	assertBaseline()
	hot := strings.Replace(candidateBaseline, "mode: rule", "mode: direct", 1)
	if scenario == "restart" {
		old := currentConfig
		apply(request(hot, `{"mode":"direct"}`), "applied", "none")
		if currentConfig != old || currentConfig.General.Mode != tunnel.Direct || activeConfigSHA != documentSHA([]byte(hot)) {
			t.Fatal("hot mode update did not retain the live configuration")
		}
		apply(request(candidateBaseline, `{"mode":"rule"}`), "input", "none") // no native promotion yet
		for _, doc := range []string{
			candidateSource + candidateBaseline,
			candidateSource + strings.Replace(candidateGroup, "use: [primary]", "use: [primary], proxies: [DIRECT, REJECT]", 1),
			"mode: direct\n" + candidateSource + candidateGroup,
		} {
			if apply(request(doc, ""), "applied", "none").Degraded {
				t.Fatal("marked a usable route as an empty fallback")
			}
			if activeConfigSHA != documentSHA([]byte(doc)) {
				t.Fatal("wrong applied digest")
			}
		}
		for _, target := range []string{"DIRECT", "REJECT"} {
			filtered := strings.Replace(candidateGroup, "use: [primary]", "include-all-proxies: true, filter: '^nonexistent$', empty-fallback: "+target, 1)
			if !apply(request(filtered, ""), "applied", "none").Degraded {
				t.Fatalf("promoted a synthetic include-all fallback %s", target)
			}
			doc := candidateSource + strings.Replace(candidateGroup, "use: [primary]", "use: [primary], empty-fallback: "+target, 1)
			real := request(strings.Replace(doc, "use: [primary]", "use: [primary], proxies: ["+target+"]", 1), "")
			real.SetupData = fmt.Sprintf(`{"selected-map":{"online":"%s"}}`, target)
			if apply(real, "applied", "none").Degraded {
				t.Fatalf("real selection %s incorrectly marked degraded", target)
			}
			for _, selected := range []string{"{}", `{"selected-map":{"online":"lost"}}`} {
				fallback := request(doc, "")
				fallback.SetupData = selected
				if !apply(fallback, "applied", "none").Degraded || liveChoices(currentConfig)["online"] != target {
					t.Fatalf("expected explicit fallback %s to run without promotion", target)
				}
			}
		}
		// The running fallback B was deliberately not published. A on disk
		// cannot prove B was restored when a subsequent candidate fails.
		apply(request(candidateSource+candidateGroup, ""), "dependencies", "failed")
		if activeConfigSHA != "" {
			t.Fatal("claimed an unverified generation after failed recovery")
		}
		if raw, err := os.ReadFile(filepath.Join(home, "config.yaml")); err != nil || string(raw) != candidateBaseline {
			t.Fatalf("core overwrote compatibility file: %v", err)
		}
		return
	}
	old := currentConfig
	req := request(candidateBaseline, "")
	req.StagedName = "../" + name
	apply(req, "input", "none")
	req.StagedName = name
	req.ExpectedSHA256 = strings.Repeat("0", 64)
	apply(req, "input", "none")
	req = request(candidateBaseline, "")
	req.SetupData = "{"
	apply(req, "input", "none")
	req.SetupData = " null "
	apply(req, "input", "none")
	apply(request(strings.Replace(hot, "MATCH,route", "MATCH,DIRECT", 1), `{"mode":"direct"}`), "input", "none")
	for _, doc := range []string{
		"proxies:\n  - {name: bad, type: not-a-protocol, server: 192.0.2.1, port: 443}\n",
		"rules:\n  - MATCH,missing\n",
	} {
		apply(request(doc, ""), "parse", "none")
	}
	if old != currentConfig {
		t.Fatal("replaced runtime before parse succeeded")
	}
	assertBaseline()
	// Top-level dialer references are checked at parse time. Provider members
	// are materialized separately and need validation on the selected route.
	const missingHop = "proxy-providers:\n  primary:\n    type: inline\n    payload:\n      - {name: hop, type: socks5, server: 192.0.2.3, port: 1080, dialer-proxy: unknown}\n" + candidateGroup
	for _, doc := range []string{candidateSource + candidateGroup, candidateRules, missingHop} {
		apply(request(doc, ""), "dependencies", "restored")
		assertBaseline()
	}
	occupied, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer occupied.Close()
	port := occupied.Addr().(*net.TCPAddr).Port
	conflict := strings.Replace(candidateBaseline, "mixed-port: 0", fmt.Sprintf("mixed-port: %d", port), 1)
	for _, delta := range []string{"", fmt.Sprintf(`{"mixed-port":%d}`, port)} {
		apply(request(conflict, delta), "listeners", "restored")
		assertBaseline()
	}

	// Fallback after stale selection still validates downstream dependencies:
	// if the fallback target resolves only to COMPATIBLE, reject and restore.
	const brokenFallbackTarget = "mode: rule\nmixed-port: 0\n" +
		candidateSource +
		"proxy-groups:\n" +
		"  - {name: route, type: select, proxies: [broken-auto, DIRECT]}\n" +
		"  - {name: broken-auto, type: fallback, hidden: true, use: [primary]}\n" +
		"rules:\n" +
		"  - MATCH,route\n"
	req = request(brokenFallbackTarget, "")
	req.SetupData = `{"selected-map":{"route":"missing"}}`
	apply(req, "dependencies", "restored")
	assertBaseline()

	// Stale selection on an existing group falls back smoothly to the first
	// member without aborting activation.
	req = request(candidateBaseline, "")
	req.SetupData = `{"selected-map":{"route":"missing"}}`
	apply(req, "applied", "none")
	if got := liveChoices(currentConfig)["route"]; got != "DIRECT" {
		t.Fatalf("stale selection did not fall back to first member: got %q", got)
	}

	// Stale selection with default-selected falls back to default-selected
	// while valid selections on other groups remain untouched.
	const defaultAndKeep = "mode: rule\nmixed-port: 0\n" +
		"proxy-groups:\n" +
		"  - {name: route, type: select, default-selected: REJECT, proxies: [DIRECT, REJECT]}\n" +
		"  - {name: keep, type: select, proxies: [DIRECT, REJECT]}\n" +
		"rules:\n" +
		"  - DOMAIN,keep.test,keep\n" +
		"  - MATCH,route\n"
	req = request(defaultAndKeep, "")
	req.SetupData = `{"selected-map":{"route":"missing","keep":"REJECT"}}`
	apply(req, "applied", "none")
	if choices := liveChoices(currentConfig); choices["route"] != "REJECT" || choices["keep"] != "REJECT" {
		t.Fatalf("default-selected fallback or sibling preservation failed: %v", choices)
	}

	// Hidden fallback/url-test subgroups remain valid selectable members of a
	// parent select group both on fallback and when explicitly selected.
	const hiddenHierarchy = "mode: rule\nmixed-port: 0\n" +
		"proxy-providers:\n" +
		"  flower:\n" +
		"    type: inline\n" +
		"    payload:\n" +
		"      - {name: hk-1, type: socks5, server: 192.0.2.4, port: 1080}\n" +
		"proxy-groups:\n" +
		"  - {name: 'Edge 01', type: select, proxies: ['⚡ E01 · 自动主力', DIRECT]}\n" +
		"  - {name: 'Edge 03', type: select, proxies: [DIRECT, REJECT]}\n" +
		"  - {name: '⚡ E01 · 自动主力', type: fallback, hidden: true, proxies: ['leaf-hk']}\n" +
		"  - {name: 'leaf-hk', type: url-test, hidden: true, use: [flower], filter: '^hk-'}\n" +
		"rules:\n" +
		"  - DOMAIN,e03.test,Edge 03\n" +
		"  - MATCH,Edge 01\n"
	for _, setupData := range []string{
		`{"selected-map":{"Edge 01":"低倍率","Edge 03":"REJECT"}}`,
		`{"selected-map":{"Edge 01":"⚡ E01 · 自动主力","Edge 03":"REJECT"}}`,
	} {
		req = request(hiddenHierarchy, "")
		req.SetupData = setupData
		apply(req, "applied", "none")
		if choices := liveChoices(currentConfig); choices["Edge 01"] != "⚡ E01 · 自动主力" || choices["Edge 03"] != "REJECT" {
			t.Fatalf("hidden subgroup activation failed for %s: %v", setupData, choices)
		}
		if data := handleGetProxies(); data.Proxies["Edge 01"] == nil || data.Proxies["⚡ E01 · 自动主力"] == nil {
			t.Fatalf("hidden subgroup missing from runtime proxies map")
		}
	}
}
