package tun

import (
	"reflect"
	"testing"

	"github.com/metacubex/mihomo/constant"
)

func TestAndroidTunOptions(t *testing.T) {
	for _, tc := range []struct {
		name    string
		address string
		dns     string
		hijack  []string
		v6      bool
	}{
		{"ipv4", "172.19.0.1/30", "0.0.0.0,172.19.0.2",
			[]string{"0.0.0.0:53", "172.19.0.2:53"}, false},
		{"dual", "172.19.0.1/30,fdfe:dcba:9876::1/126", "0.0.0.0,172.19.0.2,::,fdfe:dcba:9876::2",
			[]string{"0.0.0.0:53", "172.19.0.2:53", "[::]:53", "[fdfe:dcba:9876::2]:53"}, true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			options, err := androidTunOptions(57, "MiXeD", tc.address, tc.dns)
			if err != nil {
				t.Fatal(err)
			}
			if !options.Enable || options.FileDescriptor != 57 || options.MTU != 9000 ||
				options.Stack != constant.TunMixed || options.AutoRoute || options.AutoDetectInterface ||
				options.DNSMode != "" || !reflect.DeepEqual(options.DNSHijack, tc.hijack) {
				t.Fatalf("unexpected fd settings: %+v", options)
			}
			if len(options.Inet4Address) != 1 || options.Inet4Address[0].String() != "172.19.0.1/30" {
				t.Fatalf("unexpected IPv4 prefixes: %v", options.Inet4Address)
			}
			if tc.v6 {
				if len(options.Inet6Address) != 1 || options.Inet6Address[0].String() != "fdfe:dcba:9876::1/126" {
					t.Fatalf("unexpected IPv6 prefixes: %v", options.Inet6Address)
				}
			} else if len(options.Inet6Address) != 0 {
				t.Fatalf("unexpected IPv6 capture: %v", options.Inet6Address)
			}
		})
	}
}

func TestAndroidTunStackAndAddressValidation(t *testing.T) {
	for name, stack := range constant.StackTypeMapping {
		options, err := androidTunOptions(42, name, "172.19.0.1/30", "")
		if err != nil || options.Stack != stack {
			t.Fatalf("stack %q: got %v, %v", name, options.Stack, err)
		}
	}
	fallback, err := androidTunOptions(42, "unknown", "172.19.0.1/30", "")
	if err != nil || fallback.Stack != constant.TunSystem {
		t.Fatal("legacy stack fallback changed")
	}
	if _, err := androidTunOptions(42, "mixed", "172.19.0.1/30,::/129", ""); err == nil {
		t.Fatal("invalid IPv6 address must fail the entire setup")
	}
}
