package main

import "testing"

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
