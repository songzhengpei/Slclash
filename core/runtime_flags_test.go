package main

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"os"
	"testing"
	"time"

	"github.com/metacubex/mihomo/common/utils"
	"github.com/metacubex/mihomo/component/resolver"
	"github.com/metacubex/mihomo/component/resource"
	"github.com/metacubex/mihomo/constant"
)

func checkRuntimeFlags(t *testing.T) {
	previousInit := isInit
	isInit = true
	defer func() { isInit = previousInit }()
	type headers struct{ ua, etag string }
	seen := make(chan headers, 8)
	local := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		seen <- headers{r.UserAgent(), r.Header.Get("If-None-Match")}
		w.Header().Set("ETag", `"local"`)
		if r.Header.Get("If-None-Match") == `"local"` {
			w.WriteHeader(304)
			return
		}
		_, _ = w.Write([]byte("local-data"))
	}))
	defer local.Close()
	vehicle := resource.NewHTTPVehicle(local.URL, "", "DIRECT", nil, 3*time.Second, 0)
	var previous utils.HashType
	read := func(ua, tag string) {
		t.Helper()
		body, hash, err := vehicle.Read(context.Background(), previous)
		if err != nil || !hash.IsValid() || tag != "" && (body != nil || !hash.Equal(previous)) || tag == "" && string(body) != "local-data" {
			t.Fatal("unexpected resource response", err)
		}
		if got := <-seen; got != (headers{ua, tag}) {
			t.Fatalf("incorrect resource headers, ua match %v tag match %v", got.ua == ua, got.etag == tag)
		}
		previous = hash
	}
	ip := netip.MustParseAddr("2001::1f90:c000:201")
	for i, on := range []bool{true, false, true} {
		ua := fmt.Sprintf("agent-%d", i)
		doc := fmt.Sprintf("global-ua: %s\netag-support: %t\nexperimental: {dialer-ip4p-convert: %t, quic-go-disable-ecn: %t, quic-go-disable-gso: %t}\n", ua, on, on, on, on)
		snap := installFixture(t, doc)
		flags := snap["live"].(map[string]any)["experimental"].(map[string]any)
		for _, key := range []string{"quic-go-disable-gso", "quic-go-disable-ecn", "dialer-ip4p-convert"} {
			if flags[key] != on {
				t.Fatalf("wrong process flag %s", key)
			}
		}
		if !on {
			// Verify we report the process reading separately from the parsed intent.
			t.Setenv("QUIC_GO_DISABLE_GSO", "1")
			current := effectiveRuntime(snap["digest"].(string))
			if current["live"].(map[string]any)["experimental"].(map[string]any)["quic-go-disable-gso"] != true ||
				current["parsed"].(map[string]any)["experimental"].(map[string]any)["quic-go-disable-gso"] != false {
				t.Fatal("GSO process flag confused with parsed value")
			}
			if err := initialGSO.restore(); err != nil {
				t.Fatal(err)
			}
		}
		if i == 2 {
			read(ua, `"local"`)
		} else {
			read(ua, "")
		}
		if on {
			read(ua, `"local"`)
		}
		if resolver.GetIP4PEnable() != on {
			t.Fatal("wrong IP4P flag")
		}
		got, port := resolver.LookupIP4P(ip, "443")
		if on && (got.String() != "192.0.2.1" || port != "8080") || !on && (got != ip || port != "443") {
			t.Fatal("IP4P conversion ignored switch")
		}
		for _, k := range []string{"QUIC_GO_DISABLE_GSO", "QUIC_GO_DISABLE_ECN"} {
			if (os.Getenv(k) == "true") != on {
				t.Fatal("stale transport option", k)
			}
		}
		if i == 2 {
			// Refuse a document only after Mihomo has applied its process flags.
			busy, port := loopbackSocket(t)
			defer busy.Close()
			const name = ".settings-0123456789abcdef0123456789abcdef.yaml"
			next := fmt.Sprintf("external-controller: 127.0.0.1:%d\nglobal-ua: rejected\netag-support: false\nexperimental: {quic-go-disable-ecn: false}\n", port)
			writeCandidateFixture(t, constant.Path.HomeDir(), "config.yaml", "profile: {store-selected: false}\n"+doc)
			writeCandidateFixture(t, constant.Path.HomeDir(), name, next)
			reply := applyCandidateLocked(candidateRequest{name, documentSHA([]byte(next)), "{}", ""})
			if reply.Stage != "listeners" || reply.Rollback != "restored" {
				t.Fatal("expected rollback", reply.Stage, reply.Rollback)
			}
			restored := effectiveRuntime(snap["digest"].(string))
			if restored == nil || !resolver.GetIP4PEnable() || os.Getenv(initialGSO.name) != "true" || os.Getenv(initialECN.name) != "true" {
				t.Fatal("failed install changed process flags")
			}
			read(ua, `"local"`)
		}
	}
	installFixture(t, "")
	if resolver.GetIP4PEnable() {
		t.Fatal("IP4P left enabled after omission")
	}
}
