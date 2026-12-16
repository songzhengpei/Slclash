package main

import (
	"bytes"
	"context"
	"core/providerbridge"
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"testing"
	"time"
)

func TestExternalProvidersFollowAppliedConfig(t *testing.T) {
	// Keep Mihomo's global configuration, cache and file watchers in a child.
	// Process exit releases their handles before the parent removes the home.
	base := os.Getenv("SLCLASH_PROVIDER_TEST_HOME")
	if base == "" {
		binary, err := os.Executable()
		if err != nil {
			t.Fatal(err)
		}
		ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
		defer cancel()
		cmd := exec.CommandContext(ctx, binary, "-test.run=^"+t.Name()+"$", "-test.v")
		cmd.Env = append(os.Environ(), "SLCLASH_PROVIDER_TEST_HOME="+t.TempDir())
		output, err := cmd.CombinedOutput()
		if err != nil || !bytes.Contains(output, []byte("--- PASS: "+t.Name()+" (")) {
			t.Fatalf("isolated fixture did not pass: %v\n%s", err, output)
		}
		return
	}
	home, err := os.MkdirTemp(base, "providers-")
	if err != nil {
		t.Fatal(err)
	}
	write := func(name, data string) {
		t.Helper()
		if err := os.WriteFile(filepath.Join(home, name), []byte(data), 0600); err != nil {
			t.Fatal(err)
		}
	}
	const proxy = "proxy-providers:\n  shared: {type: file, path: nodes.yaml}\n"
	const rule = "rule-providers:\n  shared: {type: file, path: rules.txt, behavior: domain, format: text}\n"
	write("nodes.yaml", "proxies:\n  - {name: local, type: direct}\n")
	write("rules.txt", "example.org\n")
	write("config.yaml", proxy)
	params, err := json.Marshal(InitParams{HomeDir: home})
	if err != nil {
		t.Fatal(err)
	}
	if msg := handleQuickSetup(string(params), "{}"); msg != "" {
		t.Fatal(msg)
	}
	check := func(kind, file string) {
		t.Helper()
		var p ExternalProvider
		if err := json.Unmarshal([]byte(handleGetExternalProvider("shared")), &p); err != nil {
			t.Fatal(err)
		}
		if p.Type != kind || p.Path != filepath.Join(home, file) || p.Count != 1 {
			t.Fatalf("unexpected current provider: %+v", p)
		}
		if p.Generation == "" {
			t.Fatal("missing generation")
		}
		if err := externalProviders.Update(providerbridge.Target{Name: p.Name, Type: p.Type, Generation: p.Generation}); err != nil {
			t.Fatal(err)
		}
	}
	apply := func(config string) {
		t.Helper()
		write("config.yaml", config)
		if msg := handleSetupConfig([]byte("{}")); msg != "" {
			t.Fatal(msg)
		}
	}
	check("Proxy", "nodes.yaml")
	apply(rule)
	check("Rule", "rules.txt")
	write("config.yaml", "rule-providers:\n  shared: {type: file, path: rules.txt, behavior: invalid}\n")
	if msg := handleSetupConfig([]byte("{}")); msg == "" {
		t.Fatal("invalid replacement unexpectedly succeeded")
	}
	check("Rule", "rules.txt")
	apply(proxy)
	check("Proxy", "nodes.yaml")
	apply(proxy + rule)
	if got := handleGetExternalProvider("shared"); got != "" {
		t.Fatalf("ambiguous single result: %s", got)
	}
	var providers []ExternalProvider
	if err := json.Unmarshal([]byte(handleGetExternalProviders()), &providers); err != nil {
		t.Fatal(err)
	}
	if len(providers) != 2 || providers[0].Type != "Proxy" || providers[1].Type != "Rule" ||
		providers[0].Generation == "" || providers[0].Generation != providers[1].Generation {
		t.Fatalf("unexpected provider list: %+v", providers)
	}
}
