package main

import (
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/metacubex/mihomo/constant"
)

func waitCountryCode(t *testing.T, ip string) string {
	t.Helper()
	ch := make(chan string, 1)
	handleGetCountryCode(ip, func(value string) {
		ch <- value
	})
	select {
	case got := <-ch:
		return got
	case <-time.After(2 * time.Second):
		t.Fatalf("handleGetCountryCode(%q) timed out", ip)
		return ""
	}
}

func TestHandleGetCountryCodeSkipsUninitializedAndInvalidMMDB(t *testing.T) {
	prevInit := isInit
	prevVerified := mmdbVerifiedPath
	prevHome := constant.Path.HomeDir()
	t.Cleanup(func() {
		runLock.Lock()
		isInit = prevInit
		mmdbVerifiedPath = prevVerified
		constant.SetHomeDir(prevHome)
		runLock.Unlock()
	})

	// 1. Before initClash runs, lookup must return "" instead of triggering
	// Mihomo's mmdb.IPInstance() -> log.Fatalln -> os.Exit(1).
	runLock.Lock()
	isInit = false
	mmdbVerifiedPath = ""
	runLock.Unlock()
	if got := waitCountryCode(t, "1.1.1.1"); got != "" {
		t.Fatalf("uninitialized lookup returned %q, want empty", got)
	}

	// 2. After initClash with an empty homeDir (before initGeo extracts MMDB),
	// lookup must return "" safely.
	emptyDir := t.TempDir()
	runLock.Lock()
	isInit = true
	mmdbVerifiedPath = ""
	constant.SetHomeDir(emptyDir)
	runLock.Unlock()
	if got := waitCountryCode(t, "1.1.1.1"); got != "" {
		t.Fatalf("missing MMDB lookup returned %q, want empty", got)
	}

	// 3. Corrupted GEOIP.metadb must fail mmdb.Verify cleanly instead of exiting.
	corruptPath := filepath.Join(emptyDir, "GEOIP.metadb")
	if err := os.WriteFile(corruptPath, []byte("not-a-valid-mmdb"), 0o600); err != nil {
		t.Fatalf("write corrupt mmdb: %v", err)
	}
	if got := waitCountryCode(t, "1.1.1.1"); got != "" {
		t.Fatalf("corrupt MMDB lookup returned %q, want empty", got)
	}
}

func TestPickCountryCodeSkipsProviderTags(t *testing.T) {
	cases := []struct {
		name  string
		codes []string
		want  string
	}{
		{name: "empty", codes: nil, want: ""},
		{name: "country first", codes: []string{"us", "google"}, want: "US"},
		{name: "provider before country", codes: []string{"google", "tw"}, want: "TW"},
		{name: "cloudflare before country", codes: []string{"cloudflare", "us"}, want: "US"},
		{name: "only non-country tags", codes: []string{"private", "google"}, want: ""},
		{name: "digits rejected", codes: []string{"12", "jp"}, want: "JP"},
	}
	for _, tc := range cases {
		if got := pickCountryCode(tc.codes); got != tc.want {
			t.Errorf("%s: pickCountryCode(%v) = %q, want %q", tc.name, tc.codes, got, tc.want)
		}
	}
}
