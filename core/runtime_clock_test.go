package main

import (
	"encoding/binary"
	"fmt"
	"net"
	"testing"
	"time"

	clock "github.com/metacubex/mihomo/ntp"
	clockService "github.com/metacubex/mihomo/ntp/ntp"
)

// Deliberately hold A's first reply until B has accepted its own. The only
// clock under test is the in-process offset. Never set the system clock.
func checkClockSwitch(t *testing.T) {
	bind := func() *net.UDPConn {
		t.Helper()
		c, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { _ = c.Close() })
		return c
	}
	request := func(c *net.UDPConn) func(time.Duration) {
		t.Helper()
		sample := installFixture(t, fmt.Sprintf("ntp: {enable: true, server: 127.0.0.1, port: %d, interval: 60, write-to-system: false}\n", c.LocalAddr().(*net.UDPAddr).Port))
		if v, ok := sample["clockService"].(map[string]bool); !ok || v["received"] || v["writeFailed"] {
			t.Fatalf("invalid startup status %v", v)
		}
		msg := make([]byte, 48)
		_ = c.SetReadDeadline(time.Now().Add(2 * time.Second))
		n, src, err := c.ReadFromUDP(msg)
		if err != nil || n != len(msg) {
			t.Fatalf("NTP request: %d %v", n, err)
		}
		return func(offset time.Duration) {
			t.Helper()
			r := make([]byte, 48)
			r[0], r[1] = 0x24, 2
			copy(r[24:32], msg[40:48])
			now := time.Now().Add(offset)
			stamp := uint64(now.Unix()+2208988800)<<32 | (uint64(now.Nanosecond())<<32)/1e9
			for _, i := range []int{16, 32, 40} {
				binary.BigEndian.PutUint64(r[i:], stamp)
			}
			if _, err := c.WriteToUDP(r, src); err != nil {
				t.Fatal(err)
			}
		}
	}
	if !isRunning {
		if err := handleStartListener(); err != nil {
			t.Fatal(err)
		}
	}
	oldReply := request(bind())
	newReply := request(bind())
	newReply(15 * time.Second)
	until := time.Now().Add(2 * time.Second)
	for clock.GetOffset() < 14*time.Second && time.Now().Before(until) {
		time.Sleep(time.Millisecond)
	}
	if got := clock.GetOffset(); got < 14*time.Second || got > 16*time.Second {
		t.Fatalf("current clock offset %s", got)
	}
	oldReply(-8 * time.Second)
	until = time.Now().Add(200 * time.Millisecond)
	for time.Now().Before(until) {
		if got := clock.GetOffset(); got < 14*time.Second || got > 16*time.Second {
			t.Fatalf("late NTP reply replaced current offset: %s", got)
		}
		time.Sleep(time.Millisecond)
	}
	sample := effectiveRuntime(activeConfigSHA)
	if v, ok := sample["clockService"].(map[string]bool); !ok || !v["received"] || v["writeFailed"] || len(v) != 2 {
		t.Fatalf("invalid active clock status %v", v)
	}
	off := installFixture(t, "ntp: {enable: true, interval: 0}\n")
	if off["clockService"] != nil || off["live"].(map[string]any)["ntp"].(map[string]any)["enable"] != false {
		t.Fatal("zero interval started a clock")
	}
	if _, _, err := prepareDocument([]byte("ntp: {enable: true, interval: 153722868}")); err == nil || err.Error() != "ntp.interval" {
		t.Fatal("unsafe interval allowed at installation")
	}
	if got := clock.GetOffset(); got != 0 {
		t.Errorf("disabled NTP retained offset %s", got)
	}

	handleStopListener()
	c := bind()
	paused := installFixture(t, fmt.Sprintf("ntp: {enable: true, server: 127.0.0.1, port: %d, write-to-system: false}\n", c.LocalAddr().(*net.UDPAddr).Port))
	if paused["clockService"] != nil {
		t.Fatal("staging started clock")
	}
	if err := handleStartListener(); err != nil {
		t.Fatal(err)
	}
	if running, _, _ := clockService.Status(); !running {
		t.Fatal("clock failed to resume")
	}
	handleStopListener()
	if running, _, _ := clockService.Status(); running {
		t.Fatal("pause kept clock")
	}
	if err := handleStartListener(); err != nil {
		t.Fatal(err)
	}
	late := request(bind())
	handleShutdown()
	late(19 * time.Second)
	if running, _, _ := clockService.Status(); running || clock.GetOffset() != 0 {
		t.Fatal("shutdown kept old clock")
	}
}
