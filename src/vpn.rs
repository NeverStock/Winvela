// No per-system tunnel or proxy. Supply one connected stream (and, for RDP,
// a connected pair of datagram sockets) to the selected session.
use crate::library::{self, Ret, Secret};
use std::{
    ffi::{c_char, CStr, CString},
    net::{TcpListener, TcpStream},
    os::{fd::AsRawFd, unix::net::UnixDatagram},
    sync::{
        atomic::{AtomicBool, Ordering},
        Mutex,
    },
    time::Duration,
};
extern "C" {
    fn wv_vpn_validate(raw: *const u8, n: i32) -> i32;
    fn wv_vpn_new() -> u64;
    fn wv_vpn_open(
        id: u64,
        raw: *const u8,
        n: i32,
        host: *const c_char,
        port: i32,
        tcp: i32,
        udp: i32,
    ) -> i32;
    fn wv_vpn_cancel(id: u64);
    fn wv_vpn_free(id: u64);
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind {
    WireGuard,
    AmneziaWG,
    OpenVpn,
    OpenVpnLogin,
}
pub fn validate(bytes: &[u8]) -> Ret<Kind> {
    match unsafe { wv_vpn_validate(bytes.as_ptr(), bytes.len() as i32) } {
        1 => Ok(Kind::WireGuard),
        2 => Ok(Kind::AmneziaWG),
        3 => Ok(Kind::OpenVpn),
        4 => Ok(Kind::OpenVpnLogin),
        -6 => Err("error.ovpnConfig".into()),
        _ => Err("error.vpnConfig".into()),
    }
}
struct Flow(u64);
impl Drop for Flow {
    fn drop(&mut self) {
        unsafe { wv_vpn_free(self.0) }
    }
}
impl Flow {
    fn new() -> Self {
        Self(unsafe { wv_vpn_new() })
    }
    fn open(&self, raw: Secret, host: *const c_char, port: u16, tcp: i32, udp: i32) -> Ret<()> {
        let code = unsafe {
            wv_vpn_open(
                self.0,
                raw.as_ptr(),
                raw.len() as i32,
                host,
                port.into(),
                tcp,
                udp,
            )
        };
        Err(match code {
            0 => return Ok(()),
            -3 => "error.vpnDNS",
            -4 => "error.vpnRoute",
            -5 => "error.vpnTarget",
            -7 => "error.ovpnAuth",
            -8 => "error.ovpnCert",
            _ => "error.vpnConnect",
        }
        .into())
    }
}
pub struct Sockets {
    pub tcp: TcpStream,
    pub udp: Option<UnixDatagram>,
}

// The consumers expect real TCP sockets (including options and event handles).
// Accept only our own matching loopback endpoint, then close the listener
// before initiating any VPN traffic. The datagram pair has no network address.
fn pair() -> std::io::Result<(TcpStream, TcpStream)> {
    let l = TcpListener::bind(("127.0.0.1", 0))?;
    let a = TcpStream::connect_timeout(&l.local_addr()?, Duration::from_secs(1))?;
    l.set_nonblocking(true)?;
    let mut wait = libc::pollfd {
        fd: l.as_raw_fd(),
        events: libc::POLLIN,
        revents: 0,
    };
    if unsafe { libc::poll(&mut wait, 1, 1000) } != 1 {
        return Err(std::io::ErrorKind::TimedOut.into());
    }
    let (b, peer) = l.accept()?;
    if peer != a.local_addr()? || a.peer_addr()? != b.local_addr()? {
        return Err(std::io::ErrorKind::PermissionDenied.into());
    }
    a.set_nodelay(true)?;
    b.set_nodelay(true)?;
    a.set_write_timeout(Some(Duration::from_secs(4)))?;
    Ok((a, b))
}
#[derive(Default)]
pub struct Route {
    active: Mutex<Option<u64>>,
    sockets: Mutex<Option<Sockets>>,
}
impl Route {
    pub fn cancel(&self) {
        if let Some(id) = *self.active.lock().unwrap() {
            unsafe { wv_vpn_cancel(id) }
        }
    }
    pub fn take(&self) -> Ret<Sockets> {
        self.sockets
            .lock()
            .unwrap()
            .take()
            .ok_or_else(|| "error.vpnConnect".into())
    }
    pub fn run(
        &self,
        raw: Secret,
        host: &str,
        port: u16,
        udp: bool,
        stop: &AtomicBool,
        work: impl FnOnce() -> Ret<()>,
    ) -> Ret<()> {
        let error = "error.vpnConnect";
        let host = CString::new(host).map_err(|_| error)?;
        let (tcp, local) = pair().map_err(|_| error)?;
        let (client, server) = if udp {
            let (a, b) = UnixDatagram::pair().map_err(|_| error)?;
            (Some(a), Some(b))
        } else {
            (None, None)
        };
        let flow = Flow::new();
        *self.active.lock().unwrap() = Some(flow.0);
        let result = (|| {
            if stop.load(Ordering::Acquire) {
                return Ok(());
            }
            flow.open(
                raw,
                host.as_ptr(),
                port,
                local.as_raw_fd(),
                server.as_ref().map_or(-1, AsRawFd::as_raw_fd),
            )?;
            drop(local);
            drop(server);
            if stop.load(Ordering::Acquire) {
                return Ok(());
            }
            *self.sockets.lock().unwrap() = Some(Sockets { tcp, udp: client });
            work()
        })();
        self.active.lock().unwrap().take();
        self.sockets.lock().unwrap().take();
        result
    }
}

#[no_mangle]
pub unsafe extern "C" fn vc_vpn_probe(id: *const c_char) -> *mut c_char {
    crate::reply(|| {
        if id.is_null() {
            return Err("error.vpnMissing".into());
        }
        let key = CStr::from_ptr(id)
            .to_str()
            .map_err(|_| "error.vpnMissing")?;
        let raw = library::vpn::load(key)?;
        Flow::new().open(raw, std::ptr::null(), 0, -1, -1)?;
        Ok(serde_json::json!({}))
    })
}
