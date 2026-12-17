package main

import (
	"os"
	"testing"

	"github.com/metacubex/mihomo/component/memory"
	"github.com/metacubex/mihomo/tunnel/statistic"
)

// Any attempt to read Info, addresses or other details panics.
type dashboardTracker struct {
	statistic.Tracker
	id string
}

func (tr dashboardTracker) ID() string { return tr.id }

func TestDashboardRuntimeAggregatesWithoutTrackerDetails(t *testing.T) {
	manager := new(statistic.Manager)
	a, b := dashboardTracker{id: "a"}, dashboardTracker{id: "b"}
	manager.Join(a)
	manager.Join(b)
	read := func(pid int32) (*memory.MemoryInfoStat, error) {
		if pid != int32(os.Getpid()) {
			t.Fatal("expected the core process")
		}
		return &memory.MemoryInfoStat{RSS: 1 << 33, VMS: 123}, nil
	}
	got := dashboardRuntime(manager, read)
	if len(got) != 2 || got["connections"] != 2 || got["memoryBytes"] != 1<<33 {
		t.Fatalf("unexpected aggregate: %v", got)
	}
	manager.Leave(b)
	if got := dashboardRuntime(manager, read); got["connections"] != 1 {
		t.Fatalf("stale connection count: %v", got)
	}
}

func TestDashboardRuntimeMissingRSSPreservesZeroConnections(t *testing.T) {
	got := dashboardRuntime(new(statistic.Manager), func(int32) (*memory.MemoryInfoStat, error) {
		return nil, os.ErrPermission
	})
	if count, ok := got["connections"]; !ok || count != 0 || len(got) != 1 {
		t.Fatalf("unexpected aggregate: %v", got)
	}
}
