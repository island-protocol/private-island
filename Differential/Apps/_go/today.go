package today

import (
	"sync/atomic"

	"golang.zx2c4.com/wireguard/tun"
)

// What the comparison needs of today's Go, which is copied beside this file.

func Guard(device tun.Device) tun.Device { return edgeFilter{device} }

func SetEdge(text string) bool { return setEdge(text) }

func SetDNS(resolver, servers string) bool { return setDNS(resolver, servers) }

func Question(packet []byte, resolver [4]byte) ([4]byte, uint16, []byte, bool) {
	return dnsQuery(packet, resolver)
}

func Reply(resolver, client [4]byte, port uint16, answer []byte) []byte {
	return dnsAnswer(resolver, client, port, answer)
}

func Answer(server string, text []byte) []byte { return exchange([]string{server}, text) }

// Rule is what the filter is set to.
func Rule() uint64 { return atomic.LoadUint64(&edgeRule) }
