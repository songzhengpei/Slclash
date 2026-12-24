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
	if len(got) != 3 || got["connections"] != 2 || got["processRssBytes"] != 1<<33 ||
		got["memoryBytes"] == 0 || got["memoryBytes"] == got["processRssBytes"] {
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
	if count, ok := got["connections"]; !ok || count != 0 || len(got) != 2 || got["memoryBytes"] == 0 {
		t.Fatalf("unexpected aggregate: %v", got)
	}
}

func TestDashboardMemoryBreakdownIsOptIn(t *testing.T) {
	sample := handleDashboardInsights("memoryBreakdown")
	if sample["memoryBytes"] != sample["heapInuse"].(uint64)+sample["stackInuse"].(uint64) ||
		sample["heapAlloc"].(uint64) > sample["heapInuse"].(uint64) ||
		sample["heapReleased"].(uint64) > sample["heapIdle"].(uint64) {
		t.Fatalf("inconsistent Go memory snapshot: %v", sample)
	}
	if _, ok := sample["connections"]; ok {
		t.Fatal("memory-only snapshot must not include connections")
	}
	row := handleDashboardInsights("runtime")
	if row["memoryBytes"].(uint64) == 0 || row["heapAlloc"] != nil {
		t.Fatalf("unexpected runtime snapshot: %v", row)
	}
	if handleDashboardInsights("ranking")["memoryBytes"] != nil {
		t.Fatal("ranking must not collect memory")
	}
}
