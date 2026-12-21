package main

import (
	"bufio"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

// No arbitrary sleeps. The second connection cannot be dispatched until
// the first one has been accepted by this listener's single accept loop.
func checkAcceptedPolicy(t *testing.T) {
	origin := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { w.WriteHeader(204) }))
	defer origin.Close()
	defer installFixture(t, "")
	for _, key := range []string{"port", "socks-port", "mixed-port"} {
		t.Run(key, func(t *testing.T) {
			ln, port := loopbackSocket(t)
			addr := ln.Addr().String()
			ln.Close()
			doc := fmt.Sprintf("%s: %d\nrules: ['MATCH,DIRECT']\n", key, port)
			installFixture(t, doc+"authentication: ['fixture:local']\n")
			dial := func() net.Conn {
				t.Helper()
				c, err := net.DialTimeout("tcp", addr, 3*time.Second)
				if err != nil {
					t.Fatal(err)
				}
				t.Cleanup(func() { c.Close() })
				c.SetDeadline(time.Now().Add(8 * time.Second))
				return c
			}
			check := func(c net.Conn, auth bool) {
				t.Helper()
				defer c.Close()
				if key == "port" {
					req, _ := http.NewRequest("GET", origin.URL, nil)
					req.Close = true
					if err := req.WriteProxy(c); err != nil {
						t.Fatal(err)
					}
					resp, err := http.ReadResponse(bufio.NewReader(c), req)
					if err != nil {
						t.Fatal(err)
					}
					resp.Body.Close()
					if auth && resp.StatusCode != 407 || !auth && resp.StatusCode != 204 {
						t.Fatalf("HTTP status %d, expected auth %t", resp.StatusCode, auth)
					}
					return
				}
				if _, err := c.Write([]byte{5, 2, 0, 2}); err != nil {
					t.Fatal(err)
				}
				var method [2]byte
				if _, err := io.ReadFull(c, method[:]); err != nil {
					t.Fatal(err)
				}
				if method[0] != 5 || auth && method[1] != 2 || !auth && method[1] != 0 {
					t.Fatal("SOCKS used a different generation")
				}
			}
			pending := dial()
			check(dial(), true)
			installFixture(t, doc)
			check(pending, true)
			check(dial(), false)
		})
	}
}
