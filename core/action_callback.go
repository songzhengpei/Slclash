package main

import (
	"sync"
	"time"
)

// A last resort for unowned requests after Android's transport deadline.
// A settings ticket belongs to the process, not the waiting Flutter engine.
const actionCallbackLimit = 190 * time.Second

func dispatchNativeAction(action *Action, invoke func(string), release func(), limit time.Duration, dispatch func(*Action, ActionResult)) {
	// Unknown methods default to synchronous, with no expiration. Both
	// SettingsGate and CoreListeners can hold a native lifecycle lock until
	// the actual handler finishes, even if the Dart caller has gone away.
	async := false
	var expiry time.Duration
	switch action.Method {
	case changeProxyMethod, unfixProxyMethod, updateGeoDataMethod, deleteFile:
		// Asynchronous mutations return before their worker completes.
		// changeProxy and unfixProxy also transfer ownership of runLock.
		async = true
	case asyncTestDelayMethod, getCountryCodeMethod, getMemoryMethod:
		// Only asynchronous reads without a native owner may expire.
		async = true
		expiry = limit
	}
	result := ActionResult{
		Id: action.Id, Method: action.Method,
		callback: newActionCallback(invoke, release, expiry),
	}
	if !async {
		// Only after the handler returns is it safe to complete a ticket
		// whose response was lost. A real callback wins via sync.Once.
		defer result.callback(ActionResult{
			Id: action.Id, Method: action.Method, Code: -1,
			Message: "unconfirmed: handler returned without a result",
		})
	}
	dispatch(action, result)
}

// Every copy of an ActionResult shares a single owner. The method is supplied
// by the caller, so even a request named "message" must release its own ref.
func newActionCallback(invoke func(string), release func(), limit time.Duration) func(ActionResult) {
	var once sync.Once
	var timer *time.Timer
	if limit > 0 {
		timer = time.AfterFunc(limit, func() { once.Do(release) })
	}
	return func(result ActionResult) {
		once.Do(func() {
			if timer != nil {
				timer.Stop()
			}
			defer release()
			data, err := result.Json()
			if err != nil {
				// Never manufacture a confirmed empty string for a command.
				data, _ = (ActionResult{
					Id: result.Id, Method: result.Method, Code: -1,
					Message: "unconfirmed: result encoding failed",
				}).Json()
			}
			invoke(string(data))
		})
	}
}

// The listener is borrowed under eventListenerLock. Its owner only releases
// it on replacement or unsubscribe. A bad event must not silence the next.
func sendEventResult(result ActionResult, invoke func(string)) {
	if data, err := result.Json(); err == nil {
		invoke(string(data))
	}
}
