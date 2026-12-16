package providerbridge

import (
	"errors"
	"os"
	"path/filepath"
	"sync"
	"testing"
	"time"

	"github.com/metacubex/mihomo/adapter/provider"
	"github.com/metacubex/mihomo/component/resource"
	C "github.com/metacubex/mihomo/constant"
	cp "github.com/metacubex/mihomo/constant/provider"
)

type registryFixture struct {
	*Registry
	mu            sync.Mutex
	sources       Sources
	invalidations int
}

func newRegistryFixture() *registryFixture {
	f := new(registryFixture)
	f.Registry = NewRegistry(&f.mu, func() Sources { return f.sources }, func() { f.invalidations++ })
	return f
}

func (f *registryFixture) replace(proxy cp.ProxyProvider, rule cp.RuleProvider) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.sources = Sources{}
	if proxy != nil {
		f.sources.Proxies = map[string]cp.ProxyProvider{proxy.Name(): proxy}
	}
	if rule != nil {
		f.sources.Rules = map[string]cp.RuleProvider{rule.Name(): rule}
	}
	f.AdvanceLocked(true)
}

func (f *registryFixture) target(p cp.Provider) Target {
	f.mu.Lock()
	defer f.mu.Unlock()
	return Target{Name: p.Name(), Type: p.Type().String(), Generation: f.GenerationLocked()}
}

func localProxy(t *testing.T, path string) *provider.ProxySetProvider {
	t.Helper()
	p, err := provider.NewProxySetProvider("test-rule", 0, nil,
		func([]byte) ([]C.Proxy, error) { return []C.Proxy{}, nil },
		resource.NewFileVehicle(path), provider.NewHealthCheck(nil, "", 0, 0, true, nil))
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = p.Close() })
	return p
}

func TestRegistrySideLoadFollowsReplacementAndCompensationWithoutListing(t *testing.T) {
	f := newRegistryFixture()
	dir := t.TempDir()
	a, b := localProxy(t, filepath.Join(dir, "a")), localProxy(t, filepath.Join(dir, "b"))
	for i, p := range []*provider.ProxySetProvider{a, b, a} {
		f.replace(p, nil)
		if err := f.SideLoad(f.target(p), []byte{byte(i)}); err != nil {
			t.Fatal(err)
		}
	}
	if a.Version() != 2 || b.Version() != 1 || f.invalidations != 3 {
		t.Fatalf("versions = %d/%d, invalidations = %d", a.Version(), b.Version(), f.invalidations)
	}
	card := f.target(a)
	f.mu.Lock()
	f.AdvanceLocked(false)
	f.mu.Unlock()
	if err := f.SideLoad(card, []byte("late")); !errors.Is(err, errStale) {
		t.Fatalf("shutdown kept old providers writable: %v", err)
	}
}

func TestRegistrySameNameListsBothAndRejectsWrites(t *testing.T) {
	f := newRegistryFixture()
	proxy, rule := localProxy(t, filepath.Join(t.TempDir(), "p")), newTestRuleProvider(t, nil)
	f.replace(proxy, rule)
	f.mu.Lock()
	all := f.SourcesLocked().All()
	found, err := f.SourcesLocked().Resolve(proxy.Name())
	f.mu.Unlock()
	if len(all) != 2 || all[0] != proxy || all[1] != rule || found != nil || !errors.Is(err, errAmbiguous) {
		t.Fatalf("unexpected list or single lookup: %v, %v, %v", all, found, err)
	}
	if err := f.Update(f.target(proxy)); !errors.Is(err, errAmbiguous) {
		t.Fatalf("update: %v", err)
	}
	if err := f.SideLoad(f.target(rule), []byte("example.org")); !errors.Is(err, errAmbiguous) {
		t.Fatalf("side load: %v", err)
	}
	if proxy.Version() != 0 || rule.Count() != 0 || f.invalidations != 0 {
		t.Fatal("conflicting targets changed")
	}
	f.replace(nil, rule)
	if err := f.SideLoad(f.target(rule), []byte("example.org\n")); err != nil {
		t.Fatal(err)
	}
}

// Simulate network latency or a pause after commit without opening a socket.
type pausedProxy struct {
	cp.ProxyProvider
	paused, resume chan struct{}
	afterCommit    bool
}

func (p *pausedProxy) UpdateGuarded(commit func(func() error) error) error {
	pause := func() {
		close(p.paused)
		<-p.resume
	}
	if !p.afterCommit {
		pause()
	}
	err := commit(func() error {
		return SideUpdateExternalProvider(p.ProxyProvider, []byte("old"))
	})
	if p.afterCommit {
		pause()
	}
	return err
}

func TestRegistryRejectsStaleRefresh(t *testing.T) {
	for _, scenario := range []string{"same path", "A-B-A", "after commit"} {
		t.Run(scenario, func(t *testing.T) {
			f := newRegistryFixture()
			path := filepath.Join(t.TempDir(), "shared")
			old := &pausedProxy{localProxy(t, path), make(chan struct{}), make(chan struct{}), scenario == "after commit"}
			next := localProxy(t, path)
			f.replace(old, nil)
			result := make(chan error, 1)
			resume := sync.OnceFunc(func() { close(old.resume) })
			defer resume()
			card := f.target(old)
			go func() { result <- f.Update(card) }()
			select {
			case <-old.paused:
			case <-time.After(3 * time.Second):
				t.Fatal("update did not reach pause")
			}
			if !f.mu.TryLock() {
				t.Fatal("pending request held application lock")
			}
			all := f.SourcesLocked().All()
			f.mu.Unlock()
			if len(all) != 1 || all[0] != old {
				t.Fatal("list inaccessible during refresh")
			}
			if err := f.Update(card); !errors.Is(err, errBusy) {
				t.Fatalf("overlapping update: %v", err)
			}
			if err := f.SideLoad(card, []byte("overlap")); !errors.Is(err, errBusy) {
				t.Fatalf("overlapping import: %v", err)
			}
			f.replace(next, nil)
			if err := f.SideLoad(f.target(next), []byte("new")); err != nil {
				t.Fatal(err)
			}
			if scenario == "A-B-A" {
				f.replace(old, nil)
			}
			resume()
			select {
			case err := <-result:
				if !errors.Is(err, errStale) {
					t.Fatalf("late result: %v", err)
				}
			case <-time.After(3 * time.Second):
				t.Fatal("late update did not finish")
			}
			if buf, err := os.ReadFile(path); err != nil || string(buf) != "new" {
				t.Fatalf("shared file changed: %q, %v", buf, err)
			}
			want := 1
			if old.afterCommit {
				want++
			}
			if f.invalidations != want {
				t.Fatalf("invalidations = %d, want %d", f.invalidations, want)
			}
		})
	}
}

func TestRegistryMihomoGuard(t *testing.T) {
	f := newRegistryFixture()
	path := filepath.Join(t.TempDir(), "proxy")
	p := localProxy(t, path)
	f.replace(p, nil)
	if err := f.Update(f.target(p)); !errors.Is(err, os.ErrNotExist) {
		t.Fatalf("missing file: %v", err)
	}
	if err := os.WriteFile(path, []byte("local"), 0600); err != nil {
		t.Fatal(err)
	}
	if err := f.Update(f.target(p)); err != nil {
		t.Fatal(err)
	}
	if p.Version() != 1 || f.invalidations != 1 {
		t.Fatalf("version = %d, invalidations = %d", p.Version(), f.invalidations)
	}
	if _, ok := any(newTestRuleProvider(t, nil)).(guardedUpdater); !ok {
		t.Fatal("missing rule provider guard")
	}
}

func TestRegistryRejectsQueuedAndPreviousProcessTargets(t *testing.T) {
	path := filepath.Join(t.TempDir(), "shared")
	if err := os.WriteFile(path, []byte("current"), 0600); err != nil {
		t.Fatal(err)
	}
	a, b := localProxy(t, path), localProxy(t, path)
	f := newRegistryFixture()
	f.replace(a, nil)
	card := f.target(a)
	f.mu.Lock()
	results := make(chan error, 2)
	go func() { results <- f.SideLoad(card, []byte("old")) }()
	go func() { results <- f.Update(card) }()
	// Both queued commands first acquire the application lock after B won.
	f.sources.Proxies[b.Name()] = b
	f.AdvanceLocked(true)
	f.mu.Unlock()
	for i := 0; i < 2; i++ {
		if err := <-results; !errors.Is(err, errStale) {
			t.Fatalf("queued request escaped guard: %v", err)
		}
	}
	restarted := newRegistryFixture()
	restarted.replace(b, nil)
	for _, bad := range []Target{
		card,
		{Name: b.Name()},
		{Name: b.Name(), Type: "Rule", Generation: restarted.target(b).Generation},
	} {
		if err := restarted.SideLoad(bad, []byte("wrong")); !errors.Is(err, errStale) {
			t.Fatalf("invalid side load: %v", err)
		}
		if err := restarted.Update(bad); !errors.Is(err, errStale) {
			t.Fatalf("invalid update: %v", err)
		}
	}
	if buf, err := os.ReadFile(path); err != nil || string(buf) != "current" || b.Version() != 0 {
		t.Fatalf("incorrect write: file=%q, err=%v, version=%d", buf, err, b.Version())
	}
}
