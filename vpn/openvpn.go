package main

import (
	"context"
	"crypto/tls"
	"crypto/x509"
	"errors"
	"net"
	"net/netip"
	"strings"
	"sync"
	"time"
	"unicode/utf8"

	"github.com/amnezia-vpn/amneziawg-go/tun"
	"github.com/amnezia-vpn/amneziawg-go/tun/netstack"
	ov "github.com/n0madic/go-openvpn"
	"github.com/n0madic/go-openvpn/pkg/ovpn"
)

// The envelope is created inside Rust, never interpreted as OpenVPN directives.
// Neither profile text nor parser errors (which can contain secrets) cross into UI.
const openPrefix = "!winvela-ovpn-v1\n"

type openProfile struct {
	cfg   *ov.Config
	login bool
	dns   []netip.Addr
	mtu   int
}

func parseOpen(raw string) (*openProfile, error) {
	if !utf8.ValidString(raw) || strings.ContainsRune(raw, 0) {
		return nil, badConfig
	}
	fields := strings.SplitN(raw, "\n", 4)
	if len(fields) != 4 || fields[0]+"\n" != openPrefix || len(fields[1]) > 255 || len(fields[2]) > 255 ||
		strings.ContainsAny(fields[1]+fields[2], "\r") || len(fields[3]) > 128<<10 {
		return nil, badConfig
	}
	profile := &openProfile{}
	// Keep inline data intact. Consume only system routing hints and options
	// that have a specific meaning in Winvela's private network namespace.
	var buf strings.Builder
	var end, identity, firstHost string
	var suites []uint16
	for line := range strings.SplitSeq(strings.TrimPrefix(fields[3], "\ufeff"), "\n") {
		s := strings.TrimSpace(line)
		if end != "" {
			if s == end {
				end = ""
			}
		} else {
			if s == "" || strings.HasPrefix(s, "#") || strings.HasPrefix(s, ";") {
				continue
			}
			if i := strings.IndexAny(s, "#;"); i >= 0 {
				s = strings.TrimSpace(s[:i])
			}
			args := strings.Fields(s)
			if len(args) == 0 {
				continue
			}
			switch args[0] {
			case "<ca>", "<cert>", "<key>", "<tls-auth>", "<tls-crypt>", "<tls-crypt-v2>":
				if len(args) != 1 {
					return nil, badConfig
				}
				end = "</" + s[1:]
			case "route", "route-ipv6", "redirect-gateway", "redirect-private", "route-nopull", "route-noexec", "resolv-retry", "register-dns", "block-outside-dns", "sndbuf", "rcvbuf", "fast-io", "mssfix", "topology":
				// No OS routes, DNS changes or OS interface in this client.
				continue
			case "allow-compression":
				if len(args) != 2 || args[1] != "no" {
					return nil, badConfig
				}
				continue
			case "tun-mtu":
				if len(args) != 2 {
					return nil, badConfig
				}
				n, ok := number(args[1], 9000)
				if !ok || n < 576 {
					return nil, badConfig
				}
				profile.mtu = n
				continue
			case "dhcp-option":
				if len(args) != 3 || args[1] != "DNS" {
					return nil, badConfig
				}
				addr, e := netip.ParseAddr(args[2])
				if e != nil || !validResolver(addr) {
					return nil, badConfig
				}
				profile.dns = append(profile.dns, addr)
				continue
			case "ignore-unknown-option":
				if len(args) != 2 || args[1] != "block-outside-dns" {
					return nil, badConfig
				}
				continue
			case "setenv":
				if len(args) != 3 || !(args[1] == "opt" && args[2] == "block-outside-dns" || args[1] == "CLIENT_CERT" && (args[2] == "0" || args[2] == "1")) {
					return nil, badConfig
				}
				continue
			case "tls-cipher":
				if len(args) != 2 || len(suites) > 0 {
					return nil, badConfig
				}
				// A TLS 1.2 allowlist must not silently become a library default.
				for suite := range strings.SplitSeq(args[1], ":") {
					switch suite {
					case "ECDHE-RSA-AES128-GCM-SHA256", "TLS-ECDHE-RSA-WITH-AES-128-GCM-SHA256":
						suites = append(suites, tls.TLS_ECDHE_RSA_WITH_AES_128_GCM_SHA256)
					case "ECDHE-RSA-AES256-GCM-SHA384", "TLS-ECDHE-RSA-WITH-AES-256-GCM-SHA384":
						suites = append(suites, tls.TLS_ECDHE_RSA_WITH_AES_256_GCM_SHA384)
					case "ECDHE-ECDSA-AES128-GCM-SHA256", "TLS-ECDHE-ECDSA-WITH-AES-128-GCM-SHA256":
						suites = append(suites, tls.TLS_ECDHE_ECDSA_WITH_AES_128_GCM_SHA256)
					case "ECDHE-ECDSA-AES256-GCM-SHA384", "TLS-ECDHE-ECDSA-WITH-AES-256-GCM-SHA384":
						suites = append(suites, tls.TLS_ECDHE_ECDSA_WITH_AES_256_GCM_SHA384)
					default:
						return nil, badConfig
					}
				}
				continue
			case "remote":
				if len(args) < 2 || len(args) > 4 {
					return nil, badConfig
				}
				if firstHost == "" {
					firstHost = strings.Trim(args[1], "[]\"'")
				}
				if len(args) == 4 {
					switch args[3] {
					case "tcp", "tcp4", "tcp6", "tcp-client", "tcp4-client", "tcp6-client", "udp", "udp4", "udp6":
					default:
						return nil, badConfig
					}
				}
			case "verify-x509-name":
				if len(args) != 3 || args[2] != "name" || identity != "" {
					return nil, badConfig
				}
				identity = strings.Trim(args[1], "\"'")
				if identity == "" || len(identity) > 255 || strings.ContainsAny(identity, "\\\"'") {
					return nil, badConfig
				}
			case "scramble", "script-security":
				return nil, badConfig
			}
			// Reject alternate spellings that can hide a directive from this pass.
			if strings.ContainsAny(args[0], "'\"\\") {
				return nil, badConfig
			}
			line = s
		}
		buf.WriteString(line)
		buf.WriteByte('\n')
	}
	if end != "" {
		return nil, badConfig
	}
	opts := ovpn.ParseOptions{InlineOnly: true, StrictDirectives: true, AllRemotes: true}
	parsed, err := ovpn.Parse(strings.NewReader(buf.String()), &opts)
	if errors.Is(err, ovpn.ErrNoServerIdentity) && identity == "" {
		// An IP literal must match an IP SAN. Bind each endpoint below.
		opts.ServerNameOverride = firstHost
		parsed, err = ovpn.Parse(strings.NewReader(buf.String()), &opts)
	}
	if err != nil {
		return nil, badConfig
	}
	cfg := parsed.Config
	tc := cfg.TLSConfig
	tc.CipherSuites = suites
	if tc.RootCAs == nil || tc.MinVersion < tls.VersionTLS12 || tc.MaxVersion != 0 && tc.MaxVersion < tc.MinVersion ||
		len(parsed.Remotes) > 16 || len(tc.Certificates) == 0 && !parsed.AuthUserPass {
		return nil, badConfig
	}
	for _, r := range parsed.Remotes {
		n, ok := number(r.Port, 65535)
		if !validHost(strings.Trim(r.Host, "[]")) || !ok || n < 1 {
			return nil, badConfig
		}
	}
	if identity != "" {
		// OpenVPN "verify-x509-name ... name" verifies the exact Subject CN,
		// not a DNS SAN. Replace Go's DNS-only matcher with complete PKIX
		// verification against the inline CA and the configured exact name.
		if tc.ServerName != identity {
			return nil, badConfig
		}
		roots := tc.RootCAs
		tc.InsecureSkipVerify = true
		tc.VerifyConnection = func(cs tls.ConnectionState) error {
			if len(cs.PeerCertificates) == 0 {
				return badConfig
			}
			leaf := cs.PeerCertificates[0]
			intermediate := x509.NewCertPool()
			for _, cert := range cs.PeerCertificates[1:] {
				intermediate.AddCert(cert)
			}
			_, err := leaf.Verify(x509.VerifyOptions{Roots: roots, Intermediates: intermediate, KeyUsages: []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth}})
			if err != nil {
				return err
			}
			if leaf.Subject.CommonName != identity {
				return x509.HostnameError{Certificate: leaf, Host: identity}
			}
			return requireServer(leaf)
		}
	} else {
		// Bind every fallback to its own host, including mixed DNS/IP lists.
		tc.ServerName, _, err = net.SplitHostPort(cfg.RemoteAddr)
		if err != nil {
			return nil, badConfig
		}
		for i, ep := range cfg.Endpoints {
			cfg.Endpoints[i].ServerName, _, err = net.SplitHostPort(ep.RemoteAddr)
			if err != nil {
				return nil, badConfig
			}
		}
		tc.VerifyConnection = func(cs tls.ConnectionState) error {
			if len(cs.VerifiedChains) == 0 || len(cs.PeerCertificates) == 0 {
				return badConfig
			}
			return requireServer(cs.PeerCertificates[0])
		}
	}
	if parsed.AuthUserPass {
		cfg.Username, cfg.Password = fields[1], fields[2]
	} else if fields[1] != "" || fields[2] != "" {
		return nil, badConfig
	}
	cfg.EndpointAttemptTimeout = 6 * time.Second
	profile.cfg = cfg
	profile.login = parsed.AuthUserPass
	return profile, nil
}

func requireServer(leaf *x509.Certificate) error {
	for _, u := range leaf.ExtKeyUsage {
		if u == x509.ExtKeyUsageServerAuth {
			return nil
		}
	}
	return x509.CertificateInvalidError{Cert: leaf, Reason: x509.IncompatibleUsage}
}
func validResolver(ip netip.Addr) bool {
	return ip.IsGlobalUnicast() && ip.Zone() == "" && !ip.Is4In6()
}

func openNetwork(p *openProfile, reply ov.PushReply) (*config, error) {
	c := &config{mtu: reply.MTU}
	if c.mtu == 0 {
		c.mtu = 1400
	}
	if p.mtu > 0 {
		c.mtu = min(c.mtu, p.mtu)
	} else {
		// Leave room for the outer IP, transport and OpenVPN headers.
		c.mtu = min(c.mtu, 1400)
	}
	if c.mtu < 576 || c.mtu > 9000 {
		return nil, badConfig
	}
	// Routes live entirely inside this per-profile IP stack. All destination
	// traffic goes to the server, even without redirect-gateway.
	for _, a := range []netip.Addr{reply.LocalIP, reply.LocalIP6.Addr()} {
		if !a.IsValid() {
			continue
		}
		if !validResolver(a) || a.Is6() && c.mtu < 1280 {
			return nil, badConfig
		}
		c.addresses = append(c.addresses, a)
		c.routes = append(c.routes, netip.PrefixFrom(a, 0).Masked())
	}
	if len(c.addresses) == 0 {
		return nil, badConfig
	}
	dns := p.dns
	if len(dns) == 0 {
		dns = reply.DNS
	}
	for _, ip := range dns {
		if validResolver(ip) && c.allows(ip) && len(c.dns) < 6 {
			c.dns = append(c.dns, ip)
		}
	}
	return c, nil
}

func dialOpen(ctx context.Context, raw string) (*tunnel, error) {
	p, err := parseOpen(raw)
	if err != nil {
		return nil, err
	}
	if p.login && (p.cfg.Username == "" || p.cfg.Password == "") {
		return nil, ov.ErrAuthFailed
	}
	client, err := ov.Dial(ctx, p.cfg)
	if err != nil {
		return nil, err
	}
	c, err := openNetwork(p, client.PushedOptions())
	if err != nil {
		client.Close()
		return nil, err
	}
	nic, stack, err := netstack.CreateNetTUN(c.addresses, c.dns, c.mtu)
	if err != nil {
		client.Close()
		return nil, err
	}
	<-nic.Events()
	return &tunnel{profile: c, stack: stack, pipe: bridgePackets(nic, client.Tunnel(), client.Close)}, nil
}

// A tun.Device read corresponds to exactly one IP packet. A stream copy
// would split or merge datagrams. The OpenVPN library owns TLS and rekeys.
type packetPipe struct {
	ctx  context.Context
	stop func()
}

func bridgePackets(nic tun.Device, wire net.Conn, shutdown func() error) *packetPipe {
	ctx, cancel := context.WithCancel(context.Background())
	rxDone, txDone := make(chan struct{}), make(chan struct{})
	go func() {
		defer close(rxDone)
		defer cancel()
		b := make([]byte, 65536)
		for {
			n, e := wire.Read(b)
			if e != nil {
				return
			}
			if n == 0 || b[0]>>4 != 4 && b[0]>>4 != 6 {
				continue
			}
			if _, e = nic.Write([][]byte{b[:n]}, 0); e != nil {
				return
			}
		}
	}()
	go func() {
		defer close(txDone)
		b := [][]byte{make([]byte, 65536)}
		size := []int{0}
		for {
			if _, e := nic.Read(b, size, 0); e != nil {
				cancel()
				return
			}
			// Drain the NIC until it closes so shutdown cannot block a writer.
			if ctx.Err() != nil {
				continue
			}
			if _, e := wire.Write(b[0][:size[0]]); e != nil {
				cancel()
			}
		}
	}()
	return &packetPipe{ctx: ctx, stop: sync.OnceFunc(func() {
		cancel()
		shutdown()
		<-rxDone
		nic.Close()
		<-txDone
	})}
}
