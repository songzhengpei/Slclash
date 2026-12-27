//go:build android && cgo

package platform

/*
#cgo LDFLAGS: -ldl
#include <dlfcn.h>
#include <malloc.h>

#ifndef M_PURGE
#define M_PURGE (-101)
#endif

#ifndef M_PURGE_ALL
#define M_PURGE_ALL (-104)
#endif

static void purge_native_memory(void) {
	typedef int (*mallopt_fn)(int, int);
	mallopt_fn fn = (mallopt_fn)dlsym(RTLD_DEFAULT, "mallopt");
	if (fn == NULL) {
		return;
	}
	if (fn(M_PURGE_ALL, 0) == 0) {
		fn(M_PURGE, 0);
	}
}
*/
import "C"

func PurgeNativeMemory() {
	C.purge_native_memory()
}
