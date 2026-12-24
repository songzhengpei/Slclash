package main

import (
	"os"
	"runtime"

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
	result := dashboardMemory(readMemory, false)
	result["connections"] = connections
	return result
}

// This Mihomo revision's Manager.Memory reports process RSS, including
// Android and native mappings. Keep Go heap spans and stacks separate.
func dashboardMemory(readMemory func(int32) (*memory.MemoryInfoStat, error), breakdown bool) map[string]uint64 {
	var m runtime.MemStats
	runtime.ReadMemStats(&m)
	result := map[string]uint64{"memoryBytes": m.HeapInuse + m.StackInuse}
	if breakdown {
		result["heapInuse"] = m.HeapInuse
		result["stackInuse"] = m.StackInuse
		result["heapAlloc"] = m.HeapAlloc
		result["heapIdle"] = m.HeapIdle
		result["heapReleased"] = m.HeapReleased
		result["nextGC"] = m.NextGC
		result["numGC"] = uint64(m.NumGC)
		result["sys"] = m.Sys
	}
	if info, err := readMemory(int32(os.Getpid())); err == nil && info != nil && info.RSS > 0 {
		result["processRssBytes"] = info.RSS
	}
	return result
}
