package main

import (
	"encoding/json"
	"os"
	"testing"

	"github.com/metacubex/mihomo/component/sniffer"
	"github.com/metacubex/mihomo/config"
)

// Contract for the Flutter defaults inspector and the public evidence table.
// Only empty, synthetic configs belong here. No active config or disk profile.
func TestRuntimeContract(t *testing.T) {
	cfg := &config.Config{
		General: &config.General{}, DNS: &config.DNS{}, Profile: &config.Profile{},
		NTP: &config.NTP{}, Controller: &config.Controller{}, Experimental: &config.Experimental{},
		IPTables: &config.IPTables{}, Sniffer: &sniffer.Config{},
	}
	snapshot := runtimeSnapshot("", cfg.General, cfg.DNS)
	addParsedEvidence(snapshot, cfg, cfg.General)
	raw, err := json.Marshal(config.DefaultRawConfig())
	if err != nil {
		t.Fatal(err)
	}
	var defaults map[string]any
	if err = json.Unmarshal(raw, &defaults); err != nil {
		t.Fatal(err)
	}
	defaults["rules"] = defaults["rule"]
	delete(defaults, "rule")
	data, err := json.MarshalIndent(map[string]any{"rawDefaults": defaults, "evidence": snapshot}, "", "  ")
	if err != nil {
		t.Fatal(err)
	}
	const path = "testdata/runtime_contract.json"
	if os.Getenv("SLCLASH_WRITE_RUNTIME_CONTRACT") == "1" {
		if err = os.MkdirAll("testdata", 0755); err != nil {
			t.Fatal(err)
		}
		if err = os.WriteFile(path, data, 0644); err != nil {
			t.Fatal(err)
		}
	}
	prior, err := os.ReadFile(path)
	if err != nil || string(prior) != string(data) {
		t.Fatal("core runtime contract changed, regenerate with SLCLASH_WRITE_RUNTIME_CONTRACT=1 and review defaults and evidence")
	}
}

// Record the real typed bridge for an inert synthetic source. No providers
// are loaded. The Dart contract test uses this exact output for the overlay.
func TestUnknownOptionBoundary(t *testing.T) {
	source, err := os.ReadFile("../test/fixtures/mihomo/synthetic_unknown_fields.yaml")
	if err != nil {
		t.Fatal(err)
	}
	raw, err := normalizeRawConfig(source)
	if err != nil {
		t.Fatal(err)
	}
	encoded, err := json.Marshal(raw)
	if err != nil {
		t.Fatal(err)
	}
	var fields map[string]any
	if err = json.Unmarshal(encoded, &fields); err != nil {
		t.Fatal(err)
	}
	fields["rules"] = fields["rule"]
	delete(fields, "rule")
	data, err := json.MarshalIndent(fields, "", "  ")
	if err != nil {
		t.Fatal(err)
	}
	const path = "testdata/runtime_unknown.json"
	if os.Getenv("SLCLASH_WRITE_RUNTIME_CONTRACT") == "1" {
		if err = os.WriteFile(path, data, 0644); err != nil {
			t.Fatal(err)
		}
	}
	expected, err := os.ReadFile(path)
	if err != nil || string(data) != string(expected) {
		t.Fatal("synthetic option bridge changed, review the raw and overlaid values before updating testdata/runtime_unknown.json")
	}
}
