package providerbridge

import (
	"context"
	"encoding/json"
	"sync"
	"sync/atomic"
	"testing"

	G "github.com/metacubex/mihomo/adapter/outboundgroup"
	"github.com/metacubex/mihomo/adapter/provider"
	"github.com/metacubex/mihomo/common/utils"
	C "github.com/metacubex/mihomo/constant"
	P "github.com/metacubex/mihomo/constant/provider"
)

// A provider replaces whole objects even if names and counts stay the same.
type snapshotMember struct {
	C.Proxy
	name  string
	delay uint16
}

func (m *snapshotMember) Name() string                      { return m.name }
func (m *snapshotMember) AliveForTestUrl(string) bool       { return true }
func (m *snapshotMember) LastDelayForTestUrl(string) uint16 { return m.delay }

type snapshotSource struct {
	P.ProxyProvider
	version atomic.Uint32
	touches atomic.Int32
	rows    [][]C.Proxy
}

func (s *snapshotSource) Version() uint32    { return s.version.Load() }
func (s *snapshotSource) Proxies() []C.Proxy { return s.rows[int(s.Version())%len(s.rows)] }
func (s *snapshotSource) Touch()             { s.touches.Add(1) }

func TestAutomaticGroupRefresh(t *testing.T) {
	first := &snapshotMember{name: "one", delay: 41}
	old := &snapshotMember{name: "two", delay: 12}
	replacement := &snapshotMember{name: "two", delay: 13}
	fallback := &snapshotMember{name: "empty", delay: 200}
	fixed := &snapshotSource{rows: [][]C.Proxy{{first}}}
	changing := &snapshotSource{rows: [][]C.Proxy{{old}, {replacement}, {}}}
	u, err := G.NewURLTest(G.GroupCommonOption{Name: "automatic"}, G.URLTestOption{Tolerance: 50}, fallback, []P.ProxyProvider{fixed, changing})
	if err != nil {
		t.Fatal(err)
	}
	if u.Unwrap(nil, false) != old {
		t.Fatal("initial fastest node")
	}
	changing.version.Store(1)
	if u.Unwrap(nil, false) != replacement {
		t.Error("same name kept the old endpoint after refresh")
	}
	u.ForceSet("") // discard the short-lived result, keep the tolerance history
	if u.Unwrap(nil, false) != replacement {
		t.Error("tolerance revived an obsolete endpoint")
	}
	u.ForceSet("two")
	if u.Unwrap(nil, false) != replacement {
		t.Error("explicit choice ignored")
	}
	changing.version.Store(2)
	if u.Unwrap(nil, false) != first {
		t.Error("removed choice still receives traffic")
	}
	changing.version.Store(3)
	if u.Unwrap(nil, true) != old {
		t.Error("returning choice ignored")
	}
	if fixed.touches.Load() != 1 || changing.touches.Load() != 1 {
		t.Fatal("observation initiated a test or dispatch failed to touch")
	}
}

func TestGroupSelectionDuringRead(t *testing.T) {
	first := &snapshotMember{name: "default", delay: 23}
	second := &snapshotMember{name: "other-node", delay: 11}
	source := &snapshotSource{rows: [][]C.Proxy{{first, second}}}
	providers := []P.ProxyProvider{source}
	opt := G.GroupCommonOption{Name: "choice"}
	selector, err := G.NewSelector(opt, G.SelectorOption{DefaultSelected: second.name}, first, providers)
	if err != nil || selector.Now() != second.name {
		t.Fatal("selector creation", err)
	}
	auto, err := G.NewURLTest(opt, G.URLTestOption{}, first, providers)
	if err != nil {
		t.Fatal(err)
	}
	failover, err := G.NewFallback(opt, G.FallbackOption{}, first, providers)
	if err != nil {
		t.Fatal(err)
	}
	for _, group := range []G.ProxyGroup{selector, auto, failover} {
		t.Run(group.Type().String(), func(t *testing.T) {
			setter := group.(G.SelectAble)
			start := make(chan struct{})
			var wg sync.WaitGroup
			wg.Add(2)
			go func() {
				defer wg.Done()
				<-start
				for i := 0; i < 128; i++ {
					if err := setter.Set(first.name); err != nil {
						t.Error(err)
						return
					}
					setter.ForceSet(second.name)
				}
			}()
			go func() {
				defer wg.Done()
				<-start
				for i := 0; i < 128; i++ {
					if got := group.Unwrap(nil, false); got != first && got != second {
						t.Error("invalid proxy")
						return
					}
					if _, err := json.Marshal(group); err != nil {
						t.Error(err)
						return
					}
				}
			}()
			close(start)
			wg.Wait()
			if group.Unwrap(nil, false) != second {
				t.Fatal("last selection lost")
			}
		})
	}
}

// In a mixed group, an unchanged winner still benefits from tolerance.
// Reusing its display name in a replacement provider is not sufficient.
func TestAutomaticGroupTolerance(t *testing.T) {
	slow := &snapshotMember{name: "one", delay: 41}
	quick := &snapshotMember{name: "one", delay: 10}
	old := &snapshotMember{name: "two", delay: 12}
	fresh := &snapshotMember{name: "two", delay: 13}
	empty := &snapshotMember{name: "empty", delay: 200}
	a := &snapshotSource{rows: [][]C.Proxy{{slow}, {quick}, {}, {quick}}}
	b := &snapshotSource{rows: [][]C.Proxy{{old}, {fresh}, {}, {fresh}}}
	u, err := G.NewURLTest(G.GroupCommonOption{Name: "speed"}, G.URLTestOption{Tolerance: 50}, empty, []P.ProxyProvider{a, b})
	if err != nil {
		t.Fatal(err)
	}
	check := func(want C.Proxy) {
		t.Helper()
		if got := u.Unwrap(nil, false); got != want {
			t.Fatalf("got %s (%p), wanted %s (%p)", got.Name(), got, want.Name(), want)
		}
	}
	check(old)
	a.version.Store(1)
	check(old)
	b.version.Store(1)
	check(quick)
	if err := u.Set("two"); err != nil {
		t.Fatal(err)
	}
	check(fresh)
	a.version.Store(2)
	b.version.Store(2)
	check(empty)
	a.version.Store(3)
	check(quick)
	b.version.Store(3)
	check(fresh)
	u.ForceSet("")
	check(fresh)
	if u.Unwrap(nil, true) != fresh || a.touches.Load() != 1 || b.touches.Load() != 1 {
		t.Fatal("cached dispatch must touch each source once")
	}
}

type pendingMember struct {
	*snapshotMember
	started, resume chan struct{}
}

func (p *pendingMember) AliveForTestUrl(string) bool {
	close(p.started)
	<-p.resume
	return false
}

func TestFallbackLateFailure(t *testing.T) {
	first := &snapshotMember{name: "one"}
	bad := &pendingMember{&snapshotMember{name: "two"}, make(chan struct{}), make(chan struct{})}
	fresh := &snapshotMember{name: "three"}
	source := &snapshotSource{rows: [][]C.Proxy{{first, bad, fresh}}}
	f, err := G.NewFallback(G.GroupCommonOption{Name: "backup"}, G.FallbackOption{}, first, []P.ProxyProvider{source})
	if err != nil {
		t.Fatal(err)
	}
	f.ForceSet(bad.Name())
	done := make(chan struct{})
	go func() { defer close(done); f.Unwrap(nil, false) }()
	<-bad.started
	f.ForceSet(fresh.Name())
	close(bad.resume)
	<-done
	if f.Unwrap(nil, false) != fresh {
		t.Fatal("late failure cleared a newer choice")
	}
}

// Simulate the first successful write on two independent early connections.
type earlyConn struct{ C.Conn }

func (*earlyConn) AppendToChains(C.ProxyAdapter) {}
func (*earlyConn) NeedHandshake() bool           { return true }
func (*earlyConn) Write(b []byte) (int, error)   { return len(b), nil }
func (*snapshotMember) DialContext(context.Context, *C.Metadata) (C.Conn, error) {
	return &earlyConn{}, nil
}

func TestGroupSelectionConcurrentSuccess(t *testing.T) {
	p := &snapshotMember{name: "first"}
	s := &snapshotSource{rows: [][]C.Proxy{{p}}}
	g, err := G.NewURLTest(G.GroupCommonOption{Name: "test"}, G.URLTestOption{}, p, []P.ProxyProvider{s})
	if err != nil {
		t.Fatal(err)
	}
	dial := func() C.Conn {
		c, err := g.DialContext(context.Background(), &C.Metadata{})
		if err != nil {
			t.Fatal(err)
		}
		return c
	}
	a, b := dial(), dial()
	done := make(chan struct{})
	go func() { defer close(done); _, _ = a.Write([]byte{1}) }()
	_, _ = b.Write([]byte{2})
	<-done
}

func TestGroupSelectionConcurrentProviderCheck(t *testing.T) {
	p := newTestProxyProvider(t, nil)
	defer p.Close()
	done := make(chan struct{})
	go func() {
		defer close(done)
		for i := 0; i < 128; i++ {
			p.HealthCheck()
		}
	}()
	for i := 0; i < 32; i++ {
		if err := SideUpdateExternalProvider(p, []byte{byte(i)}); err != nil {
			t.Error(err)
			break
		}
	}
	<-done
}

type pausedSource struct {
	*snapshotSource
	started, resume chan struct{}
}

func (s *pausedSource) Proxies() []C.Proxy {
	version := s.Version()
	if version == 0 {
		close(s.started)
		<-s.resume
	}
	return s.rows[version]
}

type offlineMember struct{ *snapshotMember }

func (*offlineMember) AliveForTestUrl(string) bool { return false }

func TestFallbackSameNameDuringRefresh(t *testing.T) {
	first := &snapshotMember{name: "one"}
	old := &offlineMember{&snapshotMember{name: "two"}}
	fresh := &snapshotMember{name: "two"}
	source := &pausedSource{
		snapshotSource: &snapshotSource{rows: [][]C.Proxy{{first, old}, {first, fresh}}},
		started:        make(chan struct{}), resume: make(chan struct{}),
	}
	f, err := G.NewFallback(G.GroupCommonOption{Name: "backup"}, G.FallbackOption{}, first, []P.ProxyProvider{source})
	if err != nil {
		t.Fatal(err)
	}
	f.ForceSet(old.Name())
	done := make(chan struct{})
	go func() { defer close(done); f.Unwrap(nil, false) }()
	<-source.started
	source.version.Store(1)
	f.ForceSet(fresh.Name())
	close(source.resume)
	<-done
	if f.Unwrap(nil, false) != fresh {
		t.Fatal("old member list cleared the replacement selection")
	}
	raw, err := json.Marshal(f)
	if err != nil {
		t.Fatal(err)
	}
	var state struct{ Fixed string }
	if err := json.Unmarshal(raw, &state); err != nil || state.Fixed != fresh.Name() {
		t.Fatal("replacement selection missing from readback", err)
	}
}

// Fill the worker pool so publication occurs before the extra URL is queued.
// No request leaves this fixture.
type checkingMember struct {
	*snapshotMember
	entered, release chan struct{}
	calls            atomic.Int32
}

func (p *checkingMember) URLTest(context.Context, string, utils.IntRanges[uint16]) (uint16, error) {
	if p.calls.Add(1) == 1 {
		close(p.entered)
	}
	<-p.release
	return p.delay, nil
}

func TestGroupSelectionCheckBatch(t *testing.T) {
	member := &checkingMember{snapshotMember: &snapshotMember{name: "test", delay: 10}, entered: make(chan struct{}), release: make(chan struct{})}
	proxies := make([]C.Proxy, 11)
	for i := range proxies {
		proxies[i] = member
	}
	hc := provider.NewHealthCheck(proxies, "https://default.invalid", 0, 0, true, nil)
	p, err := provider.NewProxySetProvider("batch", 0, nil, func([]byte) ([]C.Proxy, error) { return nil, nil }, &stubVehicle{}, hc)
	if err != nil {
		t.Fatal(err)
	}
	defer p.Close()
	p.RegisterHealthCheckTask("https://extra.invalid", nil, "", 0)
	done := make(chan struct{})
	go func() { defer close(done); p.HealthCheck() }()
	<-member.entered
	err = SideUpdateExternalProvider(p, []byte{1})
	close(member.release)
	<-done
	if err != nil {
		t.Fatal(err)
	}
	if got := int(member.calls.Load()); got != 2*len(proxies) {
		t.Fatalf("checked %d of %d entries before mixing batches", got, 2*len(proxies))
	}
}
