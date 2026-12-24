package main

import (
	"bytes"
	"crypto/md5"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strings"

	"github.com/metacubex/mihomo/adapter"
	"github.com/metacubex/mihomo/adapter/provider"
	"github.com/metacubex/mihomo/component/age"
	"github.com/metacubex/mihomo/config"
)

// Offline probes may only use the requested source and its own local cache.
// Never apply a config, start provider workers or borrow the live tunnel.
type mediaFiles map[string]mediaFile
type mediaFile struct {
	info   os.FileInfo
	digest string
}

func (files mediaFiles) read(path string) ([]byte, error) {
	info, err := os.Lstat(path)
	if os.IsNotExist(err) {
		files[path] = mediaFile{}
	}
	if err != nil {
		return nil, err
	}
	if !info.Mode().IsRegular() {
		return nil, os.ErrInvalid
	}
	raw, err := os.ReadFile(path)
	if err == nil {
		files[path] = mediaFile{info, documentSHA(raw)}
	}
	return raw, err
}

// Detect replacement as well as in-place edits. Hash only at the batch
// boundaries, avoiding a full file read/parse per tested proxy.
func (files mediaFiles) current(verify bool) bool {
	for path, source := range files {
		info, err := os.Lstat(path)
		if source.info == nil && os.IsNotExist(err) {
			continue
		}
		if err != nil || source.info == nil || !os.SameFile(source.info, info) ||
			info.Size() != source.info.Size() || !info.ModTime().Equal(source.info.ModTime()) {
			return false
		}
		if verify {
			raw, err := os.ReadFile(path)
			if err != nil || documentSHA(raw) != source.digest {
				return false
			}
		}
	}
	return true
}

var mediaGeneration = regexp.MustCompile("^[0-9a-f]{32}$")
var mediaProfileFile = regexp.MustCompile("^[0-9]+[.]yaml$")

func (b *mediaBatch) loadOffline(path string) bool {
	base := filepath.Base(path)
	if !filepath.IsAbs(path) || !mediaProfileFile.MatchString(base) {
		return false
	}
	id := strings.TrimSuffix(base, ".yaml")
	profiles := filepath.Dir(path)
	home := filepath.Dir(profiles)
	b.files = mediaFiles{}
	pending := filepath.Join(home, ".restore-pending")
	if _, err := os.Lstat(pending); !os.IsNotExist(err) {
		return false
	}
	b.files[pending] = mediaFile{}
	// Same generation layout as Dart ProviderCache.read().
	dir := filepath.Join(profiles, "providers", id)
	markerRoot := filepath.Join(home, ".provider-generations")
	if info, err := os.Lstat(markerRoot); !os.IsNotExist(err) && (err != nil || !info.IsDir()) {
		return false
	}
	token, err := b.files.read(filepath.Join(markerRoot, id))
	if err == nil {
		if !mediaGeneration.Match(token) {
			return false
		}
		dir = filepath.Join(dir, string(token))
	} else if !os.IsNotExist(err) {
		return false
	}

	raw, err := b.files.read(path)
	if err != nil {
		return false
	}
	cfg, err := config.UnmarshalRawConfig(raw)
	if err != nil {
		return false
	}
	for _, mapping := range cfg.Proxy {
		if !isolatedMediaAdapter(mapping) {
			if name, ok := mapping["name"].(string); ok {
				b.leaves[name] = nil
			}
			continue
		}
		leaf, err := adapter.ParseProxy(mapping)
		if err != nil || leaf.ProxyInfo().DialerProxy != "" {
			if name, ok := mapping["name"].(string); ok {
				b.leaves[name] = nil
			}
			continue
		}
		b.add(leaf)
	}
	for name, mapping := range cfg.ProxyProvider {
		b.loadOfflineProvider(name, mapping, profiles, dir)
	}
	return true
}

func (b *mediaBatch) loadOfflineProvider(name string, mapping map[string]any, profiles, dir string) {
	// Dynamic expressions can replace the adapter type after validation.
	if override, ok := mapping["override"].(map[string]any); ok && override["override-expr"] != nil {
		return
	}
	var path string
	switch mapping["type"] {
	case "inline":
	case "http":
		url, _ := mapping["url"].(string)
		if url == "" {
			return
		}
		// MD5 is the app's existing filename convention, not a trust check.
		path = filepath.Join(dir, "proxies", fmt.Sprintf("%x", md5.Sum([]byte(url))))
	case "file":
		path, _ = mapping["path"].(string)
		if path == "" {
			return
		}
		if !filepath.IsAbs(path) {
			path = filepath.Join(profiles, path)
		}
	default:
		return
	}
	if path != "" {
		rel, err := filepath.Rel(dir, path)
		if err != nil || !filepath.IsLocal(rel) {
			return
		}
		// Reject links between the profile directory and cache leaf.
		for parent := filepath.Dir(filepath.Clean(path)); parent != profiles; parent = filepath.Dir(parent) {
			info, err := os.Lstat(parent)
			if err != nil || !info.IsDir() || parent == filepath.Dir(parent) {
				return
			}
		}
		buf, err := b.files.read(path)
		if err != nil {
			return
		}
		if bytes.HasPrefix(buf, []byte(age.FileHeader)) {
			return // Decryption belongs to the owning runtime, including its global keys.
		}
		nodes, err := normalizeProviderContent(buf)
		if err != nil {
			return
		}
		mapping["type"] = "inline"
		mapping["payload"] = nodes
	}
	var payload []map[string]any
	switch nodes := mapping["payload"].(type) {
	case []any:
		for _, node := range nodes {
			if m, ok := node.(map[string]any); ok && isolatedMediaAdapter(m) {
				payload = append(payload, m)
			}
		}
	case []map[string]any:
		for _, m := range nodes {
			if isolatedMediaAdapter(m) {
				payload = append(payload, m)
			}
		}
	}
	if len(payload) == 0 {
		return
	}
	mapping["payload"] = payload
	// Reuse Mihomo's filter/override decoder, without constructing a fetcher.
	// Nil tunnel prevents accidental live dialer lookup.
	delete(mapping, "health-check")
	parsed, err := provider.ParseProxyProvider(name, mapping, nil)
	if err != nil {
		return
	}
	defer parsed.(*provider.InlineProvider).Close()
	for _, leaf := range parsed.Proxies() {
		if leaf.ProxyInfo().DialerProxy != "" {
			b.leaves[leaf.Name()] = nil
			continue
		}
		b.add(leaf)
	}
}

// These constructors register a process-global DNS client, even before dial.
// Only a live, acknowledged runtime can safely supply their instances.
func isolatedMediaAdapter(node map[string]any) bool {
	kind, _ := node["type"].(string)
	return kind != "tailscale" && kind != "easytier" && kind != "rematch"
}
