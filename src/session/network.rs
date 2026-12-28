//! Shared direct TCP setup and local wakeups for VNC and SSH workers.
use super::Shared;
use crate::library::Ret;
use std::{
    io::Write,
    net::{TcpStream, ToSocketAddrs},
    os::{fd::AsRawFd, unix::net::UnixStream},
    sync::{atomic::Ordering::Acquire, Mutex},
    time::{Duration, Instant},
};

const CLOSED: &str = "error.closed";

// The Swift entry point does not install the Rust runtime's SIGPIPE handler.
// A disconnect on either socket must only fail that particular write.
pub(super) fn no_sigpipe(socket: &impl AsRawFd) -> Ret<()> {
    let enabled: libc::c_int = 1;
    let result = unsafe {
        libc::setsockopt(
            socket.as_raw_fd(),
            libc::SOL_SOCKET,
            libc::SO_NOSIGPIPE,
            std::ptr::addr_of!(enabled).cast(),
            std::mem::size_of_val(&enabled) as libc::socklen_t,
        )
    };
    if result != 0 {
        return Err(CLOSED.into());
    }
    Ok(())
}

#[derive(Default)]
pub(super) struct Wake(pub(super) Mutex<Option<UnixStream>>, Mutex<Option<TcpStream>>);
impl Wake {
    pub(super) fn watch(&self, socket: &TcpStream) -> Ret<()> {
        *self.1.lock().unwrap() = Some(socket.try_clone().map_err(|_| CLOSED)?);
        Ok(())
    }
    pub(super) fn interrupt(&self) {
        if let Some(socket) = self.1.lock().unwrap().take() {
            let _ = socket.shutdown(std::net::Shutdown::Both);
        }
    }
    pub(super) fn signal(&self) {
        if let Some(mut w) = self.0.lock().unwrap().as_ref() {
            // Nonblocking. A full buffer already guarantees a wakeup.
            let _ = w.write(&[1]);
        }
    }
}

pub(super) fn connect(shared: &Shared) -> Ret<TcpStream> {
    if let Some(route)=&shared.vpn {
        let tcp=route.take()?.tcp;
        no_sigpipe(&tcp)?;
        return Ok(tcp);
    }
    let deadline = Instant::now() + Duration::from_secs(10);
    let addrs = (shared.host.as_str(), shared.port)
        .to_socket_addrs()
        .map_err(|_| "error.dns")?;
    for addr in addrs {
        if shared.stop.load(Acquire) || Instant::now() >= deadline {
            break;
        }
        let timeout = deadline
            .saturating_duration_since(Instant::now())
            .min(Duration::from_secs(4));
        if let Ok(tcp) = TcpStream::connect_timeout(&addr, timeout) {
            no_sigpipe(&tcp)?;
            tcp.set_nodelay(true).map_err(|_| CLOSED)?;
            tcp.set_write_timeout(Some(Duration::from_secs(4)))
                .map_err(|_| CLOSED)?;
            return Ok(tcp);
        }
    }
    Err("error.connect".into())
}
