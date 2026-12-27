//go:build android && cgo

package platform

import (
	"math"
	"sync"
	"syscall"
	"time"
)

const fdPressureWindow = 10 * time.Millisecond

var (
	nullFd = -1

	fdCeilingOnce  sync.Once
	fdCeilingValue int

	fdProbeMu      sync.Mutex
	fdProbeAt      time.Time
	fdProbeBlocked bool
)

func init() {
	fd, err := syscall.Open("/dev/null", syscall.O_WRONLY, 0644)
	if err != nil {
		return
	}
	nullFd = fd
}

func fdCeiling() int {
	fdCeilingOnce.Do(func() {
		var limit syscall.Rlimit
		if err := syscall.Getrlimit(syscall.RLIMIT_NOFILE, &limit); err != nil || limit.Cur == 0 {
			fdCeilingValue = 1024 / 4 * 3
			return
		}
		cur := limit.Cur
		if cur > uint64(math.MaxInt) {
			cur = uint64(math.MaxInt)
		}
		ceiling := int(cur) / 4 * 3
		if ceiling <= 0 {
			ceiling = 1
		}
		fdCeilingValue = ceiling
	})
	return fdCeilingValue
}

func ShouldBlockConnection() bool {
	if nullFd < 0 {
		return false
	}
	fdProbeMu.Lock()
	defer fdProbeMu.Unlock()

	now := time.Now()
	if !fdProbeAt.IsZero() && now.Sub(fdProbeAt) < fdPressureWindow {
		return fdProbeBlocked
	}

	blocked := probeFdPressure()
	fdProbeAt = now
	fdProbeBlocked = blocked
	return blocked
}

func probeFdPressure() bool {
	fd, err := syscall.Dup(nullFd)
	if err != nil {
		return true
	}
	_ = syscall.Close(fd)
	return fd > fdCeiling()
}
