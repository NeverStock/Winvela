package main

import (
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/hex"
	"encoding/pem"
	"errors"
	"fmt"
	"io"
	"math/big"
	"net"
	"net/netip"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"syscall"
	"testing"
	"time"

	"github.com/amnezia-vpn/amneziawg-go/tun/netstack"
	ov "github.com/n0madic/go-openvpn"
)

type fixturePKI struct{ ca, server, key, cert, pkey, control string }

func generated(t *testing.T) fixturePKI {
	t.Helper()
	var root *x509.Certificate
	var issuer *ecdsa.PrivateKey
	issue := func(n int64, cn string, usage x509.ExtKeyUsage) (string, string) {
		key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
		if err != nil {
			t.Fatal(err)
		}
		c := &x509.Certificate{Subject: pkix.Name{CommonName: cn}, SerialNumber: big.NewInt(n), NotBefore: time.Now().Add(-time.Hour), NotAfter: time.Now().Add(time.Hour), KeyUsage: x509.KeyUsageDigitalSignature, ExtKeyUsage: []x509.ExtKeyUsage{usage}}
		if n == 1 {
			c.IsCA = true
			c.BasicConstraintsValid = true
			c.ExtKeyUsage = nil
			c.KeyUsage = x509.KeyUsageCertSign
			issuer = key
			root = c
		}
		if n == 2 {
			c.IPAddresses = []net.IP{net.IPv4(127, 0, 0, 1)}
		}
		der, err := x509.CreateCertificate(rand.Reader, c, root, &key.PublicKey, issuer)
		if err != nil {
			t.Fatal(err)
		}
		priv, err := x509.MarshalPKCS8PrivateKey(key)
		if err != nil {
			t.Fatal(err)
		}
		return string(pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: der})), string(pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: priv}))
	}
	var p fixturePKI
	p.ca, _ = issue(1, "Local test CA", 0)
	p.server, p.key = issue(2, "vpn.test", x509.ExtKeyUsageServerAuth)
	p.cert, p.pkey = issue(3, "test-client", x509.ExtKeyUsageClientAuth)
	b := make([]byte, 256)
	rand.Read(b)
	mark := "OpenVPN Static key V1"
	p.control = "-----BEGIN " + mark + "-----\n"
	for len(b) > 0 {
		p.control += hex.EncodeToString(b[:16]) + "\n"
		b = b[16:]
	}
	p.control += "-----END " + mark + "-----\n"
	return p
}
func (p fixturePKI) profile(proto string, port int) string {
	return fmt.Sprintf("client\ndev tun\nproto %s\nremote 127.0.0.1 %d\nresolv-retry infinite\nremote-cert-tls server\nnobind\npersist-key\npersist-tun\nverb 3\nauth SHA256\n<ca>\n%s</ca>\n<cert>\n%s</cert>\n<key>\n%s</key>\n<tls-crypt>\n%s</tls-crypt>\n", proto, port, p.ca, p.cert, p.pkey, p.control)
}
func TestOpenProfile(t *testing.T) {
	base := openPrefix + "\n\n" + generated(t).profile("udp", 1194)
	p, e := parseOpen(base + "redirect-gateway def1\n")
	if e != nil || p.cfg.TLSConfig.ServerName != "127.0.0.1" || p.cfg.TLSConfig.InsecureSkipVerify {
		t.Fatal("IP identity", e)
	}
	common := "verify-x509-name server_test name\nignore-unknown-option block-outside-dns\nsetenv opt block-outside-dns\ntls-cipher TLS-ECDHE-ECDSA-WITH-AES-128-GCM-SHA256\n"
	named, e := parseOpen(base + common)
	if e != nil || named.cfg.TLSConfig.VerifyConnection == nil || len(named.cfg.TLSConfig.CipherSuites) != 1 {
		t.Fatal("named gateway", e)
	}
	for _, bad := range []string{"tls-cipher unsupported", "auth-user-pass passwords.txt", "ca file", "config file", "up file", "plugin file", "dev tap", "compress lz4", "data-ciphers AES-256-CBC", "remote another 0", "verify-x509-name foo name-prefix", "<auth-user-pass>\nx\ny\n</auth-user-pass>", "<connection>\nremote other\n</connection>"} {
		if _, err := parseOpen(base + bad); err == nil {
			t.Errorf("accepted %q", bad)
		}
	}
	p, e = parseOpen(strings.Replace(base, openPrefix+"\n\n", openPrefix+"test\nword\n", 1) + "auth-user-pass\ndhcp-option DNS 10.20.0.1\n")
	if e != nil || !p.login || p.cfg.Username != "test" || p.cfg.Password != "word" || len(p.dns) != 1 {
		t.Fatal("credential import")
	}
	if _, e = openNetwork(p, ov.PushReply{}); e == nil {
		t.Fatal("missing tunnel address")
	}
	if _, e = parseOpen(strings.Replace(base, "<ca>", "<unsupported>", 1)); e == nil {
		t.Fatal("untrusted")
	}
}

// The stock macOS OpenVPN server opens an inherited datagram socket as
// /dev/fd/3. No real TUN, root privileges, routes or DNS changes are needed.
func openGateway(t *testing.T, proto string, login bool) (*tunnel, string, func()) {
	binary := os.Getenv("WINVELA_OPENVPN_TEST_SERVER")
	if binary == "" {
		t.Skip("run scripts/test-openvpn.sh on macOS")
	}
	dir := t.TempDir()
	write := func(name, content string) {
		if e := os.WriteFile(filepath.Join(dir, name), []byte(content), 0600); e != nil {
			t.Fatal(e)
		}
	}
	p := generated(t)
	write("ca", p.ca)
	write("cert", p.server)
	write("key", p.key)
	write("control", p.control)
	fd, err := syscall.Socketpair(syscall.AF_UNIX, syscall.SOCK_DGRAM, 0)
	if err != nil {
		t.Fatal(err)
	}
	a, b := os.NewFile(uintptr(fd[0]), "local"), os.NewFile(uintptr(fd[1]), "gateway")
	defer a.Close()
	defer b.Close()
	// Match a real TUN queue. Darwin's default Unix datagram receive
	// buffer holds only a few full-size packets in a burst.
	for _, s := range fd {
		for _, option := range []int{syscall.SO_SNDBUF, syscall.SO_RCVBUF} {
			if err := syscall.SetsockoptInt(s, syscall.SOL_SOCKET, option, 512<<10); err != nil {
				t.Fatal(err)
			}
		}
	}
	wire, err := net.FileConn(a)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { wire.Close() })
	var port int
	mode := "udp4"
	if proto == "udp" {
		l, e := net.ListenPacket("udp4", "127.0.0.1:0")
		if e != nil {
			t.Fatal(e)
		}
		port = l.LocalAddr().(*net.UDPAddr).Port
		l.Close()
	} else {
		l, e := net.Listen("tcp4", "127.0.0.1:0")
		if e != nil {
			t.Fatal(e)
		}
		port = l.Addr().(*net.TCPAddr).Port
		l.Close()
		mode = "tcp4-server"
	}
	args := []string{"--local", "127.0.0.1", "--port", fmt.Sprint(port), "--proto", mode, "--dev", "tun", "--dev-node", "/dev/fd/3", "--route-noexec", "--ifconfig-noexec", "--topology", "subnet", "--server", "10.98.0.0", "255.255.255.0", "--dh", "none", "--ca", "ca", "--cert", "cert", "--key", "key", "--push", "dhcp-option DNS 10.98.0.1", "--keepalive", "5", "30", "--verb", "3", "--log", "server.log"}
	profile := p.profile(proto, port)
	if proto == "tcp" {
		args = append(args, "--tls-auth", "control", "0", "--auth", "SHA256")
		profile = strings.ReplaceAll(profile, "tls-crypt", "tls-auth") + "key-direction 1\n"
	} else {
		args = append(args, "--tls-crypt", "control")
	}
	if login {
		args = append(args, "--verify-client-cert", "none")
		profile = profile[:strings.Index(profile, "<cert>")] + profile[strings.Index(profile, "<tls-auth>"):]
		write("verify", "#!/bin/sh\n[ \"$(cat \"$1\")\" = \"test\nword\" ]\n")
		if err := os.Chmod(filepath.Join(dir, "verify"), 0700); err != nil {
			t.Fatal(err)
		}
		args = append(args, "--script-security", "2", "--tmp-dir", dir, "--auth-user-pass-verify", filepath.Join(dir, "verify"), "via-file")
		profile += "auth-user-pass\n"
	}
	cmd := exec.Command(binary, args...)
	cmd.Dir = dir
	cmd.ExtraFiles = []*os.File{b}
	if e := cmd.Start(); e != nil {
		t.Fatal(e)
	}
	stop := sync.OnceFunc(func() { cmd.Process.Signal(os.Interrupt); cmd.Wait() })
	t.Cleanup(stop)
	for i := 0; ; i++ {
		log, _ := os.ReadFile(filepath.Join(dir, "server.log"))
		if strings.Contains(string(log), "Initialization Sequence Completed") {
			break
		}
		if i > 120 || strings.Contains(string(log), "Exiting due to fatal error") {
			t.Fatalf("test server: %.2600s", log)
		}
		time.Sleep(25 * time.Millisecond)
	}
	nic, stack, err := netstack.CreateNetTUN([]netip.Addr{netip.MustParseAddr("10.98.0.1")}, nil, 1500)
	if err != nil {
		t.Fatal(err)
	}
	<-nic.Events()
	pipe := bridgePackets(nic, wire, wire.Close)
	t.Cleanup(pipe.stop)
	return &tunnel{stack: stack, pipe: pipe}, profile, stop
}
func TestOpenServer(t *testing.T) {
	for _, proto := range []string{"udp", "tcp"} {
		t.Run(proto, func(t *testing.T) {
			login := proto == "tcp"
			server, file, _ := openGateway(t, proto, login)
			raw := openPrefix + "\n\n" + file
			if login {
				raw = openPrefix + "test\nword\n" + file + "verify-x509-name vpn.test name\n"
			}
			ctx, cancel := context.WithTimeout(context.Background(), 12*time.Second)
			defer cancel()
			if login {
				start := strings.Index(raw, "<ca>") + len("<ca>")
				end := strings.Index(raw, "</ca>")
				wrong := raw[:start] + "\n" + generated(t).ca + raw[end:]
				if c, e := acquire(ctx, wrong); c != nil || e == nil {
					t.Fatal("accepted wrong CA")
				}
				if c, e := acquire(ctx, strings.Replace(raw, "word", "bad", 1)); c != nil || !errors.Is(e, ov.ErrAuthFailed) {
					t.Fatalf("bad password: %v", e)
				}
			} else {
				if c, e := acquire(ctx, raw+"verify-x509-name wrong.test name\n"); c != nil || e == nil {
					t.Fatal("accepted wrong identity")
				}
			}
			var wg sync.WaitGroup
			var clients [2]*tunnel
			for i := range clients {
				wg.Add(1)
				go func() {
					defer wg.Done()
					client, err := acquire(ctx, raw)
					if err != nil {
						t.Error(err)
						return
					}
					clients[i] = client
				}()
			}
			wg.Wait()
			for _, c := range clients {
				if c != nil {
					defer c.release()
				}
			}
			c := clients[0]
			if c == nil || c != clients[1] || !c.probe(ctx) || len(c.profile.dns) != 1 {
				t.Fatal("tunnel sharing / DNS")
			}
			receiver, err := server.stack.ListenUDPAddrPort(netip.MustParseAddrPort("10.98.0.1:2222"))
			if err != nil {
				t.Fatal(err)
			}
			defer receiver.Close()
			sender, err := c.stack.DialUDPAddrPort(netip.AddrPort{}, netip.MustParseAddrPort("10.98.0.1:2222"))
			if err != nil {
				t.Fatal(err)
			}
			defer sender.Close()
			receiver.SetDeadline(time.Now().Add(2 * time.Second))
			sender.SetDeadline(time.Now().Add(2 * time.Second))
			if _, err = sender.Write([]byte("echo")); err != nil {
				t.Fatal(err)
			}
			b := make([]byte, 4)
			_, addr, err := receiver.ReadFrom(b)
			if err != nil {
				t.Fatal(err)
			}
			if _, err = receiver.WriteTo(b, addr); err != nil {
				t.Fatal(err)
			}
			if _, err = io.ReadFull(sender, b); err != nil || string(b) != "echo" {
				t.Fatal("reply", err)
			}
		})
	}
}

func TestOpenDisconnect(t *testing.T) {
	_, file, stop := openGateway(t, "tcp", false)
	raw := openPrefix + "\n\n" + file
	ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
	defer cancel()
	c, err := acquire(ctx, raw)
	if err != nil {
		t.Fatal(err)
	}
	f := newFlow()
	f.attach(c)
	defer f.close()
	// A real loopback service must be unreachable through the tunnel.
	l, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer l.Close()
	if stream, _, rc := c.dial(ctx, "127.0.0.1", uint16(l.Addr().(*net.TCPAddr).Port)); rc != -4 || stream != nil {
		t.Fatal("escaped the tunnel")
	}
	stop()
	select {
	case <-f.ctx.Done():
	case <-ctx.Done():
		t.Fatal("server stop did not cancel the flow")
	}
	if t2, e := acquire(ctx, raw); e == nil || t2 != nil {
		t.Fatal("reused failed session")
	}
	if c.probe(ctx) {
		t.Fatal("failed session reported healthy")
	}
}
