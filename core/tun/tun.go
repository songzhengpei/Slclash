//go:build android && cgo

package tun

import "C"
import (
	"syscall"

	"github.com/metacubex/mihomo/listener/sing_tun"
	"github.com/metacubex/mihomo/log"
	"github.com/metacubex/mihomo/tunnel"
)

func Start(fd int, stack string, address, dns string) (listener *sing_tun.Listener, err error) {
	ownsFD := true
	defer func() {
		if err != nil && ownsFD {
			_ = syscall.Close(fd)
		}
	}()

	options, err := androidTunOptions(fd, stack, address, dns)
	if err != nil {
		log.Errorln("TUN:", err)
		return nil, err
	}

	listener, err = sing_tun.New(options, wrapPrivateDnsTunnel(tunnel.Tunnel, dns))

	if err != nil {
		log.Errorln("TUN:", err)
		return nil, err
	}

	ownsFD = false
	return listener, nil
}
