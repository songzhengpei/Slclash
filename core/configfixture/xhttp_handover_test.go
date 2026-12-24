package configfixture

import (
	"testing"

	"github.com/metacubex/http"
	"github.com/metacubex/mihomo/component/dialer"
	"github.com/metacubex/mihomo/transport/xhttp"
)

type observedTransport struct {
	http.RoundTripper
	closed int
}

func (t *observedTransport) Close() error { t.closed++; return nil }

func TestXHTTPHandoverDrainsOldLeases(t *testing.T) {
	var pool []*observedTransport
	manager, err := xhttp.NewReuseManager(&xhttp.ReuseConfig{MaxConnections: "1"}, func() http.RoundTripper {
		tr := new(observedTransport)
		pool = append(pool, tr)
		return tr
	})
	if err != nil {
		t.Fatal(err)
	}
	defer manager.Close()
	acquire := func() *xhttp.ReuseTransport { return manager.GetTransport().(*xhttp.ReuseTransport) }
	first, second := acquire(), acquire()
	for i := 1; i <= 3; i++ {
		dialer.AdvanceNetworkGeneration()
		next := acquire()
		if len(pool) != i+1 || pool[0].closed != 0 {
			t.Fatal("old path reused or live stream interrupted")
		}
		if i > 1 && pool[i-1].closed != 1 {
			t.Fatal("idle transport not retired exactly once")
		}
		next.Close()
	}
	first.Close()
	if pool[0].closed != 0 {
		t.Fatal("second lease still active")
	}
	second.Close()
	if pool[0].closed != 1 {
		t.Fatal("old transport not closed after last lease")
	}
	acquire().Close()
	if len(pool) != 4 || pool[3].closed != 0 {
		t.Fatal("fresh pool not reused")
	}
}
