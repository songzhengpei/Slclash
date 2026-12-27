//go:build !android || !cgo

package platform

func PurgeNativeMemory() {}
