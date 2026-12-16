package main

import (
	"encoding/json"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

func TestActionCallbackOwnership(t *testing.T) {
	for _, tt := range []struct {
		name   string
		method Method
		bad    bool
	}{
		{"success", getIsInitMethod, false},
		{"bad-payload", mediaCheckMethod, true},
		{"reserved-method", messageMethod, true},
	} {
		t.Run(tt.name, func(t *testing.T) {
			var calls, releases atomic.Int32
			var response string
			r := ActionResult{Id: "reply", Method: tt.method, Data: true}
			if tt.bad {
				r.Data = make(chan int)
			}
			r.callback = newActionCallback(func(data string) {
				if releases.Load() != 0 {
					t.Error("callback used after release")
				}
				if calls.Add(1) == 1 {
					response = data
				}
			}, func() { releases.Add(1) }, time.Minute)
			var wg sync.WaitGroup
			for i := 0; i < 32; i++ {
				wg.Add(1)
				go func(copy ActionResult) { defer wg.Done(); copy.callback(copy) }(r)
			}
			wg.Wait()
			if calls.Load() != 1 || releases.Load() != 1 {
				t.Fatalf("calls=%d releases=%d", calls.Load(), releases.Load())
			}
			var got ActionResult
			if json.Unmarshal([]byte(response), &got) != nil || got.Id != r.Id || got.Method != r.Method {
				t.Fatalf("invalid response %q", response)
			}
			if tt.bad {
				if got.Code != -1 || got.Data != nil || !strings.HasPrefix(got.Message, "unconfirmed:") {
					t.Fatalf("not unknown: %s", response)
				}
			} else if got.Code != 0 || got.Data != true {
				t.Fatalf("success: %s", response)
			}
		})
	}
}

func TestActionCallbackAbandonedAndEvents(t *testing.T) {
	released := make(chan struct{})
	callback := newActionCallback(func(string) { t.Error("late callback") }, func() { close(released) }, time.Millisecond)
	select {
	case <-released:
	case <-time.After(2 * time.Second):
		t.Fatal("orphaned callback")
	}
	callback(ActionResult{Data: true})
	events := 0
	emit := func(string) { events++ }
	for _, item := range []any{true, make(chan int), false} {
		sendEventResult(ActionResult{Method: messageMethod, Data: item}, emit)
	}
	if events != 2 {
		t.Fatalf("listener delivered %d events", events)
	}
}

func TestActionCallbackPreservesNativeOwners(t *testing.T) {
	for _, method := range []Method{
		"applyCandidate", "selectionCommit", setupConfigMethod, updateConfigMethod,
		shutdownMethod, initClashMethod, changeProxyMethod, unfixProxyMethod,
		startListenerMethod, stopListenerMethod, resetConnectionsMethod, closeConnectionsMethod,
		resetTrafficMethod, forceGcMethod, updateGeoDataMethod, deleteFile,
	} {
		t.Run(string(method), func(t *testing.T) {
			var releases atomic.Int32
			response := make(chan string, 2)
			var delayed ActionResult
			var async bool
			dispatchNativeAction(&Action{Id: "owner", Method: method},
				func(s string) { response <- s }, func() { releases.Add(1) }, time.Millisecond,
				func(_ *Action, result ActionResult) {
					switch method {
					case changeProxyMethod, unfixProxyMethod, updateGeoDataMethod, deleteFile:
						async = true
						delayed = result
						return
					}
					time.Sleep(5 * time.Millisecond)
					if releases.Load() != 0 || len(response) != 0 {
						t.Fatal("owner signalled before handler finished")
					}
					result.Data = "actual"
					result.callback(result)
				})
			if async {
				time.Sleep(5 * time.Millisecond)
				if releases.Load() != 0 || len(response) != 0 {
					t.Fatal("asynchronous write ended on dispatch return")
				}
				delayed.Data = "actual"
				delayed.callback(delayed)
			}
			if releases.Load() != 1 || len(response) != 1 {
				t.Fatalf("lost native completion: releases=%d replies=%d", releases.Load(), len(response))
			}
			var got ActionResult
			if err := json.Unmarshal([]byte(<-response), &got); err != nil || got.Method != method || got.Code != 0 || got.Data != "actual" {
				t.Fatalf("lost actual result: %v %v", got, err)
			}
		})
	}
}

func TestActionCallbackSynchronousFallback(t *testing.T) {
	var raw string
	var releases int
	dispatchNativeAction(&Action{Id: "ticket", Method: "applyCandidate"}, func(s string) { raw = s }, func() { releases++ }, time.Millisecond, func(_ *Action, _ ActionResult) {
		time.Sleep(5 * time.Millisecond)
		if releases != 0 || raw != "" {
			t.Fatal("early fallback")
		}
	})
	var got ActionResult
	if err := json.Unmarshal([]byte(raw), &got); err != nil || got.Code != -1 || got.Id != "ticket" || got.Method != "applyCandidate" || got.Data != nil || !strings.HasPrefix(got.Message, "unconfirmed:") || releases != 1 {
		t.Fatalf("bad fallback %q, releases=%d", raw, releases)
	}
}

func TestActionCallbackOnlyAbandonedAsyncReadsExpire(t *testing.T) {
	for _, method := range []Method{getMemoryMethod, getCountryCodeMethod, asyncTestDelayMethod} {
		released := make(chan struct{})
		var late ActionResult
		dispatchNativeAction(&Action{Method: method}, func(string) { t.Error("unexpected response") }, func() { close(released) }, time.Millisecond, func(_ *Action, result ActionResult) { late = result })
		select {
		case <-released:
		case <-time.After(2 * time.Second):
			t.Fatal("abandoned read leaked callback")
		}
		late.callback(late)
	}
}
