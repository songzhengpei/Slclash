//go:build android && cgo

package main

//#include "bride.h"
import "C"
import (
	"unsafe"

	"github.com/metacubex/mihomo/component/resource"
)

func init() {
	resource.SetAutomaticPullObserver(func() int64 {
		return int64(C.provider_pull(0, -1))
	}, func(generation int64, success bool) {
		var outcome C.int
		if success {
			outcome = 1
		}
		C.provider_pull(C.longlong(generation), outcome)
	})
}

func bindHome(callback unsafe.Pointer, fd int, key string) bool {
	s := C.CString(key)
	defer C.free(unsafe.Pointer(s))
	return C.bind_home(callback, C.int(fd), s) != 0
}

func protect(callback unsafe.Pointer, fd int) bool {
	return C.protect(callback, C.int(fd)) != 0
}

func resolveProcess(callback unsafe.Pointer, protocol int, source, target string, uid int) string {
	s := C.CString(source)
	defer C.free(unsafe.Pointer(s))
	t := C.CString(target)
	defer C.free(unsafe.Pointer(t))
	res := C.resolve_process(callback, C.int(protocol), s, t, C.int(uid))
	return takeCString(res)
}

func invokeResult(callback unsafe.Pointer, data string) {
	s := C.CString(data)
	defer C.free(unsafe.Pointer(s))
	C.result(callback, s)
}

func releaseObject(callback unsafe.Pointer) {
	C.release_object(callback)
}

func takeCString(s *C.char) string {
	if s == nil {
		return ""
	}
	defer C.free_string(s)
	return C.GoString(s)
}
