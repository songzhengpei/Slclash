package main

import (
	"encoding/json"
	"github.com/metacubex/mihomo/config"
	"strings"
	"testing"
)

func TestBoundedReadback(t *testing.T) {
	old, digest := currentConfig, activeConfigSHA
	defer func() { currentConfig, activeConfigSHA = old, digest }()
	currentConfig = &config.Config{DNS: &config.DNS{Enable: true}}
	activeConfigSHA = "abc"
	if effectiveRuntime("") != nil || effectiveRuntime("old") != nil {
		t.Fatal("stale read")
	}
	b, err := json.Marshal(effectiveRuntime("abc"))
	if err != nil || !strings.Contains(string(b), "mixed-port") || !strings.Contains(string(b), "dns") || strings.Contains(string(b), "authentication") {
		t.Fatal("invalid readback")
	}
}
