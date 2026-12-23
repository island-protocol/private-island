//go:build go1.24

// This compares the Kelp library of Island/Apps with the Go that the
// apps have today, packet by packet. build.sh puts it beside both.
package main

import (
	"bytes"
	"encoding/binary"
	"errors"
	"flag"
	"fmt"
	"math/rand/v2"
	"net"
	"runtime"
	"strings"
	"testing"
	"time"

	"golang.zx2c4.com/wireguard/apple/parts"
	"golang.zx2c4.com/wireguard/apple/today"
	"golang.zx2c4.com/wireguard/tun"
)

var (
	packets = flag.Int("packets", 300000, "how many random packets")
	seed    = flag.Uint64("seed", uint64(time.Now().UnixNano()), "what they are made from")
)

// line gives the packets it has, and keeps those it is given.
type line struct {
	tun.Device
	coming, gone [][]byte
}

var errEnd = errors.New("the end")

func (l *line) Read(buffer []byte, offset int) (int, error) {
	if len(l.coming) == 0 {
		return 0, errEnd
	}
	n := copy(buffer[offset:], l.coming[0])
	l.coming = l.coming[1:]
	return n, nil
}

func (l *line) Write(buffer []byte, offset int) (int, error) {
	l.gone = append(l.gone, bytes.Clone(buffer[offset:]))
	return len(buffer) - offset, nil
}

// arrives says what becomes of a packet on its way to the device.
func arrives(guard func(tun.Device) tun.Device, packet []byte) string {
	l := &line{}
	n, err := guard(l).Write(append(make([]byte, 16), packet...), 16)
	return fmt.Sprintf("%d %v %x", n, err, l.gone)
}

// leaves says what a reader gets when the device sends a packet, and another one
// that nothing stops.
func leaves(guard func(tun.Device) tun.Device, packet []byte) string {
	l := &line{coming: [][]byte{packet, {0x60, 1, 2, 3}}}
	buffer := make([]byte, 4096)
	n, err := guard(l).Read(buffer, 16)
	if err != nil {
		return err.Error()
	}
	return fmt.Sprintf("%x", buffer[16:16+n])
}

// The edge, home and its resolver, the device, a stranger, and none.
var addresses = [][]byte{{10, 20, 0, 3}, {10, 20, 0, 1}, {10, 20, 0, 7}, {192, 0, 2, 9}, {0, 0, 0, 0}}

func pick[T any](r *rand.Rand, xs ...T) T { return xs[r.IntN(len(xs))] }

// random makes a packet that is likely to be interesting: right in most parts,
// and with a few that are not.
func random(r *rand.Rand) []byte {
	header := pick(r, 20, 20, 20, 20, 24, 32, 60)
	protocol := pick(r, 6, 6, 6, 17, 17, 1, r.IntN(256))
	var segment []byte
	port := func() uint16 { return pick[uint16](r, 7400, 7400, 22, 53, 53, 53, 7500, 443, uint16(r.IntN(1<<16))) }
	switch protocol {
	case 17:
		text := make([]byte, pick(r, 0, 3, 11, 12, 13, 40, 40, 300))
		fill(r, text)
		segment = binary.BigEndian.AppendUint16(nil, port())
		segment = binary.BigEndian.AppendUint16(segment, port())
		segment = binary.BigEndian.AppendUint16(segment, uint16(max(0, 8+len(text)+pick(r, 0, 0, 0, 0, 0, 0, -1, 1, -8, 300))))
		segment = append(append(segment, 0, 0), text...)
	default:
		segment = make([]byte, 20+pick(r, 0, 0, 5, 200))
		fill(r, segment)
		binary.BigEndian.PutUint16(segment[0:], port())
		binary.BigEndian.PutUint16(segment[2:], port())
		segment[13] = pick(r, 0x02, 0x10, 0x12, 0x11, 0x04, byte(r.IntN(256)))
	}
	packet := make([]byte, header)
	fill(r, packet)
	packet[0] = byte(0x40 | header/4)
	packet[9] = byte(protocol)
	binary.BigEndian.PutUint16(packet[6:], pick[uint16](r, 0, 0, 0, 0x4000, 0x4000, 0x2000, 1, 0x2001, 0x8000, uint16(r.IntN(1<<16))))
	copy(packet[12:], pick(r, addresses...))
	copy(packet[16:], pick(r, addresses...))
	packet = append(packet, segment...)
	binary.BigEndian.PutUint16(packet[2:], uint16(len(packet)))
	if protocol == 17 && r.IntN(2) == 0 { // a question to home's resolver
		copy(packet[16:], addresses[1])
		binary.BigEndian.PutUint16(packet[header+2:], 53)
		binary.BigEndian.PutUint16(packet[6:], pick[uint16](r, 0, 0x4000, 0x2000))
	}
	// Damage.
	switch r.IntN(12) {
	case 0:
		packet = packet[:r.IntN(len(packet)+1)]
	case 1:
		packet[r.IntN(len(packet))] = byte(r.IntN(256))
	case 2:
		packet[0] = byte(r.IntN(256))
	case 3:
		binary.BigEndian.PutUint16(packet[2:], uint16(r.IntN(2*len(packet))))
	case 4:
		packet = append(packet, make([]byte, r.IntN(30))...)
	case 5:
		fill(r, packet)
	}
	return packet
}

func fill(r *rand.Rand, b []byte) {
	for i := range b {
		b[i] = byte(r.IntN(256))
	}
}

func set(t *testing.T, edge, resolver, servers string) {
	t.Helper()
	if a, b := today.SetEdge(edge), setEdge(edge); a != b {
		t.Fatalf("edge %q: today %v, Kelp %v", edge, a, b)
	}
	if a, b := today.SetDNS(resolver, servers), setDNS(resolver, servers); a != b {
		t.Fatalf("resolver %q for %q: today %v, Kelp %v", resolver, servers, a, b)
	}
}

// Servers on a port that nobody listens on, so that no answer mixes in.
func TestTheSamePacketsPass(t *testing.T) {
	r := rand.New(rand.NewPCG(*seed, 0))
	t.Logf("-seed %d", *seed)
	turnedBack, stopped := 0, 0
	settings := [][3]string{{"", "", ""}, {"10.20.0.3", "", ""}, {"10.20.0.3:7500", "", ""}, {"", "10.20.0.1", "127.0.0.1"}, {"10.20.0.3", "10.20.0.1", "127.0.0.1"}}
	for _, s := range settings {
		set(t, s[0], s[1], s[2])
		for range *packets / len(settings) {
			p := random(r)
			a, b := arrives(today.Guard, p), arrives(guard, p)
			if a != b {
				t.Fatalf("%v: arriving %x\ntoday %s\nKelp  %s", s, p, a, b)
			} else if strings.HasSuffix(a, "[]") {
				turnedBack++
			}
			if a, b := leaves(today.Guard, p), leaves(guard, p); a != b {
				t.Fatalf("%v: leaving %x\ntoday %s\nKelp  %s", s, p, a, b)
			} else if a == "60010203" {
				stopped++
			}
		}
	}
	t.Logf("of %d packets %d did not arrive and %d did not leave", *packets, turnedBack, stopped)
}

func number(address [4]byte) int64 { return int64(binary.BigEndian.Uint32(address[:])) }

func TestTheSameQuestionsAndReplies(t *testing.T) {
	r := rand.New(rand.NewPCG(*seed, 1))
	t.Logf("-seed %d", *seed)
	home, found := [4]byte{10, 20, 0, 1}, 0
	for range *packets / 5 {
		p := random(r)
		client, port, text, ok := today.Question(p, home)
		kClient, kPort, kText := parts.Question(p, number(home))
		if ok != (len(kText) > 0) || ok && (number(client) != kClient || int64(port) != kPort || !bytes.Equal(text, kText)) {
			t.Fatalf("%x\ntoday %v %v %x %v\nKelp  %v %v %x", p, client, port, text, ok, kClient, kPort, kText)
		}
		if ok {
			found++
		}
		answer := make([]byte, pick(r, 12, 13, 64, 511, 1200))
		fill(r, answer)
		if r.IntN(50) == 0 {
			clear(answer)
		}
		if a, b := today.Reply(home, client, port, answer), parts.Reply(number(home), number(client), int64(port), answer); !bytes.Equal(a, b) {
			t.Fatalf("reply to %v:%d with %x\ntoday %x\nKelp  %x", client, port, answer, a, b)
		}
	}
	if found < *packets/1000 {
		t.Errorf("only %d packets had a question", found)
	}
	t.Logf("%d questions", found)
}

// A server that answers rightly, with another number, too short, or not at all.
func TestTheSameAnswers(t *testing.T) {
	server, err := net.ListenPacket("udp", "127.0.0.1:0")
	if err != nil {
		t.Skip("no UDP on this machine")
	}
	defer server.Close()
	how := make(chan int, 1)
	go func() {
		buffer := make([]byte, 1<<16)
		for {
			n, from, err := server.ReadFrom(buffer)
			if err != nil {
				return
			}
			answer := append(bytes.Clone(buffer[:n]), "answer"...)
			switch <-how {
			case 1:
				answer[0]++
			case 2:
				answer = answer[:11]
			case 3:
				continue
			case 4:
				answer = append(answer, make([]byte, 60000)...)
			}
			server.WriteTo(answer, from)
		}
	}()
	port := server.LocalAddr().(*net.UDPAddr).Port
	question := []byte("\x12\x34\x01\x00\x00\x01\x00\x00\x00\x00\x00\x00\x07example\x03org\x00\x00\x01\x00\x01")
	for i, name := range []string{"right", "another number", "too short", "silence", "long"} {
		how <- i
		a := today.Answer(fmt.Sprintf("127.0.0.1:%d", port), question)
		how <- i
		b := parts.Answer(uint16(port), question)
		if !bytes.Equal(a, b) {
			t.Errorf("%s: today %d bytes, Kelp %d", name, len(a), len(b))
		}
	}
}

// What the settings may be. The seven cases that differ are in DESIGN.md, "Differences in
// behaviour".
func TestTheSameSettings(t *testing.T) {
	differs := map[string]bool{}
	for _, edge := range []string{"", "10.20.0.3", "10.20.0.3:7500", "10.20.0.3:0", "10.20.0.3:70000", "10.20.0.3:", "0.0.0.0", "0.0.0.0:1",
		"fd00::3", "[fd00::3]:1", "edge", "edge:7400", " 10.20.0.3", "10.20.0", "10.20.0.03", "10.20.0.256", "10.20.0.3:7400:1",
		"10.20.0.3:-1", "10.20.0.3:+1", "10.20.0.3:07400", "[10.20.0.3]:7400", "::ffff:10.20.0.3", "[::ffff:10.20.0.3]:7400"} {
		a, b := today.SetEdge(edge), setEdge(edge)
		if a != b {
			differs["edge "+edge] = true
			t.Logf("edge %q: today %v, Kelp %v", edge, a, b)
		}
	}
	for _, dns := range [][2]string{{"", ""}, {"10.20.0.1", ""}, {"nonsense", " "}, {"10.20.0.1", "192.0.2.53"}, {" 10.20.0.1 ", " 192.0.2.53 , 2001:db8::53"},
		{"10.20.0.1", "2001:db8:0:0:0:0:0:53"}, {"10.20.0.1", "fe80::1%wlan0"}, {"10.20.0.1", "fe80:0:0:0:0:0:0:1%wlan0"}, {"10.20.0.1", ","}, {"10.20.0.1", "192.0.2.53,,"},
		{"nonsense", "192.0.2.53"}, {"nonsense", ","}, {"0.0.0.0", "192.0.2.53"}, {"fd00::1", "192.0.2.53"}, {"10.20.0.1", "192.0.2.53,nonsense"}, {"10.20.0.1", "dns.example"},
		{"10.20.0.1", "192.0.2.053"}, {"::ffff:10.20.0.1", "192.0.2.53"}, {"10.20.0.1", "fe80::1%"}, {"10.20.0.1", "192.0.2.53%wlan0"}} {
		a, b := today.SetDNS(dns[0], dns[1]), setDNS(dns[0], dns[1])
		if a != b {
			differs["dns "+dns[0]+" for "+dns[1]] = true
			t.Logf("resolver %q for %q: today %v, Kelp %v", dns[0], dns[1], a, b)
		}
	}
	t.Logf("%d differ", len(differs))
	set(t, "", "", "")
}

// endless gives one packet for ever and takes all.
type endless struct {
	tun.Device
	packet []byte
}

func (e *endless) Read(buffer []byte, offset int) (int, error) {
	return copy(buffer[offset:], e.packet), nil
}
func (e *endless) Write(buffer []byte, offset int) (int, error) { return len(buffer) - offset, nil }

func data(from, to []byte) []byte {
	p := make([]byte, 1280)
	p[0], p[8], p[9] = 0x45, 64, 6
	binary.BigEndian.PutUint16(p[2:], uint16(len(p)))
	copy(p[12:], from)
	copy(p[16:], to)
	binary.BigEndian.PutUint16(p[20:], 7400)
	binary.BigEndian.PutUint16(p[22:], 7400)
	p[33] = 0x10
	return p
}

func TestPacketsAllocateNothing(t *testing.T) {
	set(t, "10.20.0.3", "10.20.0.1", "127.0.0.1")
	d := guard(&endless{packet: data(addresses[2], addresses[0])})
	buffer := make([]byte, 1500)
	in := append(make([]byte, 16), data(addresses[0], addresses[2])...)
	for name, f := range map[string]func(){"Read": func() { d.Read(buffer, 16) }, "Write": func() { d.Write(in, 16) }} {
		if n := testing.AllocsPerRun(1000, f); n != 0 {
			t.Errorf("%s allocates %v times", name, n)
		}
	}
	set(t, "", "", "")
}

func BenchmarkPacket(b *testing.B) {
	setEdge("10.20.0.3")
	today.SetEdge("10.20.0.3")
	setDNS("10.20.0.1", "127.0.0.1")
	today.SetDNS("10.20.0.1", "127.0.0.1")
	none := func(d tun.Device) tun.Device { return d }
	for _, who := range []struct {
		name  string
		guard func(tun.Device) tun.Device
	}{{"Device", none}, {"Today", today.Guard}, {"Kelp", guard}} {
		for _, peer := range []struct {
			name string
			with []byte
		}{{"Edge", addresses[0]}, {"Other", addresses[3]}} {
			b.Run("Leaving/"+peer.name+"/"+who.name, func(b *testing.B) {
				d, buffer := who.guard(&endless{packet: data(addresses[2], peer.with)}), make([]byte, 1500)
				b.ReportAllocs()
				for b.Loop() {
					d.Read(buffer, 16)
				}
			})
			b.Run("Arriving/"+peer.name+"/"+who.name, func(b *testing.B) {
				d, buffer := who.guard(&endless{}), append(make([]byte, 16), data(peer.with, addresses[2])...)
				b.ReportAllocs()
				for b.Loop() {
					d.Write(buffer, 16)
				}
			})
		}
	}
}

// TestMemory says what the library holds once it runs.
func TestMemory(t *testing.T) {
	setEdge("10.20.0.3")
	runtime.GC()
	var m runtime.MemStats
	runtime.ReadMemStats(&m)
	t.Logf("heap in use %d KiB, from the system %d KiB, %d goroutines", m.HeapInuse/1024, m.Sys/1024, runtime.NumGoroutine())
	setEdge("")
}
