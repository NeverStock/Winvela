package main

import (
	"context"
	"crypto/ecdh"
	"crypto/rand"
	"encoding/base64"
	"fmt"
	"io"
	"net"
	"net/netip"
	"strings"
	"testing"
	"time"
)

func keys(t *testing.T) (string, string) {
	k, e := ecdh.X25519().GenerateKey(rand.Reader)
	if e != nil {
		t.Fatal(e)
	}
	return base64.StdEncoding.EncodeToString(k.Bytes()), base64.StdEncoding.EncodeToString(k.PublicKey().Bytes())
}
func profiles(t *testing.T, awg bool) (string, string) {
	a, ap := keys(t)
	b, bp := keys(t)
	bind, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		t.Fatal(err)
	}
	port := bind.LocalAddr().(*net.UDPAddr).Port
	bind.Close()
	extra := ""
	if awg {
		extra = "Jc = 3\nJmin = 30\nJmax = 80\nS1 = 8\nS2 = 16\nH1 = 1101\nH2 = 1102\nH3 = 1103\nH4 = 1104\n"
	}
	profile := "[Interface]\nPrivateKey = %s\nAddress = 10.98.0.%d/32\n" + extra + "ListenPort = %d\n[Peer]\nPublicKey = %s\nAllowedIPs = 10.98.0.0/24\nEndpoint = 127.0.0.1:%d\n"
	return fmt.Sprintf(profile, a, 1, port, bp, 1), fmt.Sprintf(profile, b, 2, 0, ap, port)
}
func setup(t *testing.T, awg bool) (*tunnel, string) {
	server, client := profiles(t, awg)
	c, e := parse(server)
	if e != nil {
		t.Fatal(e)
	}
	s, e := create(context.Background(), c, true)
	if e != nil {
		t.Fatal(e)
	}
	t.Cleanup(s.dev.Close)
	return s, client
}
func TestConfig(t *testing.T) {
	_, raw := profiles(t, true)
	for _, bad := range []string{raw + "PostUp=anything", raw + "PrivateKey=bogus", strings.Replace(raw, "Jmin = 30", "Jmin = 100", 1), raw + "AllowedIPs=invalid", raw + "Table=auto", raw + "\x00"} {
		if _, e := parse(bad); e == nil {
			t.Error("accepted unsafe profile")
		}
	}
	c, e := parse(raw)
	if e != nil || !c.awg || c.allows(netip.MustParseAddr("192.0.2.9")) {
		t.Fatal("routes")
	}
}
func TestEncryptedClients(t *testing.T) {
	for _, awg := range []bool{false, true} {
		t.Run(map[bool]string{false: "WireGuard", true: "AmneziaWG"}[awg], func(t *testing.T) {
			s, client := setup(t, awg)
			ctx, cancel := context.WithTimeout(context.Background(), 7*time.Second)
			defer cancel()
			listener, e := s.stack.ListenTCPAddrPort(netip.MustParseAddrPort("10.98.0.1:2222"))
			if e != nil {
				t.Fatal(e)
			}
			defer listener.Close()
			udp, e := s.stack.ListenUDPAddrPort(netip.MustParseAddrPort("10.98.0.1:2222"))
			if e != nil {
				t.Fatal(e)
			}
			defer udp.Close()
			go func() {
				conn, e := listener.Accept()
				if e == nil {
					defer conn.Close()
					io.Copy(conn, conn)
				}
			}()
			go func() {
				b := make([]byte, 64)
				n, from, e := udp.ReadFrom(b)
				if e == nil {
					udp.WriteTo(b[:n], from)
				}
			}()
			c, e := acquire(ctx, client)
			if e != nil {
				t.Fatal(e)
			}
			other, e := acquire(ctx, client)
			if e != nil || other != c {
				t.Fatal("reuse")
			}
			other.release()
			defer c.release()
			if _, _, rc := c.dial(ctx, "192.0.2.1", 2222); rc != -4 {
				t.Fatal("outside allowed IPs")
			}
			if _, _, rc := c.dial(ctx, "private.invalid", 2222); rc != -3 {
				t.Fatal("no DNS")
			}
			if !c.probe(ctx) {
				t.Fatal("handshake")
			}
			stream, dest, rc := c.dial(ctx, "10.98.0.1", 2222)
			if rc != 0 {
				t.Fatal("TCP dial", rc)
			}
			defer stream.Close()
			dgram, e := c.stack.DialUDP(nil, net.UDPAddrFromAddrPort(dest))
			if e != nil {
				t.Fatal(e)
			}
			defer dgram.Close()
			for _, conn := range []net.Conn{stream, dgram} {
				conn.SetDeadline(time.Now().Add(2 * time.Second))
				if _, e = conn.Write([]byte("echo")); e != nil {
					t.Fatal(e)
				}
				b := make([]byte, 4)
				if _, e = io.ReadFull(conn, b); e != nil || string(b) != "echo" {
					t.Fatal("echo", e)
				}
			}
		})
	}
	if len(pool.active) != 0 {
		t.Error("unreleased tunnels")
	}
}

func TestIsolationAndCancellation(t *testing.T) {
	// Same remote IP in independent private networks. Only one VPN has a peer.
	_, offline := profiles(t, false)
	_, online := setup(t, true)
	ctx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
	defer cancel()
	a, e := acquire(ctx, offline)
	if e != nil {
		t.Fatal(e)
	}
	defer a.release()
	b, e := acquire(ctx, online)
	if e != nil {
		t.Fatal(e)
	}
	defer b.release()
	if a == b || !b.probe(ctx) {
		t.Fatal("tunnels were not independent")
	}
	attempt, stop := context.WithTimeout(ctx, 300*time.Millisecond)
	defer stop()
	if conn, _, rc := a.dial(attempt, "10.98.0.1", 33967); rc != -5 || conn != nil {
		t.Fatal("an unavailable peer should never fall back")
	}
	if !b.probe(ctx) {
		t.Fatal("cancelling one connection stopped another")
	}
}

func TestOfflineValidation(t *testing.T) {
	_, raw := profiles(t, true)
	raw = strings.Replace(raw, "[Peer]", "S3 = 4\nS4 = 0\nI1 = <b 0x0102><r 8>\n[Peer]", 1)
	raw = strings.Replace(raw, "H1 = 1101", "H1 = 1010-1101", 1)
	raw = strings.Replace(raw, "127.0.0.1:", "gateway.invalid:", 1)
	c, e := parse(raw)
	if e != nil {
		t.Fatal(e)
	}
	device, e := create(context.Background(), c, false)
	if e != nil {
		t.Fatal(e)
	}
	device.dev.Close()
}
