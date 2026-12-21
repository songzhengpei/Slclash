package main

import (
	"encoding/json"
	"fmt"
	"net"
	"strings"
	"testing"
)

func checkLegacyAndForwards(t *testing.T) {
	if !isRunning {
		if err := handleStartListener(); err != nil {
			t.Fatal(err)
		}
	}
	defer installFixture(t, "")
	const ss = "ss-config: 'ss://aes-128-gcm:PRIVATE_FIXTURE@%s'\n"
	const vm = "vmess-config: 'vmess://PRIVATE_FIXTURE:11111111-1111-1111-1111-111111111111@%s'\n"
	const dual = "tunnels: ['tcp/udp,%s,127.0.0.1:1,DIRECT']\n"
	reject := func(body, category string) {
		t.Helper()
		buf := []byte(body)
		c, g, err := prepareDocument(buf)
		if err != nil {
			t.Fatal(err)
		}
		err = installDocumentLocked(c, g, &SetupParams{}, documentSHA(buf))
		if err == nil || !strings.Contains(err.Error(), category) || strings.Contains(err.Error(), "PRIVATE_FIXTURE") || activeConfigSHA != "" {
			t.Fatalf("bad bind result for %s: %v", category, err)
		}
	}
	checkFree := func(addr string) {
		t.Helper()
		l, err := net.Listen("tcp4", addr)
		if err != nil {
			t.Fatal(err)
		}
		l.Close()
		pc, err := net.ListenPacket("udp4", addr)
		if err != nil {
			t.Fatal(err)
		}
		pc.Close()
	}
	for _, tc := range []struct{ format, key string }{{ss, "ss-config"}, {vm, "vmess-config"}, {dual, "tunnels[0].tcp"}} {
		held, _ := loopbackSocket(t)
		addr := held.Addr().String()
		body := fmt.Sprintf(tc.format, addr)
		reject(body, tc.key)
		held.Close()
		checkFree(addr)
		snapshot := installFixture(t, body)
		if tc.format == dual {
			if !snapshot["tunnelStarted"].([]bool)[0] {
				t.Fatal("missing dual bind")
			}
		} else if !snapshot["legacyStarted"].(map[string]bool)[tc.key] {
			t.Fatal("missing legacy bind")
		}
		data, _ := json.Marshal(snapshot)
		if strings.Contains(string(data), "PRIVATE_FIXTURE") || strings.Contains(string(data), addr) {
			t.Fatal("sensitive endpoint in status")
		}
		handleStopListener()
		checkFree(addr)
		if err := handleStartListener(); err != nil {
			t.Fatal(err)
		}
		if l, err := net.Listen("tcp4", addr); err == nil {
			l.Close()
			t.Fatal("resume did not rebind")
		}
		installFixture(t, "")
		checkFree(addr)
	}
	held, err := net.ListenPacket("udp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	addr := held.LocalAddr().String()
	reject(fmt.Sprintf(dual, addr), "tunnels[0].udp")
	tuic := fmt.Sprintf("tuic-server: {enable: true, listen: '%s', token: [PRIVATE_FIXTURE]}\n", addr)
	reject(tuic, "tuic-server")
	held.Close()
	checkFree(addr)
	sample := installFixture(t, tuic)
	live := sample["live"].(map[string]any)["tuic-server"].(map[string]any)
	if live["enable"] != true || live["max-udp-relay-packet-size"].(int) >= 1500 || len(live) != 5 {
		t.Fatal("missing normalized TUIC limits")
	}
	if !sample["legacyStarted"].(map[string]bool)["tuic-server"] {
		t.Fatal("missing TUIC receipt")
	}
	installFixture(t, "")
	checkFree(addr)
	// A slash is legal inside a proxy name. Do not split a serialized key.
	doc := fmt.Sprintf("proxy-groups: [{name: 'PRIVATE_FIXTURE/1', type: select, proxies: [DIRECT]}]\ntunnels: ['tcp,%s,127.0.0.1:1,PRIVATE_FIXTURE/1']\n", addr)
	installFixture(t, doc)
	installFixture(t, doc)
	installFixture(t, "")
	checkFree(addr)
}
