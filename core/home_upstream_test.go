//go:build with_gvisor && cmfa && !no_tailscale

package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/metacubex/mihomo/adapter/outbound"
	C "github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/tunnel"
)

// Exercises the actual upstream constructor, lazy dial and Close without a
// tailnet, a real auth key, a phone, or a public control service. A failing
// loopback control endpoint cannot establish membership or validate routing.
func TestHomeMihomoLocalControlLifecycle(t *testing.T) {
	old := C.Path.HomeDir()
	oldMode, oldRunning := tunnel.Mode(), isRunning
	defer func() { C.SetHomeDir(old); tunnel.SetMode(oldMode); isRunning = oldRunning }()
	C.SetHomeDir(filepath.Join(t.TempDir(), "files"))
	owner := filepath.Join(C.Path.HomeDir(), ".runtime-owners", "7")
	if err := os.MkdirAll(filepath.Dir(owner), 0700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(owner, []byte(testHomeSource), 0600); err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(homeRoot(), 0700); err != nil {
		t.Fatal(err)
	}
	s := homeSettings{Enabled: true, Hostname: "SlClash", Revision: testHomeRev, Targets: []string{"192.168.50.0/24"}, ProbeHost: "192.168.50.1", ProbePort: 443, Scopes: []string{"7:" + testHomeSource}}
	raw, _ := json.Marshal(s)
	if err := os.WriteFile(filepath.Join(homeRoot(), "settings.json"), raw, 0600); err != nil {
		t.Fatal(err)
	}
	_, g, err := prepareDocument(testHomeDocument(t, s.Targets))
	if err != nil {
		t.Fatal(err)
	}
	h := g.home
	defer h.Close()
	tunnel.SetMode(tunnel.Rule)
	isRunning = false
	if h.start("") != "waiting" || h.live != nil {
		t.Fatal("started before listener")
	}
	isRunning = true
	if h.start("") != "login" || h.live != nil {
		t.Fatal("started without credentials")
	}
	var first string
	for i := 0; i < 2; i++ {
		hit := make(chan struct{}, 1)
		control := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			select {
			case hit <- struct{}{}:
			default:
			}
			http.Error(w, "test control offline", 503)
		}))
		defer control.Close()
		key := ""
		if i == 0 {
			key = "tskey-auth-test-only"
		}
		state := h.startWith(key, func(opt outbound.TailscaleOption) (*outbound.Tailscale, error) {
			if opt.AuthKey != key || opt.AcceptRoutes == nil || !*opt.AcceptRoutes || !opt.UDP {
				t.Fatal("wrong login or route settings")
			}
			if i == 0 {
				first = opt.StateDir
			} else if opt.StateDir != first {
				t.Fatal("identity path changed")
			}
			opt.ControlURL = control.URL
			ts, err := outbound.NewTailscale(opt)
			if err != nil {
				t.Fatal(err)
			}
			return ts, nil
		})
		if state != "connecting" {
			t.Fatalf("start %d: %s", i, state)
		}
		select {
		case <-hit:
		case <-time.After(12 * time.Second):
			t.Fatal("no connection attempt")
		}
		if err := h.Close(); err != nil {
			t.Fatal(err)
		}
		control.Close()
		if h.status != "waiting" || h.live != nil || identityID() == "" {
			t.Fatal("close or identity persistence failed")
		}
	}
}
