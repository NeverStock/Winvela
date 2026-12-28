package main

import (
	"context"
	"crypto/sha256"
	"io"
	"net"
	"net/netip"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/amnezia-vpn/amneziawg-go/conn"
	"github.com/amnezia-vpn/amneziawg-go/device"
	"github.com/amnezia-vpn/amneziawg-go/tun/netstack"
)

type tunnel struct {
	dev         *device.Device
	pipe        *packetPipe
	stack       *netstack.Net
	profile     *config
	refs        int
	fingerprint [32]byte
}

func create(ctx context.Context, c *config, online bool) (*tunnel, error) {
	settings, e := c.settings(ctx, online)
	if e != nil {
		return nil, e
	}
	return configured(c, settings, online)
}
func configured(c *config, settings string, online bool) (*tunnel, error) {
	nic, stack, e := netstack.CreateNetTUN(c.addresses, c.dns, c.mtu)
	if e != nil {
		return nil, e
	}
	// Consume the synthetic 'up' event. In particular, validation must not
	// bind a UDP port or transmit a persistent keepalive.
	<-nic.Events()
	d := device.NewDevice(nic, conn.NewStdNetBind(), device.NewLogger(device.LogLevelSilent, ""))
	if e = d.IpcSet(settings); e != nil {
		d.Close()
		return nil, badConfig
	}
	for _, p := range c.peers {
		if d.LookupPeer(p.key) == nil {
			d.Close()
			return nil, badConfig
		}
	}
	c.device = ""
	for i := range c.peers {
		c.peers[i].options = ""
	}
	if online {
		if e = d.Up(); e != nil {
			d.Close()
			return nil, e
		}
	}
	return &tunnel{dev: d, stack: stack, profile: c}, nil
}

// Serialize handshakes and last-close per identity. Other profiles, including
// the same private subnet on a different VPN, never wait on network I/O.
var pool = struct {
	sync.Mutex
	active map[[32]byte]*tunnel
	busy   map[[32]byte]chan struct{}
}{active: make(map[[32]byte]*tunnel), busy: make(map[[32]byte]chan struct{})}

func acquire(ctx context.Context, raw string) (*tunnel, error) {
	id := sha256.Sum256([]byte(raw))
	for {
		pool.Lock()
		if t := pool.active[id]; t != nil {
			if t.pipe != nil && t.pipe.ctx.Err() != nil {
				pool.Unlock()
				return nil, net.ErrClosed
			}
			t.refs++
			pool.Unlock()
			return t, nil
		}
		if waiting := pool.busy[id]; waiting != nil {
			pool.Unlock()
			select {
			case <-ctx.Done():
				return nil, ctx.Err()
			case <-waiting:
				continue
			}
		}
		pool.busy[id] = make(chan struct{})
		pool.Unlock()
		break
	}
	var t *tunnel
	var err error
	if strings.HasPrefix(raw, openPrefix) {
		t, err = dialOpen(ctx, raw)
	} else {
		var c *config
		c, err = parse(raw)
		if err == nil {
			t, err = create(ctx, c, true)
		}
	}
	pool.Lock()
	defer pool.Unlock()
	close(pool.busy[id])
	delete(pool.busy, id)
	if err != nil {
		return nil, err
	}
	t.refs = 1
	t.fingerprint = id
	pool.active[id] = t
	return t, nil
}
func (t *tunnel) release() {
	pool.Lock()
	t.refs--
	if t.refs != 0 {
		pool.Unlock()
		return
	}
	id := t.fingerprint
	delete(pool.active, id)
	pool.busy[id] = make(chan struct{})
	pool.Unlock()
	if t.pipe != nil {
		t.pipe.stop()
	} else {
		t.dev.Close()
	}
	pool.Lock()
	close(pool.busy[id])
	delete(pool.busy, id)
	pool.Unlock()
}

func (t *tunnel) dial(ctx context.Context, host string, port uint16) (net.Conn, netip.AddrPort, int) {
	c := t.profile
	var targets []netip.AddrPort
	if a, e := netip.ParseAddr(host); e == nil {
		if c.allows(a) {
			targets = append(targets, netip.AddrPortFrom(a, port))
		}
	} else {
		if !validHost(host) || len(c.dns) == 0 {
			return nil, netip.AddrPort{}, -3
		}
		// Never use getaddrinfo for a destination. netstack owns both DNS and data.
		hosts, e := t.stack.LookupContextHost(ctx, strings.TrimSuffix(host, "."))
		if e != nil || len(hosts) == 0 {
			return nil, netip.AddrPort{}, -3
		}
		for _, s := range hosts {
			if a, e := netip.ParseAddr(s); e == nil && c.allows(a) {
				targets = append(targets, netip.AddrPortFrom(a, port))
			}
		}
	}
	if len(targets) == 0 {
		return nil, netip.AddrPort{}, -4
	}
	for _, to := range targets {
		timeout := 10 * time.Second
		if len(targets) > 1 {
			timeout = 5 * time.Second
		}
		attempt, cancel := context.WithTimeout(ctx, timeout)
		tcp, e := t.stack.DialContextTCPAddrPort(attempt, to)
		cancel()
		if e == nil {
			return tcp, to, 0
		}
		if ctx.Err() != nil {
			break
		}
	}
	return nil, netip.AddrPort{}, -5
}

// IpcGet contains key material. Consume it locally, never log or return it.
func (t *tunnel) probe(ctx context.Context) bool {
	if t.pipe != nil {
		// Dial already authenticated this OpenVPN session and received a PUSH_REPLY.
		return ctx.Err() == nil && t.pipe.ctx.Err() == nil
	}
	started := time.Now()
	for _, p := range t.profile.peers {
		if peer := t.dev.LookupPeer(p.key); peer != nil {
			_ = peer.SendHandshakeInitiation(false)
		}
	}
	tick := time.NewTicker(200 * time.Millisecond)
	defer tick.Stop()
	for {
		select {
		case <-ctx.Done():
			return false
		case <-tick.C:
			state, _ := t.dev.IpcGet()
			var sec int64
			for _, s := range strings.Split(state, "\n") {
				if v, ok := strings.CutPrefix(s, "last_handshake_time_sec="); ok {
					sec, _ = strconv.ParseInt(v, 10, 64)
				}
				if v, ok := strings.CutPrefix(s, "last_handshake_time_nsec="); ok {
					ns, _ := strconv.ParseInt(v, 10, 64)
					// A concurrent session may have just initialized this same device.
					if time.Unix(sec, ns).After(started.Add(-6 * time.Second)) {
						return true
					}
				}
			}
		}
	}
}

// Each stream and datagram pair belongs to just one client. No local proxy,
// route change, public listener, or fallback connection to the remote host.
type flow struct {
	ctx    context.Context
	cancel context.CancelFunc
	t      *tunnel
	wg     sync.WaitGroup
	detach func() bool
}

func newFlow() *flow {
	ctx, cancel := context.WithCancel(context.Background())
	return &flow{ctx: ctx, cancel: cancel}
}
func (f *flow) attach(t *tunnel) {
	f.t = t
	if t.pipe != nil {
		f.detach = context.AfterFunc(t.pipe.ctx, f.cancel)
	}
}
func (f *flow) close() {
	f.cancel()
	f.wg.Wait()
	if f.detach != nil {
		f.detach()
	}
	if f.t != nil {
		f.t.release()
	}
}
func (f *flow) link(a, b net.Conn, datagrams bool) {
	stop := context.AfterFunc(f.ctx, func() { a.Close(); b.Close() })
	transfer := func(dst, src net.Conn) {
		defer f.wg.Done()
		if datagrams {
			buf := make([]byte, 65536)
			for {
				n, e := src.Read(buf)
				if e != nil {
					break
				}
				if _, e = dst.Write(buf[:n]); e != nil {
					break
				}
			}
		} else {
			_, _ = io.Copy(dst, src)
		}
		if stop() {
			a.Close()
			b.Close()
		}
		if !datagrams {
			f.cancel()
		}
	}
	f.wg.Add(2)
	go transfer(a, b)
	go transfer(b, a)
}
