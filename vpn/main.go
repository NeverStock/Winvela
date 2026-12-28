// Static C ABI. The caller holds the handle until all calls (including
// cancellation) have returned. No pointers to C/Rust buffers are retained.
package main

import "C"
import (
	"context"
	"crypto/x509"
	"errors"
	ov "github.com/n0madic/go-openvpn"
	"net"
	"os"
	"runtime/cgo"
	"strings"
	"syscall"
	"time"
)

func main() {}
func connCopy(fd C.int) net.Conn {
	dup, e := syscall.Dup(int(fd))
	if e != nil {
		return nil
	}
	syscall.CloseOnExec(dup)
	file := os.NewFile(uintptr(dup), "winvela-vpn")
	defer file.Close()
	c, e := net.FileConn(file)
	if e != nil {
		return nil
	}
	return c
}

//export wv_vpn_validate
func wv_vpn_validate(raw *C.char, n C.int) C.int {
	s := C.GoStringN(raw, n)
	if strings.HasPrefix(s, openPrefix) {
		p, err := parseOpen(s)
		if err != nil {
			return -6
		}
		if p.login {
			return 4
		}
		return 3
	}
	c, e := parse(s)
	if e != nil {
		return -1
	}
	t, e := create(context.Background(), c, false)
	if e != nil {
		return -1
	}
	t.dev.Close()
	if c.awg {
		return 2
	}
	return 1
}

//export wv_vpn_new
func wv_vpn_new() C.ulonglong { return C.ulonglong(cgo.NewHandle(newFlow())) }

//export wv_vpn_cancel
func wv_vpn_cancel(id C.ulonglong) { cgo.Handle(id).Value().(*flow).cancel() }

//export wv_vpn_free
func wv_vpn_free(id C.ulonglong) { h := cgo.Handle(id); h.Value().(*flow).close(); h.Delete() }

//export wv_vpn_open
func wv_vpn_open(id C.ulonglong, raw *C.char, n C.int, host *C.char, port C.int, tcpFD, udpFD C.int) C.int {
	f := cgo.Handle(id).Value().(*flow)
	s := C.GoStringN(raw, n)
	timeout := 14 * time.Second
	if strings.HasPrefix(s, openPrefix) {
		timeout = 30 * time.Second
	}
	ctx, cancel := context.WithTimeout(f.ctx, timeout)
	defer cancel()
	t, e := acquire(ctx, s)
	if e != nil {
		if errors.Is(e, ov.ErrAuthFailed) {
			return -7
		}
		var authority x509.UnknownAuthorityError
		var cert x509.CertificateInvalidError
		var name x509.HostnameError
		if errors.As(e, &cert) || errors.As(e, &authority) || errors.As(e, &name) {
			return -8
		}
		return -2
	}
	f.attach(t)
	if host == nil {
		if t.probe(ctx) {
			return 0
		}
		return -2
	}
	tcp, addr, rc := t.dial(ctx, C.GoString(host), uint16(port))
	if rc != 0 {
		return C.int(rc)
	}
	local := connCopy(tcpFD)
	if local == nil {
		tcp.Close()
		return -2
	}
	f.link(local, tcp, false)
	if udpFD >= 0 {
		udp, e := t.stack.DialUDP(nil, net.UDPAddrFromAddrPort(addr))
		if e != nil {
			return -2
		}
		datagrams := connCopy(udpFD)
		if datagrams == nil {
			udp.Close()
			return -2
		}
		f.link(datagrams, udp, true)
	}
	return 0
}
