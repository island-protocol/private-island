//go:build go1.21

// Package todaytests runs the tests that private island has for its Go, as they
// are, against the Kelp library: this file has the names they use.
package todaytests

import (
	"bytes"
	"errors"
	"net"
	"strconv"
	"strings"

	"golang.zx2c4.com/wireguard/apple/parts"
	"golang.zx2c4.com/wireguard/apple/tunnel"
	"golang.zx2c4.com/wireguard/tun"
)

// The filter.

type edgeFilter struct{ tun.Device }

func (f edgeFilter) Write(buffer []byte, offset int) (int, error) {
	return tunnel.Guard(f.Device).Write(buffer, offset)
}

func setEdge(text string) bool { return tunnel.SetEdge(text) }

func parseEdge(text string) (uint64, bool) {
	defer setEdge("")
	address, port := parts.Edge(text)
	return uint64(address)<<16 | uint64(port), setEdge(text)
}

func use(rule uint64) {
	text := ""
	if rule != 0 {
		text = net.IPv4(byte(rule>>40), byte(rule>>32), byte(rule>>24), byte(rule>>16)).String() + ":" + strconv.Itoa(int(rule&0xffff))
	}
	if !setEdge(text) {
		panic("the library does not take " + text)
	}
}

func edgeDrops(packet []byte, rule uint64) bool {
	use(rule)
	defer setEdge("")
	l := &line{}
	if _, err := tunnel.Guard(l).Write(packet, 0); err != nil {
		panic(err)
	}
	return l.written == 0
}

func outgoingDrops(packet []byte, rule uint64) bool {
	use(rule)
	defer setEdge("")
	_, err := tunnel.Guard(&line{coming: packet}).Read(make([]byte, 2000), 0)
	return err != nil
}

// line gives one packet and counts those written to it.
type line struct {
	tun.Device
	coming  []byte
	written int
}

func (l *line) Read(buffer []byte, offset int) (int, error) {
	if l.coming == nil {
		return 0, errors.New("the end")
	}
	n := copy(buffer[offset:], l.coming)
	l.coming = nil
	return n, nil
}

func (l *line) Write(buffer []byte, offset int) (int, error) {
	l.written++
	return len(buffer) - offset, nil
}

// The resolver.

func number(address [4]byte) int64 {
	return int64(address[0])<<24 | int64(address[1])<<16 | int64(address[2])<<8 | int64(address[3])
}

func dnsQuery(packet []byte, resolver [4]byte) (client [4]byte, port uint16, query []byte, ok bool) {
	c, p, text := parts.Question(packet, number(resolver))
	return [4]byte{byte(c >> 24), byte(c >> 16), byte(c >> 8), byte(c)}, uint16(p), text, len(text) > 0
}

func dnsAnswer(resolver, client [4]byte, port uint16, answer []byte) []byte {
	return parts.Reply(number(resolver), number(client), int64(port), answer)
}

type dnsRoute struct {
	resolver string
	servers  []string
}

func parseDNS(resolver, servers string) (*dnsRoute, bool) {
	if !tunnel.SetDns(resolver, servers) {
		return nil, false
	}
	tunnel.SetDns("", "")
	if read, ok := parts.Servers(resolver, servers); ok && read != "" {
		return &dnsRoute{resolver, strings.Fields(read)}, true
	}
	return nil, true
}

var dnsDiverted route

type route struct{ now *dnsRoute }

func (r *route) Store(to *dnsRoute) { r.now = to }

func setDNS(resolver, servers string) bool {
	route, ok := parseDNS(resolver, servers)
	if ok {
		dnsDiverted.Store(route)
	}
	return ok
}

// both reads the one packet and writes to the other device.
type both struct {
	line
	to tun.Device
}

func (b *both) Write(buffer []byte, offset int) (int, error) { return b.to.Write(buffer, offset) }

func divertDNS(packet []byte, device tun.Device) bool {
	set := dnsDiverted.now
	if set == nil {
		return false
	}
	_, port, _ := net.SplitHostPort(set.servers[0])
	n, _ := strconv.ParseUint(port, 10, 16)
	resolver := [4]byte(net.ParseIP(set.resolver).To4())
	buffer := make([]byte, 2000)
	got, err := parts.Guard(number(resolver), uint16(n), &both{line{coming: packet}, device}).Read(buffer, 0)
	if err == nil && !bytes.Equal(buffer[:got], packet) {
		panic("another packet")
	}
	return err != nil
}

// How the tests check a checksum is theirs.

func checksum(sum uint32, data []byte) uint32 {
	for i, b := range data {
		sum += uint32(b) << (8 * uint(1-i%2))
	}
	return sum
}

func folded(sum uint32) uint16 {
	for sum>>16 != 0 {
		sum = sum&0xffff + sum>>16
	}
	return ^uint16(sum)
}
