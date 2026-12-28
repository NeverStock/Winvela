// A deliberately restricted client configuration. No shell, file includes,
// OS DNS settings, routes or external configuration utilities.
package main

import (
	"context"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"fmt"
	"net"
	"net/netip"
	"strconv"
	"strings"
	"unicode/utf8"
)

var badConfig = errors.New("invalid VPN profile")

type config struct {
	addresses, dns []netip.Addr
	routes         []netip.Prefix
	mtu            int
	awg            bool
	device         string
	peers          []peer
}
type peer struct {
	key               [32]byte
	endpoint, options string
}

func key(s string) (k [32]byte, ok bool) {
	b, e := base64.StdEncoding.Strict().DecodeString(s)
	if e != nil || len(b) != 32 {
		return
	}
	copy(k[:], b)
	return k, k != [32]byte{}
}
func number(s string, max int) (int, bool) {
	n, e := strconv.ParseUint(s, 10, 32)
	return int(n), e == nil && n <= uint64(max)
}
func validHost(h string) bool {
	if a, e := netip.ParseAddr(h); e == nil {
		return a.Zone() == "" && !a.IsUnspecified() && !a.IsMulticast()
	}
	if len(h) > 253 {
		return false
	}
	for _, l := range strings.Split(strings.TrimSuffix(h, "."), ".") {
		if l == "" || len(l) > 63 || l[0] == '-' || l[len(l)-1] == '-' {
			return false
		}
		for _, c := range l {
			if !(c >= '0' && c <= '9' || c >= 'A' && c <= 'Z' || c >= 'a' && c <= 'z' || c == '-') {
				return false
			}
		}
	}
	return true
}

// Bound every variable-length field before handing it to the upstream parser.
func validPacket(s string) bool {
	total := 0
	for s != "" {
		tag, rest, ok := strings.Cut(s, ">")
		if !ok || !strings.HasPrefix(tag, "<") {
			return false
		}
		f := strings.Fields(tag[1:])
		if len(f) < 1 || len(f) > 2 {
			return false
		}
		switch f[0] {
		case "t":
			if len(f) != 1 {
				return false
			}
			total += 8
		case "r", "rc", "rd":
			if len(f) != 2 {
				return false
			}
			n, ok := number(f[1], 1400)
			if !ok || n == 0 {
				return false
			}
			total += n
		case "b":
			if len(f) != 2 {
				return false
			}
			b, e := hex.DecodeString(strings.TrimPrefix(f[1], "0x"))
			if e != nil {
				return false
			}
			total += len(b)
		default:
			return false
		}
		s = strings.TrimSpace(rest)
	}
	return total > 0 && total <= 1450
}
func parse(raw string) (*config, error) {
	if len(raw) > 8188 || !utf8.ValidString(raw) || strings.ContainsRune(raw, 0) {
		return nil, badConfig
	}
	var parts []map[string]string
	for _, row := range strings.Split(strings.TrimPrefix(raw, "\ufeff"), "\n") {
		line, _, _ := strings.Cut(row, "#")
		line = strings.TrimSpace(line)
		if line == "" || strings.HasPrefix(line, ";") {
			continue
		}
		if strings.EqualFold(line, "[Interface]") && len(parts) == 0 || strings.EqualFold(line, "[Peer]") && len(parts) > 0 {
			parts = append(parts, make(map[string]string))
			continue
		}
		field, v, ok := strings.Cut(line, "=")
		field = strings.ToLower(strings.TrimSpace(field))
		v = strings.TrimSpace(v)
		if len(parts) == 0 || !ok || strings.ContainsRune(v, '\r') {
			return nil, badConfig
		}
		m := parts[len(parts)-1]
		if _, dup := m[field]; dup {
			if field != "address" && field != "dns" && field != "allowedips" {
				return nil, badConfig
			}
			v = m[field] + "," + v
		}
		m[field] = v
	}
	if len(parts) < 2 {
		return nil, badConfig
	}
	c := &config{mtu: 1380}
	m := parts[0]
	priv, ok := key(m["privatekey"])
	if !ok {
		return nil, badConfig
	}
	c.device = fmt.Sprintf("private_key=%x\n", priv)
	nums := map[string]int{}
	for k, v := range m {
		switch k {
		case "privatekey":
		case "mtu", "listenport":
			n, ok := number(v, 65535)
			if !ok {
				return nil, badConfig
			}
			if k == "mtu" {
				if n < 576 || n > 9000 {
					return nil, badConfig
				}
				c.mtu = n
			} else if n != 0 {
				c.device += fmt.Sprintf("listen_port=%d\n", n)
			}
		case "address", "dns":
			for _, s := range strings.Split(v, ",") {
				s = strings.TrimSpace(s)
				a, e := netip.ParseAddr(s)
				if e != nil && k == "address" {
					p, err := netip.ParsePrefix(s)
					a, e = p.Addr(), err
				}
				if e != nil || a.Zone() != "" || a.IsUnspecified() || a.IsMulticast() || a.Is4In6() {
					return nil, badConfig
				}
				if k == "address" {
					for _, existing := range c.addresses {
						if existing == a {
							return nil, badConfig
						}
					}
					c.addresses = append(c.addresses, a)
				} else {
					c.dns = append(c.dns, a)
				}
			}
		case "jc", "jmin", "jmax", "s1", "s2", "s3", "s4":
			n, ok := number(v, 1500)
			if !ok || k == "jc" && n > 128 {
				return nil, badConfig
			}
			nums[k] = n
			c.awg = true
			if n > 0 {
				c.device += fmt.Sprintf("%s=%d\n", k, n)
			}
		case "h1", "h2", "h3", "h4":
			parts := strings.Split(v, "-")
			if len(parts) > 2 {
				return nil, badConfig
			}
			start, e := strconv.ParseUint(parts[0], 10, 32)
			if e != nil {
				return nil, badConfig
			}
			if len(parts) == 2 {
				end, e := strconv.ParseUint(parts[1], 10, 32)
				if e != nil || end < start || end-start >= 1<<32-1 {
					return nil, badConfig
				}
			}
			c.awg = true
			c.device += k + "=" + v + "\n"
		case "i1", "i2", "i3", "i4", "i5":
			if v == "" {
				continue
			}
			if !validPacket(v) {
				return nil, badConfig
			}
			c.awg = true
			c.device += k + "=" + v + "\n"
		default:
			return nil, badConfig
		}
	}
	if len(c.addresses) == 0 || nums["jc"] > 0 && (nums["jmin"] == 0 || nums["jmax"] < nums["jmin"]) {
		return nil, badConfig
	}
	seen := map[[32]byte]bool{}
	routes := map[netip.Prefix]bool{}
	for _, m := range parts[1:] {
		pk, ok := key(m["publickey"])
		if !ok || seen[pk] {
			return nil, badConfig
		}
		seen[pk] = true
		h, port, e := net.SplitHostPort(m["endpoint"])
		p, ok := number(port, 65535)
		if e != nil || !ok || p == 0 || !validHost(h) || m["allowedips"] == "" {
			return nil, badConfig
		}
		peer := peer{key: pk, endpoint: m["endpoint"]}
		for k, v := range m {
			switch k {
			case "publickey", "endpoint":
			case "presharedkey":
				ps, ok := key(v)
				if !ok {
					return nil, badConfig
				}
				peer.options += fmt.Sprintf("preshared_key=%x\n", ps)
			case "persistentkeepalive":
				if v == "off" {
					continue
				}
				n, ok := number(v, 65535)
				if !ok {
					return nil, badConfig
				}
				peer.options += fmt.Sprintf("persistent_keepalive_interval=%d\n", n)
			case "allowedips":
				for _, s := range strings.Split(v, ",") {
					prefix, e := netip.ParsePrefix(strings.TrimSpace(s))
					if e != nil || prefix.Addr().Is4In6() || routes[prefix.Masked()] {
						return nil, badConfig
					}
					prefix = prefix.Masked()
					routes[prefix] = true
					c.routes = append(c.routes, prefix)
					peer.options += "allowed_ip=" + prefix.String() + "\n"
				}
			default:
				return nil, badConfig
			}
		}
		c.peers = append(c.peers, peer)
	}
	return c, nil
}
func (c *config) allows(a netip.Addr) bool {
	if !a.IsValid() || a.Zone() != "" || a.IsUnspecified() || a.IsMulticast() || a.IsLoopback() {
		return false
	}
	for _, local := range c.addresses {
		if local == a {
			return false
		}
	}
	for _, r := range c.routes {
		if r.Contains(a) {
			return true
		}
	}
	return false
}

// The public endpoint is the only name resolved outside the tunnel.
// Validation uses a placeholder endpoint and never sends network traffic.
func (c *config) settings(ctx context.Context, online bool) (string, error) {
	var b strings.Builder
	b.WriteString(c.device)
	for _, p := range c.peers {
		addr := "127.0.0.1:1"
		if online {
			h, port, _ := net.SplitHostPort(p.endpoint)
			addrs, e := net.DefaultResolver.LookupNetIP(ctx, "ip", h)
			if e != nil || len(addrs) == 0 {
				return "", badConfig
			}
			addr = net.JoinHostPort(addrs[0].Unmap().String(), port)
		}
		fmt.Fprintf(&b, "public_key=%x\nendpoint=%s\n%s", p.key, addr, p.options)
	}
	b.WriteByte('\n')
	return b.String(), nil
}
