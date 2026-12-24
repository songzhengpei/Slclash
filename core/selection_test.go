package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/metacubex/mihomo/adapter/outboundgroup"
	"github.com/metacubex/mihomo/component/profile/cachefile"
	C "github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/tunnel"
)

// The two children share only the YAML and confirmed setup parameters.
// Keep automatic checks on loopback even when Mihomo schedules them eagerly.
func TestSelectionRecovery(t *testing.T) {
	const key = "SLCLASH_SELECTION_PHASE"
	phase := os.Getenv(key)
	if phase == "" {
		home := t.TempDir()
		target := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			w.WriteHeader(http.StatusNoContent)
		}))
		defer target.Close()
		doc := fmt.Sprintf(`mode: rule
profile:
  store-selected: false
proxies:
  - {name: A, type: direct}
  - {name: B, type: direct}
  - {name: C, type: direct}
proxy-groups:
  - {name: route, type: select, proxies: [pool, C]}
  - {name: pool, type: select, proxies: [A, B, C]}
  - {name: follow, type: select, proxies: [A, B, C], default-selected: C}
  - {name: latency, type: url-test, proxies: [A, B], url: '%s'}
  - {name: backup, type: fallback, proxies: [A, B], url: '%s'}
rules:
  - MATCH,route
`, target.URL, target.URL)
		writeCandidateFixture(t, home, "config.yaml", doc)
		exe, err := os.Executable()
		if err != nil {
			t.Fatal(err)
		}
		for _, step := range []string{"choose", "restart"} {
			ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
			cmd := exec.CommandContext(ctx, exe, "-test.run=^"+t.Name()+"$", "-test.v")
			cmd.Dir = home
			cmd.Env = append(os.Environ(), key+"="+step, "HOME="+home, "USERPROFILE="+home, "XDG_CONFIG_HOME="+home)
			out, err := cmd.CombinedOutput()
			cancel()
			if err != nil || !bytes.Contains(out, []byte("--- PASS: "+t.Name()+" (")) {
				t.Fatalf("%s failed: %v\n%s", step, err, out)
			}
		}
		return
	}

	home, err := os.Getwd()
	if err != nil {
		t.Fatal(err)
	}
	read := func(name string) []byte {
		t.Helper()
		raw, err := os.ReadFile(filepath.Join(home, name))
		if err != nil {
			t.Fatal(err)
		}
		return raw
	}
	encode := func(value any) string {
		t.Helper()
		raw, err := json.Marshal(value)
		if err != nil {
			t.Fatal(err)
		}
		return string(raw)
	}
	digest := documentSHA(read("config.yaml"))
	setup := `{"selected-map":{"route":"pool","pool":"A"}}`
	if phase == "restart" {
		setup = string(read("setup.json"))
	}
	load := func() {
		t.Helper()
		if msg := handleQuickSetup(encode(InitParams{HomeDir: home}), setup); msg != "" {
			t.Fatal(msg)
		}
	}
	load()
	leaf := func(want string) {
		t.Helper()
		group := tunnel.Proxies()["route"]
		for _, name := range []string{"route", "pool"} {
			if group.Name() != name {
				t.Fatalf("want group %q, got %q", name, group.Name())
			}
			group = group.Adapter().(outboundgroup.ProxyGroup).Unwrap(&C.Metadata{NetWork: C.TCP}, false)
		}
		if group.Name() != want {
			t.Fatalf("leaf: got %q, want %q", group.Name(), want)
		}
	}
	var epoch, order uint64
	request := func(group, id, choice string, write bool) selectionRequest {
		order++
		return selectionRequest{Group: group, ID: id, Digest: digest, Choice: &choice, Epoch: epoch, Order: order, Write: write}
	}
	check := func(req selectionRequest, stage, choice, id string) selectionReply {
		t.Helper()
		var got selectionReply
		raw := handleSelection(encode(req))
		if err := json.Unmarshal([]byte(raw), &got); err != nil || got.Stage != stage || got.Selection != choice || got.OperationID != id {
			t.Fatalf("request %s expected %s/%s/%s, got %s (%v)", req.ID, stage, choice, id, raw, err)
		}
		return got
	}
	if phase == "restart" {
		if got := tunnel.Proxies()["follow"].Adapter().(*outboundgroup.Selector).Now(); got != "C" {
			t.Fatalf("restored selector pinned after restart: %s", got)
		}
		leaf("B")
		check(request("pool", "verify", "", false), "observed", "B", "")
		check(request("latency", "verify", "", false), "observed", "", "")
		check(request("backup", "verify", "", false), "observed", "B", "")
		init := encode(InitParams{HomeDir: home})
		optIn := `{"slclash-degraded-ticket":"one"}`
		if msg := handleQuickSetup(init, optIn); msg != "" {
			t.Fatalf("complete setup returned %q", msg)
		}
		doc := `mode: rule
profile:
  store-selected: true
proxy-groups:
  - {name: online, type: select, include-all-proxies: true, filter: '^nonexistent$', empty-fallback: DIRECT}
  - {name: manual, type: select, proxies: [DIRECT, REJECT]}
rules:
  - MATCH,online
`
		writeCandidateFixture(t, home, "config.yaml", doc)
		digest = documentSHA([]byte(doc))
		if msg := handleQuickSetup(init, "{}"); msg != "" {
			t.Fatalf("legacy quick setup returned %q", msg)
		}
		if msg := handleQuickSetup(init, optIn); msg != "slclash-degraded:one" {
			t.Fatalf("missing degraded ticket: %q", msg)
		}
		cachefile.Cache().SetSelected("manual", "DIRECT")
		check(request("manual", "lost-overlay", "", false), "unknown", "", "")
		readTemporary := request("manual", "read", "", false)
		readTemporary.Temporary = true
		epoch = check(readTemporary, "observed", "DIRECT", "").Epoch
		check(request("manual", "lost-overlay", "REJECT", true), "unknown", "", "")
		tap := request("manual", "temporary", "REJECT", true)
		tap.Temporary = true
		check(tap, "selected", "REJECT", "temporary")
		check(request("manual", "temporary", "REJECT", false), "unknown", "", "")
		if cached := cachefile.Cache().SelectedMap()["manual"]; cached != "DIRECT" {
			t.Fatalf("temporary choice leaked into store-selected: %q", cached)
		}
		if msg := handleQuickSetup(init, "{}"); msg != "" || liveChoices(currentConfig)["manual"] != "DIRECT" {
			t.Fatalf("temporary choice survived reactivation: %q", msg)
		}

		const name = ".settings-0123456789abcdef0123456789abcdef.yaml"
		apply := func(document, hot string, degraded bool) {
			t.Helper()
			writeCandidateFixture(t, home, name, document)
			digest = documentSHA([]byte(document))
			raw := handleApplyCandidate(encode(candidateRequest{
				StagedName: name, ExpectedSHA256: digest, SetupData: "{}", HotData: hot,
			}))
			var result candidateResult
			if json.Unmarshal([]byte(raw), &result) != nil || result.Stage != "applied" || result.Degraded != degraded {
				t.Fatalf("unexpected candidate result: %s", raw)
			}
			writeCandidateFixture(t, home, "config.yaml", document)
			epoch = 0
		}
		direct := strings.Replace(doc, "mode: rule", "mode: direct", 1)
		apply(direct, "", false)
		check(request("manual", "complete", "", false), "observed", "DIRECT", "")
		apply(doc, `{"mode":"rule"}`, true)
		check(request("manual", "hot-degraded", "", false), "unknown", "", "")
		apply(direct, `{"mode":"direct"}`, false)
		check(request("manual", "hot-complete", "", false), "observed", "DIRECT", "")
		apply(doc, "", true)
		check(request("manual", "degraded", "", false), "unknown", "", "")

		// Losing the provider between activation and rollback must not grant
		// full selection rights to a synthetic fallback with identical bytes.
		old := candidateSource + strings.Replace(candidateGroup, "use: [primary]", "use: [primary], empty-fallback: DIRECT", 1)
		writeCandidateFixture(t, home, "config.yaml", old)
		writeCandidateFixture(t, home, "primary.yaml", "proxies:\n  - {name: saved, type: socks5, server: 192.0.2.1, port: 1080}\n")
		if msg := handleQuickSetup(init, optIn); msg != "" || liveChoices(currentConfig)["online"] != "saved" {
			t.Fatalf("provider was not ready before rollback: %q", msg)
		}
		if err := os.Remove(filepath.Join(home, "primary.yaml")); err != nil {
			t.Fatal(err)
		}
		writeCandidateFixture(t, home, name, candidateBaseline)
		raw := handleApplyCandidate(encode(candidateRequest{
			StagedName: name, ExpectedSHA256: documentSHA([]byte(candidateBaseline)),
			SetupData: `{"selected-map":{"route":"missing"}}`,
		}))
		var result candidateResult
		if json.Unmarshal([]byte(raw), &result) != nil || result.Stage != "dependencies" ||
			result.Rollback != "failed" || activeConfigSHA != "" || string(read("config.yaml")) != old {
			t.Fatalf("degraded rollback claimed the old generation: %s", raw)
		}
		if msg := handleQuickSetup(init, optIn); msg != "slclash-degraded:one" {
			t.Fatalf("explicit recovery lost the fallback status: %q", msg)
		}
		return
	}

	leaf("A")
	check(request("pool", "no-epoch", "B", true), "unknown", "", "")
	epoch = check(request("pool", "baseline", "B", false), "observed", "A", "").Epoch
	if epoch == 0 {
		t.Fatal("no active generation")
	}
	invalid := request("pool", "wrong-document", "B", true)
	invalid.Digest = strings.Repeat("0", 64)
	check(invalid, "unknown", "", "")
	check(request("pool", "invalid-member", "missing", true), "rejected", "", "")
	check(request("pool", "invalid-clear", "", true), "rejected", "", "")
	check(request("missing", "unknown-group", "B", true), "rejected", "", "")
	late := request("pool", "late", "B", true)
	check(request("pool", "read-before-write", "B", false), "observed", "A", "")
	check(late, "unknown", "", "")
	leaf("A")

	// A read after a lost reply must identify the write that actually won.
	handleSelection(encode(request("pool", "choose-B", "B", true)))
	check(request("pool", "reconcile-B", "B", false), "observed", "B", "choose-B")
	leaf("B")
	check(request("pool", "choose-C", "C", true), "selected", "C", "choose-C")
	check(request("pool", "reconcile-B", "B", false), "observed", "C", "choose-C")
	leaf("C")

	stale := request("pool", "stale", "B", true)
	load()
	check(stale, "unknown", "", "")
	leaf("A")
	epoch = 0
	epoch = check(request("pool", "reloaded", "", false), "observed", "A", "").Epoch
	if epoch == stale.Epoch {
		t.Fatal("identical YAML reload reused the old generation")
	}
	check(request("follow", "initial", "", false), "observed", "C", "")
	check(request("follow", "manual", "B", true), "selected", "B", "manual")
	reset := request("follow", "reset", "", true)
	reset.RestoreDefault = true
	check(reset, "selected", "", "reset")
	check(request("follow", "verify-reset", "", false), "observed", "", "reset")
	if got := tunnel.Proxies()["follow"].Adapter().(*outboundgroup.Selector).Now(); got != "C" {
		t.Fatalf("default-selected lost: %s", got)
	}
	check(request("follow", "manual-again", "A", true), "selected", "A", "manual-again")
	reset = request("follow", "reset-again", "", true)
	reset.RestoreDefault = true
	check(reset, "selected", "", "reset-again")
	leaf("A")
	choices := map[string]string{"route": "pool", "follow": ""}
	choices["pool"] = check(request("pool", "final", "B", true), "selected", "B", "final").Selection
	leaf("B")
	for _, group := range []string{"latency", "backup"} {
		check(request(group, "pin", "B", true), "selected", "B", "pin")
		check(request(group, "confirm-pin", "", false), "observed", "B", "pin")
		clear := request(group, "unfix", "", true)
		handleSelection(encode(clear))
		choices[group] = check(request(group, "confirm-unfix", "", false), "observed", "", "unfix").Selection
		check(clear, "unknown", "", "")
	}
	choices["backup"] = check(request("backup", "repin", "B", true), "selected", "B", "repin").Selection
	writeCandidateFixture(t, home, "setup.json", encode(map[string]any{"selected-map": choices}))
}
