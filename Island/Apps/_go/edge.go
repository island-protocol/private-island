package main

import (
	"golang.zx2c4.com/wireguard/tun"

	"golang.zx2c4.com/wireguard/apple/tunnel"
)

// guarded is a device whose packets go through Kelp (Island/Apps/Tunnel.kelp).
// All else is the device's own.
type guarded struct {
	tun.Device
	packets interface {
		Read(buffer []byte, offset int) (int, error)
		Write(buffer []byte, offset int) (int, error)
	}
}

func (device guarded) Read(buffer []byte, offset int) (int, error) {
	return device.packets.Read(buffer, offset)
}

func (device guarded) Write(buffer []byte, offset int) (int, error) {
	return device.packets.Write(buffer, offset)
}

func guard(device tun.Device) tun.Device {
	return guarded{device, tunnel.Guard(device)}
}

func setEdge(edge string) bool { return tunnel.SetEdge(edge) }

func setDNS(resolver string, servers string) bool { return tunnel.SetDns(resolver, servers) }
