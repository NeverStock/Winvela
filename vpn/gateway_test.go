package main

import (
	"golang.org/x/net/dns/dnsmessage"
	"io"
	"net"
	"net/netip"
	"os"
	"strings"
	"testing"
	"time"
)

// Only compiled into the integration test binary. Relay the private test
// address to the repository's loopback FreeRDP server, never to a real PC.
func TestLocalGateway(t *testing.T) {
	path := os.Getenv("WINVELA_TEST_VPN_PATH")
	if path == "" {
		t.Skip("requires scripts/test-vpn.sh")
	}
	var s *tunnel
	var config string
	if proto := os.Getenv("WINVELA_TEST_OPENVPN"); proto != "" {
		s, config, _ = openGateway(t, proto, false)
		// Exercise multiple Keychain records with a valid, padded profile.
		config += strings.Repeat("# test profile padding\n", 420)
	} else {
		s, config = setup(t, os.Getenv("WINVELA_TEST_AWG") == "1")
	}
	port := os.Getenv("WINVELA_TEST_SSH_PORT")
	if port == "" {
		port = "33967"
	}
	private := netip.MustParseAddrPort("10.98.0.1:" + port)
	tcp, e := s.stack.ListenTCPAddrPort(private)
	if e != nil {
		t.Fatal(e)
	}
	defer tcp.Close()
	dns, e := s.stack.ListenUDPAddrPort(netip.MustParseAddrPort("10.98.0.1:53"))
	if e != nil {
		t.Fatal(e)
	}
	defer dns.Close()
	config = strings.Replace(config, "[Interface]", "[Interface]\nDNS = 10.98.0.1", 1)
	go func() {
		packet := make([]byte, 4096)
		for {
			n, source, err := dns.ReadFrom(packet)
			if err != nil {
				return
			}
			var m dnsmessage.Message
			if m.Unpack(packet[:n]) != nil || len(m.Questions) != 1 || m.Questions[0].Name.String() != "pc.vpn.test." {
				continue
			}
			q := m.Questions[0]
			m.Response = true
			m.RecursionAvailable = true
			if q.Type == dnsmessage.TypeA {
				m.Answers = []dnsmessage.Resource{{Header: dnsmessage.ResourceHeader{Name: q.Name, Class: dnsmessage.ClassINET, Type: dnsmessage.TypeA, TTL: 10}, Body: &dnsmessage.AResource{A: [4]byte{10, 98, 0, 1}}}}
			}
			if data, err := m.Pack(); err == nil {
				dns.WriteTo(data, source)
			}
		}
	}()
	udp, e := s.stack.ListenUDPAddrPort(private)
	if e != nil {
		t.Fatal(e)
	}
	defer udp.Close()
	if e = os.WriteFile(path, []byte(config), 0600); e != nil {
		t.Fatal(e)
	}
	go func() {
		for {
			c, e := tcp.Accept()
			if e != nil {
				return
			}
			go func() {
				defer c.Close()
				dst, e := net.Dial("tcp4", "127.0.0.1:"+port)
				if e != nil {
					return
				}
				defer dst.Close()
				go func() { io.Copy(dst, c); dst.Close() }()
				io.Copy(c, dst)
			}()
		}
	}()
	go func() {
		b := make([]byte, 65536)
		sockets := map[string]net.Conn{}
		for {
			n, from, e := udp.ReadFrom(b)
			if e != nil {
				return
			}
			dst := sockets[from.String()]
			if dst == nil {
				dst, e = net.Dial("udp4", "127.0.0.1:33967")
				if e != nil {
					return
				}
				sockets[from.String()] = dst
				go func(dst net.Conn, from net.Addr) {
					defer dst.Close()
					buf := make([]byte, 65536)
					for {
						n, e := dst.Read(buf)
						if e != nil {
							return
						}
						if _, e = udp.WriteTo(buf[:n], from); e != nil {
							return
						}
					}
				}(dst, from)
			}
			dst.Write(b[:n])
		}
	}()
	for i := 0; i < 2400; i++ {
		if _, err := os.Stat(path); err != nil {
			return
		}
		time.Sleep(50 * time.Millisecond)
	}
	t.Fatal("test client did not exit")
}
