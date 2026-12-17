package main

import (
	"os"

	"github.com/metacubex/mihomo/component/memory"
	"github.com/metacubex/mihomo/tunnel/statistic"
)

func handleGetDashboardRuntime() map[string]uint64 {
	return dashboardRuntime(statistic.DefaultManager, memory.GetMemoryInfo)
}

func dashboardRuntime(manager *statistic.Manager, readMemory func(int32) (*memory.MemoryInfoStat, error)) map[string]uint64 {
	// Count all active trackers, independent of the byte accounting scope.
	// Range is concurrent-safe and never requires fetching connection metadata.
	var connections uint64
	manager.Range(func(statistic.Tracker) bool {
		connections++
		return true
	})
	result := map[string]uint64{"connections": connections}
	// Read the core process directly, without mutating Manager's cached RSS.
	if info, err := readMemory(int32(os.Getpid())); err == nil && info != nil && info.RSS > 0 {
		result["memoryBytes"] = info.RSS
	}
	return result
}
