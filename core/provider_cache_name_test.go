package main

import (
	"path/filepath"
	"testing"

	C "github.com/metacubex/mihomo/constant"
)

func TestProviderScopedFilename(t *testing.T) {
	cfg, err := normalizeRawConfig([]byte(`tls:
  custom-certifactes: [test-root]
proxy-providers:
  source:
    type: http
    url: https://example.invalid/B
    header:
      X-Values: ["a:b","2"]
      Authorization: ["test-甲"]
`))
	if err != nil {
		t.Fatal(err)
	}
	definition := cfg.ProxyProvider["source"]
	url := definition["url"].(string)
	if got := providerCacheName(url, definition, cfg.TLS.CustomTrustCert); got != "v1-f3d5fe85cb807d55ce6f555449d3657cc9544a647d0176cdccb0a2362eb38cb3" {
		t.Fatalf("cache mismatch: header type %T, got %q", definition["header"], got)
	}
	if providerCacheName(url, nil, nil) != "7af9603ecbc2b7b207b8df755425c890" {
		t.Fatal("ordinary cache path changed")
	}
}

// Use both an old URL-only file and a scoped one. Reading the wrong generation
// should produce no leaf, even if the declaration supplies a path to it.
func TestProviderOfflineCacheIsolation(t *testing.T) {
	home := t.TempDir()
	profile := filepath.Join(home, "profiles", "7.yaml")
	dir := filepath.Join(home, "profiles", "providers", "7", "proxies")
	legacy := filepath.Join(dir, "7af9603ecbc2b7b207b8df755425c890")
	writeMediaFile(t, legacy, "proxies: [{name: legacy, type: direct}]")
	const url = "https://example.invalid/B"
	name := providerCacheName(url, map[string]any{"header": map[string]any{"Authorization": []any{"first"}}}, nil)
	writeMediaFile(t, filepath.Join(dir, name), "proxies: [{name: scoped, type: direct}]")
	for _, tc := range []struct{ header, leaf string }{{"first", "scoped"}, {"second", ""}, {"first", "scoped"}, {"", "legacy"}} {
		text := "proxy-providers:\n  source:\n    type: http\n    url: " + url + "\n    path: " + legacy + "\n"
		if tc.header != "" {
			text += "    header: {Authorization: [" + tc.header + "]}\n"
		}
		writeMediaFile(t, profile, text)
		b := mediaBatch{leaves: map[string]C.Proxy{}}
		if !b.loadOffline(profile) {
			t.Fatal("offline load failed")
		}
		if tc.leaf == "" {
			if len(b.leaves) != 0 {
				t.Error("used a cache from another identity")
			}
		} else if len(b.leaves) != 1 || b.leaves[tc.leaf] == nil {
			t.Errorf("missing %s", tc.leaf)
		}
	}
}
