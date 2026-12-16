package main

import (
	"encoding/json"
	"net"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	P "github.com/metacubex/mihomo/constant/provider"
)

// Hold the HTTP proxy handshake indefinitely. Count actual socket closure,
// not just a cancelled request future. Never forward any external traffic.
func hungMediaProxy(t *testing.T) (chan struct{}, chan error) {
	t.Helper()
	entered := make(chan struct{}, 64)
	stopped := make(chan error, 64)
	s := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != "CONNECT" {
			t.Errorf("unexpected %s", r.Method)
			return
		}
		c, br, err := w.(http.Hijacker).Hijack()
		if err != nil {
			t.Error(err)
			return
		}
		defer c.Close()
		_ = c.SetReadDeadline(time.Now().Add(8 * time.Second))
		entered <- struct{}{}
		_, err = br.ReadByte()
		stopped <- err
	}))
	t.Cleanup(s.Close)
	live := localMediaProvider(t, s.Listener.Addr().(*net.TCPAddr).Port)
	installMediaFixture(t, nil, map[string]P.ProxyProvider{"live": live})
	return entered, stopped
}

func awaitMedia[T any](t *testing.T, events <-chan T) T {
	t.Helper()
	select {
	case v := <-events:
		return v
	case <-time.After(2 * time.Second):
		t.Fatal("media cancellation deadline")
	}
	var zero T
	return zero
}

func requireMediaDrain(t *testing.T, id, op string, want bool) {
	t.Helper()
	raw := mediaRequest(MediaCheckParams{BatchOp: op, BatchID: id})
	var reply struct {
		BatchID string
		Drained *bool
	}
	if json.Unmarshal([]byte(raw), &reply) != nil || reply.BatchID != id || reply.Drained == nil || *reply.Drained != want {
		t.Fatalf("%s: expected drained=%t, got %s", op, want, raw)
	}
}

func TestMediaBatchCancelDrainsSockets(t *testing.T) {
	for _, tt := range []struct {
		mode, op    string
		connections int
	}{
		{"health", "cancel", 3}, {"gpt", "close", 1}, {"youtube", "expire", 1},
	} {
		t.Run(tt.mode, func(t *testing.T) {
			entered, stopped := hungMediaProxy(t)
			id := openMediaFixture(t, "A", "", "N")
			response := make(chan string, 1)
			go func() {
				response <- mediaRequest(MediaCheckParams{BatchID: id, BatchOp: "check", ProxyName: "N", Mode: tt.mode})
			}()
			for i := 0; i < tt.connections; i++ {
				awaitMedia(t, entered)
			}
			if tt.op == "expire" {
				b := lookupMediaBatch(id)
				b.idle.Reset(5 * time.Millisecond)
				awaitMedia(t, b.drained)
			} else {
				requireMediaDrain(t, id, tt.op, true)
			}
			for i := 0; i < tt.connections; i++ {
				err := awaitMedia(t, stopped)
				if timeout, ok := err.(net.Error); err == nil || ok && timeout.Timeout() {
					t.Fatalf("connection not closed: %v", err)
				}
			}
			if got := awaitMedia(t, response); got != mediaUnavailable {
				t.Fatalf("cancelled sample: %s", got)
			}
			if raw := mediaProbe(id, "N"); raw != mediaUnavailable {
				t.Fatalf("late dispatch: %s", raw)
			}
			if tt.op == "cancel" {
				if got := mediaRequest(MediaCheckParams{BatchID: id, BatchOp: "verify"}); got != mediaBatchReply(id, nil) {
					t.Fatalf("cancel lost prior results: %s", got)
				}
				requireMediaDrain(t, id, "close", true)
			}
			requireMediaDrain(t, id, "close", false)
			if len(entered) != 0 || len(mediaWorkers) != 0 {
				t.Fatal("unexpected admission or leaked worker")
			}
		})
	}
}

func TestMediaBatchSharedLimit(t *testing.T) {
	entered, stopped := hungMediaProxy(t)
	a := openMediaFixture(t, "A", "", "N")
	b := openMediaFixture(t, "A", "", "N")
	results := make(chan string, mediaWorkerLimit)
	for i := 0; i < mediaWorkerLimit; i++ {
		go func() {
			results <- mediaRequest(MediaCheckParams{BatchID: a, BatchOp: "check", ProxyName: "N", Mode: "youtube"})
		}()
	}
	for i := 0; i < mediaWorkerLimit; i++ {
		awaitMedia(t, entered)
	}
	for _, p := range []MediaCheckParams{
		{BatchOp: "check", BatchID: b, ProxyName: "N", Mode: "health"},
		{ProxyName: "N", Mode: "health"},
	} {
		var reply MediaCheckResult
		raw := mediaRequest(p)
		if json.Unmarshal([]byte(raw), &reply) != nil || reply.Error != "probeBusy" || reply.BatchID != p.BatchID || reply.Name != "N" {
			t.Fatalf("overflow counted as a sample: %s", raw)
		}
	}
	requireMediaDrain(t, a, "close", true)
	for i := 0; i < mediaWorkerLimit; i++ {
		if awaitMedia(t, results) != mediaUnavailable {
			t.Fatal("cancelled sample")
		}
		awaitMedia(t, stopped)
	}
	if len(mediaWorkers) != 0 || len(entered) != 0 {
		t.Fatal("worker leakage or overflow")
	}
	requireMediaDrain(t, b, "close", true)
}
