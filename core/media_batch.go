package main

import (
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"sort"
	"strings"
	"sync"
	"time"

	C "github.com/metacubex/mihomo/constant"
	P "github.com/metacubex/mihomo/constant/provider"
	"github.com/metacubex/mihomo/tunnel"
)

const (
	mediaUnavailable = `{"error":"batchUnavailable"}`
	maxMediaBatches  = 8
	mediaIdleLimit   = 10 * time.Minute
)

// A process-local lease holds actual leaf instances, not names to resolve
// again at dispatch. Closing a lease also fences probes already in flight.
type mediaBatch struct {
	leaves    map[string]C.Proxy
	digest    string
	epoch     uint64
	providers map[string]mediaProvider
	files     mediaFiles
	idle      *time.Timer
}

type mediaProvider struct {
	ref     P.ProxyProvider
	version uint32
}

var mediaBatches = struct {
	sync.Mutex
	byID map[string]*mediaBatch
}{byID: make(map[string]*mediaBatch)}

func handleMediaBatch(p *MediaCheckParams) string {
	if p.BatchOp == "open" {
		if p.BatchID != "" || (p.Digest == "") == (p.ProfilePath == "") {
			return mediaUnavailable
		}
		b := &mediaBatch{leaves: make(map[string]C.Proxy), digest: p.Digest}
		if p.ProfilePath != "" {
			if !b.loadOffline(p.ProfilePath) {
				return mediaUnavailable
			}
		} else if !b.loadRuntime() {
			return mediaUnavailable
		}
		names := make([]string, 0, len(b.leaves))
		for name, leaf := range b.leaves {
			if leaf != nil {
				names = append(names, name)
			}
		}
		sort.Strings(names)
		var token [16]byte
		if _, err := rand.Read(token[:]); err != nil || !b.current(true) {
			return mediaUnavailable
		}
		id := hex.EncodeToString(token[:])
		mediaBatches.Lock()
		defer mediaBatches.Unlock()
		if len(mediaBatches.byID) >= maxMediaBatches {
			return mediaUnavailable
		}
		mediaBatches.byID[id] = b
		b.idle = time.AfterFunc(mediaIdleLimit, func() { releaseMediaBatch(id) })
		return mediaBatchReply(id, names)
	}
	if p.BatchID == "" || p.ProfilePath != "" || p.Digest != "" {
		return mediaUnavailable
	}
	if p.BatchOp == "close" {
		releaseMediaBatch(p.BatchID)
		return mediaBatchReply(p.BatchID, nil)
	}
	b := lookupMediaBatch(p.BatchID)
	if b == nil || !b.current(p.BatchOp == "verify") {
		releaseMediaBatch(p.BatchID)
		return mediaUnavailable
	}
	if p.BatchOp == "verify" {
		return mediaBatchReply(p.BatchID, nil)
	}
	proxy := b.leaves[p.ProxyName]
	if p.BatchOp != "check" || proxy == nil {
		return mediaUnavailable
	}
	// No global lock is held during network I/O.
	result := probeMediaProxy(p, proxy)
	if !b.current(false) || lookupMediaBatch(p.BatchID) != b {
		releaseMediaBatch(p.BatchID)
		return mediaUnavailable
	}
	return result
}

func mediaBatchReply(id string, names []string) string {
	reply := map[string]any{"batchId": id}
	if names != nil {
		reply["proxyNames"] = names
	}
	raw, _ := json.Marshal(reply)
	return string(raw)
}

func lookupMediaBatch(id string) *mediaBatch {
	mediaBatches.Lock()
	defer mediaBatches.Unlock()
	b := mediaBatches.byID[id]
	if b != nil {
		b.idle.Reset(mediaIdleLimit)
	}
	return b
}

func releaseMediaBatch(id string) {
	mediaBatches.Lock()
	defer mediaBatches.Unlock()
	if b := mediaBatches.byID[id]; b != nil {
		delete(mediaBatches.byID, id)
		b.idle.Stop()
	}
}

func (b *mediaBatch) loadRuntime() bool {
	runLock.Lock()
	defer runLock.Unlock()
	if b.digest == "" || activeConfigSHA != b.digest || currentConfig == nil {
		return false
	}
	b.epoch = selectionEpoch
	b.providers = make(map[string]mediaProvider)
	for _, leaf := range tunnel.Proxies() {
		b.add(leaf)
	}
	for name, p := range tunnel.Providers() {
		if p == nil {
			return false
		}
		// Compatible providers repeat references from the top-level map.
		if p.VehicleType() == P.Compatible {
			continue
		}
		b.providers[name] = mediaProvider{p, p.Version()}
		for _, leaf := range p.Proxies() {
			b.add(leaf)
		}
	}
	return true
}

func (b *mediaBatch) current(verify bool) bool {
	if b.files != nil {
		return b.files.current(verify)
	}
	runLock.Lock()
	defer runLock.Unlock()
	if currentConfig == nil || b.digest != activeConfigSHA || b.epoch != selectionEpoch {
		return false
	}
	count := 0
	for name, p := range tunnel.Providers() {
		if p == nil {
			return false
		}
		if p.VehicleType() == P.Compatible {
			continue
		}
		count++
		source := b.providers[name]
		if source.ref != p || source.version != p.Version() {
			return false
		}
	}
	return count == len(b.providers)
}

// Matches the built-in and group exclusions of profile_proxy_resolver.dart.
// A duplicate must remain unusable regardless of provider iteration order.
func (b *mediaBatch) add(proxy C.Proxy) {
	if proxy == nil {
		return
	}
	name := proxy.Name()
	upper := strings.ToUpper(name)
	switch upper {
	case "", "REJECT", "GLOBAL", "PASS", "PASS-RULE", "COMPATIBLE", "REJECT-DROP":
		return
	}
	if strings.Contains(upper, "DIRECT") || strings.Contains(name, "直连") {
		return
	}
	if _, duplicate := b.leaves[name]; duplicate {
		proxy = nil
	} else {
		switch proxy.Type() {
		case C.PassRule, C.Selector, C.URLTest, C.Fallback, C.Relay, C.LoadBalance:
			proxy = nil
		}
	}
	b.leaves[name] = proxy
}
