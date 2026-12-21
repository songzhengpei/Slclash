package providerbridge

import (
	"encoding/json"
	"testing"

	C "github.com/metacubex/mihomo/constant"
)

// go test -race ./providerbridge -run TestRuleSnapshotDuringRefresh
func TestRuleSnapshotDuringRefresh(t *testing.T) {
	p := newTestRuleProvider(t, nil)
	defer p.Close()
	const a = "a.invalid\n"
	const both = "a.invalid\nb.invalid\n"
	update := func(payload string) {
		t.Helper()
		if _, _, err := p.SideUpdate([]byte(payload)); err != nil {
			t.Fatal(err)
		}
	}
	update(a)
	started, done := make(chan struct{}), make(chan struct{})
	go func() {
		defer close(done)
		<-started
		for i := 0; i < 256; i++ {
			if n := p.Count(); n != 1 && n != 2 {
				t.Errorf("partial count: %d", n)
				return
			}
			if p.Strategy() == nil || !p.Match(&C.Metadata{Host: "a.invalid"}, C.RuleMatchHelper{}) {
				t.Error("missing common rule")
				return
			}
			if _, err := json.Marshal(p); err != nil {
				t.Error(err)
				return
			}
		}
	}()
	close(started)
	for i := 0; i < 128; i++ {
		update(both)
		update(a)
	}
	<-done
}
