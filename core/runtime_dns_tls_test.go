package main

import (
	"context"
	"crypto/tls"
	"encoding/base64"
	"encoding/pem"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"net/http/httptest"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/metacubex/mihomo/component/resolver"
	"github.com/miekg/dns"
)

// Hold the upstream address and query fixed across a trust change. A cached
// answer or a connection from the trusted profile must not satisfy the next
// profile. The test certificate is only trusted by the opt-in fixtures.
func checkEncryptedDNS(t *testing.T) {
	var doh, dot, dohHello, dotHello atomic.Int32
	countHello := func(n *atomic.Int32) func(*tls.ClientHelloInfo) (*tls.Config, error) {
		return func(*tls.ClientHelloInfo) (*tls.Config, error) {
			n.Add(1)
			return nil, nil
		}
	}
	type pending struct {
		started, release chan struct{}
		once             sync.Once
	}
	var gate atomic.Pointer[pending]
	answer := func(q *dns.Msg) *dns.Msg {
		if len(q.Question) == 1 && q.Question[0].Name == "inflight.invalid." {
			if g := gate.Load(); g != nil {
				g.once.Do(func() { close(g.started) })
				<-g.release
			}
		}
		r := new(dns.Msg).SetReply(q)
		if len(q.Question) == 1 && q.Question[0].Qtype == dns.TypeA {
			r.Answer = []dns.RR{&dns.A{Hdr: dns.RR_Header{Name: q.Question[0].Name, Rrtype: dns.TypeA, Class: dns.ClassINET, Ttl: 300}, A: net.IPv4(192, 0, 2, 44)}}
		}
		return r
	}
	server := httptest.NewUnstartedServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		q := new(dns.Msg)
		raw, err := base64.RawURLEncoding.DecodeString(r.URL.Query().Get("dns"))
		if r.TLS == nil || r.URL.Path != "/dns-query" || r.Method != http.MethodGet || r.Header.Get("Accept") != "application/dns-message" || err != nil || q.Unpack(raw) != nil {
			t.Error("invalid DoH query")
			w.WriteHeader(http.StatusBadRequest)
			return
		}
		data, err := answer(q).Pack()
		if err != nil {
			t.Error(err)
			w.WriteHeader(http.StatusInternalServerError)
			return
		}
		doh.Add(1)
		w.Header().Set("Content-Type", "application/dns-message")
		_, _ = w.Write(data)
	}))
	server.Config.ErrorLog = log.New(io.Discard, "", 0)
	server.EnableHTTP2 = true
	server.TLS = &tls.Config{MinVersion: tls.VersionTLS12, GetConfigForClient: countHello(&dohHello)}
	server.StartTLS()
	defer server.Close()
	cert := pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: server.Certificate().Raw})
	listener, err := tls.Listen("tcp4", "127.0.0.1:0", &tls.Config{Certificates: server.TLS.Certificates, MinVersion: tls.VersionTLS12, GetConfigForClient: countHello(&dotHello)})
	if err != nil {
		t.Fatal(err)
	}
	tlsDNS := &dns.Server{Listener: listener, Handler: dns.HandlerFunc(func(w dns.ResponseWriter, q *dns.Msg) {
		dot.Add(1)
		_ = w.WriteMsg(answer(q))
	})}
	go func() { _ = tlsDNS.ActivateAndServe() }()
	defer tlsDNS.Shutdown()
	defer installFixture(t, "")
	for _, tc := range []struct {
		name, url    string
		count, hello *atomic.Int32
	}{
		{"DoH", server.URL + "/dns-query", &doh, &dohHello},
		{"DoT", "tls://" + listener.Addr().String(), &dot, &dotHello},
	} {
		t.Run(tc.name, func(t *testing.T) {
			apply := func(trust bool) resolver.Service {
				t.Helper()
				body := fmt.Sprintf("dns: {enable: true, use-hosts: false, use-system-hosts: false, default-nameserver: [127.0.0.1], nameserver: [%q]}\n", tc.url)
				if trust {
					body += fmt.Sprintf("tls: {custom-certifactes: [%q]}\n", string(cert))
				}
				installFixture(t, body)
				return resolver.CurrentDNS().DefaultService
			}
			query := func(t *testing.T, service resolver.Service, name string, trust bool) {
				t.Helper()
				start, hellos := tc.count.Load(), tc.hello.Load()
				ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
				r, err := service.ServeMsg(ctx, new(dns.Msg).SetQuestion(name, dns.TypeA))
				timedOut := ctx.Err() != nil
				cancel()
				if timedOut || tc.hello.Load() <= hellos {
					t.Fatal("timed out or never made a new TLS handshake")
				}
				delta := tc.count.Load() - start
				if !trust {
					if delta != 0 || (r != nil && len(r.Answer) != 0) {
						t.Fatal("untrusted resolver accepted a query or returned an answer")
					}
					return
				}
				if err != nil || r == nil || len(r.Answer) != 1 || delta < 1 {
					t.Fatalf("trusted resolver: queries=%d, err=%v", delta, err)
				}
				if a, ok := r.Answer[0].(*dns.A); !ok || a.A.String() != "192.0.2.44" {
					t.Fatal("unexpected DNS answer")
				}
			}
			for _, trust := range []bool{false, true, false, true} {
				query(t, apply(trust), "encrypted.invalid.", trust)
			}
			// An existing request can hold a service snapshot but delay the first
			// upstream dial until a different profile has already been installed.
			for _, trust := range []bool{false, true} {
				t.Run(fmt.Sprintf("retained-%t", trust), func(t *testing.T) {
					old := apply(trust)
					current := apply(!trust)
					query(t, old, "delayed.invalid.", trust)
					query(t, current, "delayed.invalid.", !trust)
				})
			}
			t.Run("in-flight", func(t *testing.T) {
				next := newDNSEndpoint(t, "192.0.2.77")
				old := apply(true)
				g := &pending{started: make(chan struct{}), release: make(chan struct{})}
				gate.Store(g)
				release := sync.OnceFunc(func() { gate.Store(nil); close(g.release) })
				defer release()
				ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
				defer cancel()
				done := make(chan bool, 1)
				go func() {
					r, err := old.ServeMsg(ctx, new(dns.Msg).SetQuestion("inflight.invalid.", dns.TypeA))
					ok := false
					if err == nil && r != nil && len(r.Answer) == 1 {
						if a, isA := r.Answer[0].(*dns.A); isA {
							ok = a.A.String() == "192.0.2.44"
						}
					}
					done <- ok
				}()
				select {
				case <-g.started:
				case <-ctx.Done():
					t.Fatal("old request did not reach the encrypted server")
				}
				installFixture(t, fmt.Sprintf("dns: {enable: true, use-hosts: false, use-system-hosts: false, default-nameserver: [127.0.0.1], nameserver: [%q]}\n", next.address))
				if serviceA(t, "inflight.invalid").A.String() != next.ip {
					t.Fatal("new resolver waited for or reused old request")
				}
				release()
				select {
				case ok := <-done:
					if !ok {
						t.Fatal("old caller lost its in-flight answer")
					}
				case <-ctx.Done():
					t.Fatal("old request did not complete")
				}
				if serviceA(t, "inflight.invalid").A.String() != next.ip || next.count.Load() != 1 {
					t.Fatal("late answer replaced the current cache")
				}
			})

		})
	}
}
