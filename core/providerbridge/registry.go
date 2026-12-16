package providerbridge

import (
	"crypto/rand"
	"encoding/hex"
	"errors"
	"sync"

	cp "github.com/metacubex/mihomo/constant/provider"
)

// Target comes from the card that initiated a mutation. Never derive the
// generation from the current name when processing a queued request.
type Target struct {
	Name       string `json:"providerName"`
	Type       string `json:"type"`
	Generation string `json:"generation"`
}

var (
	errMissing   = errors.New("external provider is not exist")
	errAmbiguous = errors.New("ambiguous external provider name: both Proxy and Rule exist")
	errBusy      = errors.New("external provider update already in progress")
	errStale     = errors.New("external provider changed during update")
	errUnguarded = errors.New("external provider does not support guarded updates")
)

// Sources is a view of Mihomo's current maps, valid only under the application
// lock. Keep the two namespaces distinct even though legacy IPC sends just a name.
type Sources struct {
	Proxies map[string]cp.ProxyProvider
	Rules   map[string]cp.RuleProvider
}

func external(p cp.Provider) bool {
	return p != nil && p.VehicleType() != cp.Compatible
}

func (s Sources) All() []cp.Provider {
	all := make([]cp.Provider, 0, len(s.Proxies)+len(s.Rules))
	for _, p := range s.Proxies {
		if external(p) {
			all = append(all, p)
		}
	}
	for _, p := range s.Rules {
		if external(p) {
			all = append(all, p)
		}
	}
	return all
}

func (s Sources) Resolve(name string) (cp.Provider, error) {
	proxy, rule := s.Proxies[name], s.Rules[name]
	if external(proxy) {
		if external(rule) {
			return nil, errAmbiguous
		}
		return proxy, nil
	}
	if external(rule) {
		return rule, nil
	}
	return nil, errMissing
}

type Registry struct {
	lock       sync.Locker
	current    func() Sources
	invalidate func()
	active     bool
	generation string
	updating   map[cp.Provider]bool
}

func NewRegistry(lock sync.Locker, current func() Sources, invalidate func()) *Registry {
	return &Registry{lock: lock, current: current, invalidate: invalidate, updating: make(map[cp.Provider]bool)}
}

// AdvanceLocked follows actual kernel replacements, including compensation or
// a replacement whose listener verification subsequently fails.
func (r *Registry) AdvanceLocked(active bool) {
	r.active = active
	r.generation = ""
	if active {
		// Never reuse an identifier across a process restart. If randomness
		// is unavailable the list remains readable but no writes are accepted.
		var id [16]byte
		if _, err := rand.Read(id[:]); err == nil {
			r.generation = hex.EncodeToString(id[:])
		}
	}
}

func (r *Registry) GenerationLocked() string {
	return r.generation
}

func (r *Registry) SourcesLocked() Sources {
	if !r.active {
		return Sources{}
	}
	return r.current()
}

func (r *Registry) writableLocked(target Target) (cp.Provider, error) {
	if target.Generation == "" || target.Generation != r.generation {
		return nil, errStale
	}
	p, err := r.SourcesLocked().Resolve(target.Name)
	if err != nil {
		return nil, err
	}
	if target.Type != p.Type().String() || p.Name() != target.Name {
		return nil, errStale
	}
	if r.updating[p] {
		return nil, errBusy
	}
	return p, nil
}

func (r *Registry) SideLoad(target Target, data []byte) error {
	r.lock.Lock()
	defer r.lock.Unlock()
	p, err := r.writableLocked(target)
	if err != nil {
		return err
	}
	if err := SideUpdateExternalProvider(p, data); err != nil {
		return err
	}
	r.invalidate()
	return nil
}

// Mihomo's ordinary Update writes before it returns. Never fall back to it for
// file or HTTP providers if the guarded Fetcher patch is missing.
type guardedUpdater interface {
	UpdateGuarded(commit func(apply func() error) error) error
}

func (r *Registry) Update(target Target) (err error) {
	r.lock.Lock()
	p, err := r.writableLocked(target)
	if err != nil {
		r.lock.Unlock()
		return err
	}
	if p.VehicleType() == cp.Inline {
		defer r.lock.Unlock()
		if err := p.Update(); err != nil {
			return err
		}
		r.invalidate()
		return nil
	}
	updater, ok := p.(guardedUpdater)
	if !ok {
		r.lock.Unlock()
		return errUnguarded
	}
	r.updating[p] = true
	r.lock.Unlock()

	currentLocked := func() bool {
		now, lookupErr := r.SourcesLocked().Resolve(target.Name)
		return lookupErr == nil && target.Generation == r.generation && now == p && now.Type().String() == target.Type
	}
	defer func() {
		r.lock.Lock()
		defer r.lock.Unlock()
		delete(r.updating, p)
		if err == nil && !currentLocked() {
			err = errStale
		}
	}()

	// Fetch remotely without blocking setup or reads. The synchronous callback
	// guards the first side effect through the last cache change.
	committed := false
	err = updater.UpdateGuarded(func(apply func() error) error {
		r.lock.Lock()
		defer r.lock.Unlock()
		if !currentLocked() {
			return errStale
		}
		if err := apply(); err != nil {
			return err
		}
		r.invalidate()
		committed = true
		return nil
	})
	if err == nil && !committed {
		return errUnguarded
	}
	return err
}
