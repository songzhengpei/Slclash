package configfixture

// This test can also run as a named file from an unpatched official module.
// It uses only public APIs and no network or SlClash hooks.
import (
	"context"
	"net"
	"sync/atomic"
	"testing"
	"time"

	"github.com/metacubex/mihomo/dns"
	D "github.com/miekg/dns"
)

type switchingDNS struct {
	start, release chan struct{}
	calls          atomic.Int32
}

func (c *switchingDNS) Address() string  { return "local-test" }
func (c *switchingDNS) ResetConnection() {}
func (c *switchingDNS) ExchangeContext(ctx context.Context, query *D.Msg) (*D.Msg, error) {
	n := c.calls.Add(1)
	if n == 1 {
		close(c.start)
		select {
		case <-c.release:
		case <-ctx.Done():
			return nil, ctx.Err()
		}
	}
	msg := new(D.Msg).SetReply(query)
	msg.Answer = []D.RR{&D.A{Hdr: D.RR_Header{Name: query.Question[0].Name, Rrtype: D.TypeA, Class: D.ClassINET, Ttl: 300}, A: net.IPv4(192, 0, 2, byte(n))}}
	return msg, nil
}

func TestDNSResetRejectsLateCacheWrite(t *testing.T) {
	c := &switchingDNS{start: make(chan struct{}), release: make(chan struct{})}
	r := dns.NewResolverFromClient(c)
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	defer func() {
		select {
		case <-c.release:
		default:
			close(c.release)
		}
	}()
	lookup := func() string {
		res, err := r.ExchangeContext(ctx, new(D.Msg).SetQuestion("handover.invalid.", D.TypeA))
		if err != nil {
			return err.Error()
		}
		return res.Answer[0].(*D.A).A.String()
	}
	old := make(chan string, 1)
	go func() { old <- lookup() }()
	select {
	case <-c.start:
	case <-ctx.Done():
		t.Fatal("first query never started")
	}
	r.ClearCache()
	r.ResetConnection()
	if got := lookup(); got != "192.0.2.2" {
		t.Fatalf("new query joined stale lookup: %s", got)
	}
	close(c.release)
	if got := <-old; got != "192.0.2.1" {
		t.Fatalf("first query interrupted: %s", got)
	}
	if got := lookup(); got != "192.0.2.2" {
		t.Fatalf("late answer replaced current cache: %s", got)
	}
}
