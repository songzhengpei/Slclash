package main

import (
	"bufio"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"strings"
	"testing"
	"time"

	C "github.com/metacubex/mihomo/constant"
)

func checkController(t *testing.T) {
	oldInit := isInit
	isInit = true
	defer func() { isInit = oldInit }()
	isRunning = true
	for _, addr := range []string{"0.0.0.0:9090", ":9090", "127.0.0.1:0", "[::]:9000", "192.0.2.1:1", "localhost:8080"} {
		if _, _, err := prepareDocument([]byte("external-controller: '" + addr + "'\n")); err == nil {
			t.Fatal("accepted unsafe controller")
		}
	}
	const prefix = "profile: {store-selected: false}\nexternal-controller: "
	const auth = "\nsecret: PRIVATE_FIXTURE\n"
	l, _ := loopbackSocket(t)
	addr := l.Addr().String()
	held, _ := loopbackSocket(t)
	defer held.Close()
	busy := held.Addr().String()
	l.Close()
	checkFree := func(endpoint string) {
		t.Helper()
		probe, err := net.Listen("tcp", endpoint)
		if err != nil {
			t.Fatal("controller still owns port")
		}
		probe.Close()
	}
	client := http.Client{Timeout: 2 * time.Second, Transport: &http.Transport{DisableKeepAlives: true}}
	check := func(endpoint, token string, code int) {
		t.Helper()
		req, _ := http.NewRequest("GET", "http://"+endpoint+"/", nil)
		if token != "" {
			req.Header.Set("Authorization", "Bearer "+token)
		}
		resp, err := client.Do(req)
		if err != nil {
			t.Fatal("local controller unavailable")
		}
		resp.Body.Close()
		if resp.StatusCode != code {
			t.Fatalf("unexpected status %d", resp.StatusCode)
		}
	}
	baseline := prefix + addr + auth + "log-level: debug\n"
	sample := installFixture(t, baseline)
	data, _ := json.Marshal(sample)
	if sample["controllerStarted"] != true || strings.Contains(string(data), "PRIVATE_FIXTURE") || strings.Contains(string(data), addr) {
		t.Fatal("invalid public controller reading")
	}
	check(addr, "", 401)
	check(addr, "PRIVATE_FIXTURE", 200)
	profile, err := client.Get("http://" + addr + "/debug/pprof/")
	if err != nil || profile.StatusCode == 200 {
		t.Fatal("debug exposed a profiler")
	}
	profile.Body.Close()
	if setupConfigLocked([]byte("{")) == "" || activeConfigSHA != documentSHA([]byte(baseline)) {
		t.Fatal("bad setup replaced live runtime")
	}
	writeCandidateFixture(t, C.Path.HomeDir(), "config.yaml", baseline)
	const name = ".settings-0123456789abcdef0123456789abcdef.yaml"
	next := prefix + busy + auth
	writeCandidateFixture(t, C.Path.HomeDir(), name, next)
	reply := applyCandidateLocked(candidateRequest{name, documentSHA([]byte(next)), "{}", ""})
	if reply.Stage != "listeners" || reply.Rollback != "restored" || reply.Message != "external-controller did not start" || activeConfigSHA != documentSHA([]byte(baseline)) {
		t.Fatal("bad occupied-controller rollback", reply.Stage, reply.Rollback)
	}
	check(addr, "PRIVATE_FIXTURE", 200)
	for i := 0; i < 3; i++ {
		handleStopListener()
		if effectiveRuntime(activeConfigSHA)["controllerStarted"] != false {
			t.Fatal("paused receipt")
		}
		checkFree(addr)
		if err := handleStartListener(); err != nil {
			t.Fatal(err)
		}
	}
	check(addr, "", 401)
	verifyClosed := controllerStream(t, addr, "PRIVATE_FIXTURE")
	installFixture(t, fmt.Sprintf("%s%s\nsecret: NEW_FIXTURE\n", prefix, addr))
	verifyClosed()
	check(addr, "PRIVATE_FIXTURE", 401)
	check(addr, "NEW_FIXTURE", 200)
	if updateConfig(&UpdateParams{ExternalController: &busy}) == nil {
		t.Fatal("accepted occupied address")
	}
	check(addr, "NEW_FIXTURE", 200)
	handleStopListener()
	if err := handleStartListener(); err != nil {
		t.Fatal(err)
	}
	if localController == nil || !localController.serving.Load() {
		t.Fatal("resume after rejected compatibility update left controller unserved")
	}
	check(addr, "NEW_FIXTURE", 200)
	held.Close()
	if err := updateConfig(&UpdateParams{ExternalController: &busy}); err != nil {
		t.Fatal(err)
	}
	checkFree(addr)
	check(busy, "", 401)
	check(busy, "NEW_FIXTURE", 200)
	verifyClosed = controllerStream(t, busy, "NEW_FIXTURE")
	handleStopListener()
	verifyClosed()
	if err := handleStartListener(); err != nil {
		t.Fatal(err)
	}
	check(busy, "NEW_FIXTURE", 200)
	if installFixture(t, "")["controllerStarted"] != false {
		t.Fatal("disabled receipt")
	}
	checkFree(busy)
	// No matching on-disk generation. A failed transaction must not grant
	// permission to activate its services later.
	bad := prefix + busy + auth + candidateSource + candidateGroup
	writeCandidateFixture(t, C.Path.HomeDir(), name, bad)
	failed := applyCandidateLocked(candidateRequest{name, documentSHA([]byte(bad)), "{}", ""})
	if failed.Stage != "dependencies" || failed.Rollback != "failed" || servicesReady {
		t.Fatal("expected failed recovery", failed.Stage, failed.Rollback)
	}
	checkFree(busy)
	handleStopListener()
	if handleStartListener() == nil {
		t.Fatal("restarted a rejected generation")
	}
	checkFree(busy)
	installFixture(t, "")
	if err := handleStartListener(); err != nil {
		t.Fatal(err)
	}
}

func controllerStream(t *testing.T, addr, token string) func() {
	t.Helper()
	c, err := net.DialTimeout("tcp", addr, 2*time.Second)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { c.Close() })
	c.SetDeadline(time.Now().Add(2 * time.Second))
	fmt.Fprintf(c, "GET /traffic HTTP/1.1\r\nHost: %s\r\nConnection: Upgrade\r\nUpgrade: websocket\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\nAuthorization: Bearer %s\r\n\r\n", addr, token)
	r := bufio.NewReader(c)
	resp, err := http.ReadResponse(r, nil)
	if err != nil || resp.StatusCode != 101 {
		t.Fatal("fixture stream unavailable")
	}
	return func() {
		c.SetReadDeadline(time.Now().Add(500 * time.Millisecond))
		if _, err := r.ReadByte(); err != io.EOF {
			t.Error("old stream survived controller retirement")
		}
	}
}
