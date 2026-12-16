package main

import (
	"context"
	"crypto/x509"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"
	"time"
)

func TestMediaTLSRedirects(t *testing.T) {
	var plaintext, secure atomic.Int32
	plain := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		plaintext.Add(1)
		_, _ = io.WriteString(w, "loc=CN")
	}))
	defer plain.Close()
	server := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		secure.Add(1)
		switch r.URL.Path {
		case "/ok":
			http.Redirect(w, r, "/trace", 302)
		case "/trace":
			_, _ = io.WriteString(w, "loc=JP")
		case "/partial", "/forbidden", "/unavailable":
			status := map[string]int{"/partial": 206, "/forbidden": 403, "/unavailable": 503}
			w.WriteHeader(status[r.URL.Path])
			_, _ = io.WriteString(w, "loc=JP\n\"countryCode\":\"CN\"")
		default:
			location := plain.URL + "/?private"
			if r.URL.Path == "/loop" {
				location = "/loop"
			}
			w.Header().Set("Location", location)
			w.WriteHeader(302)
			_, _ = io.WriteString(w, "loc=CN")
		}
	}))
	defer server.Close()

	ctx := context.Background()
	client, closeClient := newMediaCheckClient(ctx, nil, 5*time.Second)
	defer closeClient()
	transport := client.Transport.(*http.Transport)
	// Substitute the local dialer only. The TLS and redirect checks belong
	// to the production media client.
	transport.DialContext = (&net.Dialer{}).DialContext
	if _, err := mediaGetLimited(ctx, client, server.URL+"/trace", 32); err == nil || secure.Load() != 0 {
		t.Fatal("accepted untrusted probe certificate")
	}

	trusted, closeTrusted := newMediaCheckClient(ctx, nil, 5*time.Second)
	defer closeTrusted()
	trustedTransport := trusted.Transport.(*http.Transport)
	trustedTransport.DialContext = (&net.Dialer{}).DialContext
	roots := x509.NewCertPool()
	roots.AddCert(server.Certificate())
	trustedTransport.TLSClientConfig.RootCAs = roots

	if body, err := mediaGetLimited(ctx, trusted, server.URL+"/ok", 32); body != "loc=JP" || err != nil {
		t.Fatal("trusted redirect failed", body, err)
	}
	for _, test := range []struct {
		path string
		want string
		hits int32
	}{{"/partial", "http 206", 1}, {"/forbidden", "http 403", 1}, {"/unavailable", "http 503", 2}} {
		before := secure.Load()
		body, err := mediaGetLimitedWithRetry(ctx, trusted, server.URL+test.path, 64, 3*time.Second, 2)
		if body != "" || err == nil || err.Error() != test.want || secure.Load()-before != test.hits {
			t.Fatalf("%s returned evidence or changed retries: %q, %v, hits=%d", test.path, body, err, secure.Load()-before)
		}
	}
	for _, test := range []struct {
		path string
		hits int32
	}{{"/downgrade", 1}, {"/loop", 3}} {
		before := secure.Load()
		body, err := mediaGetLimited(ctx, trusted, server.URL+test.path, 32)
		if body != "" || err == nil || err.Error() != "media redirect rejected (http 302)" {
			t.Fatal("refused redirect leaked evidence or target", body, err)
		}
		if plaintext.Load() != 0 || secure.Load()-before != test.hits {
			t.Fatal("unexpected redirect target or request count")
		}
	}
}
