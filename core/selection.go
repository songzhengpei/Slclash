package main

import (
	"encoding/json"

	"github.com/metacubex/mihomo/adapter/outboundgroup"
	"github.com/metacubex/mihomo/component/profile/cachefile"
	"github.com/metacubex/mihomo/tunnel"
)

// Protected by runLock. Equal document digests do not imply the same runtime.
// Order is process-wide: a read can fence out a dispatched but still queued write.
var selectionEpoch, selectionOrder uint64
var selectionIDs map[string]string
var selectionTemporaryOnly = true

func advanceSelectionEpoch() {
	selectionEpoch++
	selectionIDs = make(map[string]string)
}

type selectionRequest struct {
	Group, ID, Digest string
	Choice            *string
	Epoch, Order      uint64
	Write             bool
	Temporary         bool
}

type selectionReply struct {
	Stage       string `json:"stage"`
	Selection   string `json:"selection"`
	OperationID string `json:"operationId"`
	Epoch       uint64 `json:"epoch"`
	Message     string `json:"message"`
}

func handleSelection(data string) string {
	var req selectionRequest
	reply := selectionReply{Stage: "unknown"}
	if json.Unmarshal([]byte(data), &req) == nil {
		runLock.Lock()
		defer runLock.Unlock()
		reply = selectionLocked(req)
	}
	raw, _ := json.Marshal(reply)
	return string(raw)
}

func selectionLocked(req selectionRequest) selectionReply {
	reply := selectionReply{Stage: "unknown", Epoch: selectionEpoch}
	if req.Group == "" || req.ID == "" || req.Order <= selectionOrder || req.Choice == nil ||
		(selectionTemporaryOnly && !req.Temporary) ||
		activeConfigSHA == "" || activeConfigSHA != req.Digest || currentConfig == nil ||
		(req.Write || req.Epoch != 0) && (req.Epoch == 0 || req.Epoch != selectionEpoch) {
		return reply
	}
	selectionOrder = req.Order
	group := tunnel.Proxies()[req.Group]
	if group == nil {
		return selectionReply{Stage: "rejected", Epoch: selectionEpoch, Message: "Group not found"}
	}
	selectable, ok := group.Adapter().(outboundgroup.SelectAble)
	if !ok {
		return selectionReply{Stage: "rejected", Epoch: selectionEpoch, Message: "Group is not selectable"}
	}
	if req.Write {
		var err error
		if *req.Choice == "" {
			err = applyUnfix(selectable, group.Type())
		} else {
			err = selectable.Set(*req.Choice)
		}
		if err != nil {
			return selectionReply{Stage: "rejected", Epoch: selectionEpoch, Message: err.Error()}
		}
		selectionIDs[req.Group] = req.ID
		if !req.Temporary {
			cachefile.Cache().SetSelected(req.Group, *req.Choice)
		}
		invalidateProxiesCacheLocked()
	}
	reply.OperationID = selectionIDs[req.Group]
	switch adapter := group.Adapter().(type) {
	case *outboundgroup.Selector:
		reply.Selection = adapter.Now()
	case *outboundgroup.Fallback, *outboundgroup.URLTest:
		var value struct{ Fixed *string }
		raw, err := adapter.MarshalJSON()
		if err != nil || json.Unmarshal(raw, &value) != nil || value.Fixed == nil {
			return reply
		}
		reply.Selection = *value.Fixed
	default:
		return reply
	}
	if !req.Write {
		reply.Stage = "observed"
	} else if reply.Selection == *req.Choice {
		reply.Stage = "selected"
	}
	return reply
}
