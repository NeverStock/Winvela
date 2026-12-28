//! RFB 3.3/3.7/3.8 (RFC 6143). The worker owns the transport and
//! decoder. A local socket wakes it for input even during a partial frame.
mod framebuffer;
mod input;
#[cfg(test)]
mod tests;

use super::{
    network::{connect, no_sigpipe},
    Profile, Shared, State,
};
use crate::library::Ret;
use framebuffer::Desktop;
use input::Input;
use std::{
    io::{self, BufReader, Read, Write},
    net::TcpStream,
    os::{fd::AsRawFd, unix::net::UnixStream},
    sync::atomic::Ordering::Acquire,
    time::{Duration, Instant},
};
use zeroize::Zeroizing;

const INVALID: &str = "error.vncProtocol";
const CLOSED: &str = "error.closed";
const AUTH: &str = "error.vncAuth";

enum Link {
    Direct(TcpStream),
    Ssh(ssh2::Session, ssh2::Channel),
}

impl Write for Link {
    fn write(&mut self, bytes: &[u8]) -> io::Result<usize> {
        match self {
            Self::Direct(tcp) => tcp.write(bytes),
            Self::Ssh(ssh, channel) => {
                // Small RFB requests must finish before reading again. The
                // worker owns both objects and shutdown interrupts this wait.
                ssh.set_blocking(true);
                let result = channel.write(bytes);
                ssh.set_blocking(false);
                result
            }
        }
    }
    fn flush(&mut self) -> io::Result<()> { Ok(()) }
}

struct Wire<'a> {
    shared: &'a Shared,
    link: Link,
    wake: UnixStream,
    input: Input,
    handshake: Option<Instant>,
}
impl Drop for Wire<'_> {
    fn drop(&mut self) {
        // Withdraw the sender before the read end is dropped, including on
        // failed logins. A late stop or key event can now safely do nothing.
        self.shared
            .io_wake
            .as_ref()
            .unwrap()
            .0
            .lock()
            .unwrap()
            .take();
    }
}
impl Read for Wire<'_> {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        loop {
            if self.shared.stop.load(Acquire) {
                return Ok(0);
            }
            let timeout = match self.handshake {
                Some(end) => {
                    let ms = end.saturating_duration_since(Instant::now()).as_millis();
                    if ms == 0 {
                        return Err(io::ErrorKind::TimedOut.into());
                    }
                    ms as i32
                }
                None => -1,
            };
            let watch = |fd| libc::pollfd {
                fd,
                events: libc::POLLIN,
                revents: 0,
            };
            let socket = match &mut self.link {
                Link::Direct(tcp) => watch(tcp.as_raw_fd()),
                Link::Ssh(ssh, channel) => {
                    // libssh2 may already hold decrypted data even when the
                    // network socket is idle. Poll only after WouldBlock.
                    if self.handshake.is_none() {
                        let events = std::mem::take(&mut *self.shared.queue.lock().unwrap());
                        if !events.is_empty() {
                            self.input.send(&mut self.link, events)?;
                            continue;
                        }
                    }
                    match channel.read(buf) {
                        Err(e) if e.kind() == io::ErrorKind::WouldBlock => {}
                        result => return result,
                    }
                    let mut fd = watch(ssh.as_raw_fd());
                    match ssh.block_directions() {
                        ssh2::BlockDirections::Outbound => fd.events = libc::POLLOUT,
                        ssh2::BlockDirections::Both => fd.events |= libc::POLLOUT,
                        _ => {}
                    }
                    fd
                }
            };
            let mut fds = [socket, watch(self.wake.as_raw_fd())];
            // Both descriptors are owned by this worker for the entire poll.
            let n = unsafe { libc::poll(fds.as_mut_ptr(), 2, timeout) };
            if n < 0 {
                return Err(io::Error::last_os_error());
            }
            if n == 0 {
                return Err(io::ErrorKind::TimedOut.into());
            }
            if fds[1].revents != 0 {
                if self.wake.read(&mut [0; 2048])? == 0 || self.shared.stop.load(Acquire) {
                    return Ok(0);
                }
                if self.handshake.is_none() {
                    let events = std::mem::take(&mut *self.shared.queue.lock().unwrap());
                    self.input.send(&mut self.link, events)?;
                }
            }
            if fds[0].revents != 0 {
                if let Link::Direct(tcp) = &mut self.link { return tcp.read(buf); }
            }
        }
    }
}

fn read<const N: usize>(r: &mut impl Read) -> Ret<[u8; N]> {
    let mut b = [0; N];
    r.read_exact(&mut b).map_err(|_| CLOSED)?;
    Ok(b)
}
fn word(r: &mut impl Read) -> Ret<usize> {
    Ok(u16::from_be_bytes(read(r)?) as usize)
}
fn skip(r: &mut impl Read, count: usize) -> Ret<()> {
    if count > 1024 * 1024 {
        return Err(INVALID.into());
    }
    let mut left = count;
    let mut buf = [0; 4096];
    while left > 0 {
        let n = left.min(buf.len());
        r.read_exact(&mut buf[..n]).map_err(|_| CLOSED)?;
        left -= n;
    }
    Ok(())
}

pub(crate) fn validate_vnc_password(password: &str) -> Ret<()> {
    // Do not silently truncate a longer password or split a multibyte character.
    if !(1..=8).contains(&password.len()) || !password.bytes().all(|c| (32..=126).contains(&c)) {
        return Err("error.vncPassword".into());
    }
    Ok(())
}

// Standard VNC Authentication (security type 2), using macOS CommonCrypto.
// Only the challenge response is sent. VNCAuth does not encrypt the session.
fn response(password: &str, challenge: [u8; 16]) -> Ret<Zeroizing<[u8; 16]>> {
    extern "C" {
        fn CCCrypt(
            op: u32,
            alg: u32,
            options: u32,
            key: *const u8,
            key_len: usize,
            iv: *const u8,
            data: *const u8,
            len: usize,
            out: *mut u8,
            capacity: usize,
            written: *mut usize,
        ) -> i32;
    }
    validate_vnc_password(password)?;
    let mut key = Zeroizing::new([0u8; 8]);
    for (dst, byte) in key.iter_mut().zip(password.bytes()) {
        *dst = byte.reverse_bits();
    }
    let mut out = Zeroizing::new([0u8; 16]);
    let mut written = 0;
    // kCCEncrypt, kCCAlgorithmDES, kCCOptionECBMode. Two whole blocks, no padding.
    let status = unsafe {
        CCCrypt(
            0,
            1,
            2,
            key.as_ptr(),
            key.len(),
            std::ptr::null(),
            challenge.as_ptr(),
            challenge.len(),
            out.as_mut_ptr(),
            out.len(),
            &mut written,
        )
    };
    if status != 0 || written != out.len() {
        return Err(AUTH.into());
    }
    Ok(out)
}

fn negotiate(stream: &mut BufReader<Wire<'_>>, password: &str) -> Ret<Desktop> {
    let banner = read::<12>(stream)?;
    if &banner[..8] != b"RFB 003."
        || banner[11] != b'\n'
        || !banner[8..11].iter().all(u8::is_ascii_digit)
    {
        return Err(INVALID.into());
    }
    let minor = &banner[8..11];
    let version = if minor >= b"008" {
        b"RFB 003.008\n"
    } else if minor == b"007" {
        b"RFB 003.007\n"
    } else if minor >= b"003" {
        b"RFB 003.003\n"
    } else {
        return Err(INVALID.into());
    };
    stream
        .get_mut()
        .link
        .write_all(version)
        .map_err(|_| CLOSED)?;
    if version == b"RFB 003.003\n" {
        if u32::from_be_bytes(read(stream)?) != 2 {
            return Err(AUTH.into());
        }
    } else {
        let [count] = read(stream)?;
        let mut types = [0u8; 255];
        let offered = &mut types[..count as usize];
        stream.read_exact(offered).map_err(|_| CLOSED)?;
        if !offered.contains(&2) {
            return Err(AUTH.into());
        }
        stream.get_mut().link.write_all(&[2]).map_err(|_| CLOSED)?;
    }
    let reply = response(password, read(stream)?)?;
    stream
        .get_mut()
        .link
        .write_all(&*reply)
        .map_err(|_| CLOSED)?;
    if u32::from_be_bytes(read(stream)?) != 0 {
        return Err(AUTH.into());
    }
    // Shared mode leaves other viewers connected.
    stream.get_mut().link.write_all(&[1]).map_err(|_| CLOSED)?;
    let desktop = Desktop::new(word(stream)?, word(stream)?)?;
    skip(stream, 16)?; // default pixel format
    let name_len = u32::from_be_bytes(read(stream)?);
    skip(stream, name_len as usize)?;

    // SetPixelFormat: 32-bit little-endian true colour, RGBX for Metal.
    let tcp = &mut stream.get_mut().link;
    tcp.write_all(&[
        0, 0, 0, 0, 32, 24, 0, 1, 0, 255, 0, 255, 0, 255, 0, 8, 16, 0, 0, 0,
    ])
    .map_err(|_| CLOSED)?;
    let encodings = [1i32, 5, 0, -223, -224]; // CopyRect, Hextile, Raw, DesktopSize, LastRect
    let mut msg = vec![2, 0, 0, encodings.len() as u8];
    for e in encodings {
        msg.extend(e.to_be_bytes());
    }
    tcp.write_all(&msg).map_err(|_| CLOSED)?;
    desktop.request(tcp, false)?;
    Ok(desktop)
}

pub(super) fn run(shared: &Shared, p: Profile, tunnel: Option<super::Tunnel>) -> Ret<()> {
    let link = match tunnel {
        Some(login) => {
            let (ssh, channel) = super::ssh::open_vnc(shared, login, p.port)?;
            Link::Ssh(ssh, channel)
        }
        None => Link::Direct(connect(shared)?),
    };
    let (wake, writer) = UnixStream::pair().map_err(|_| CLOSED)?;
    no_sigpipe(&writer)?;
    writer.set_nonblocking(true).map_err(|_| CLOSED)?;
    *shared.io_wake.as_ref().unwrap().0.lock().unwrap() = Some(writer);
    let mut stream = BufReader::with_capacity(
        64 * 1024,
        Wire {
            shared,
            link,
            wake,
            input: Input::default(),
            handshake: Some(Instant::now() + Duration::from_secs(15)),
        },
    );
    let mut desktop = negotiate(&mut stream, &p.password)?;
    drop(p);
    stream.get_mut().handshake = None;
    shared.status(State::Active);
    while !shared.stop.load(Acquire) {
        match read::<1>(&mut stream)?[0] {
            0 => {
                let resized = desktop.update(&mut stream, shared)?;
                desktop.request(&mut stream.get_mut().link, !resized)?;
            }
            1 => {
                // SetColourMapEntries, ignored for true colour
                skip(&mut stream, 3)?;
                let n = word(&mut stream)?;
                skip(&mut stream, n * 6)?;
            }
            2 => {} // Bell
            3 => {
                // Never transfer clipboard contents implicitly over VNC.
                skip(&mut stream, 3)?;
                let n = u32::from_be_bytes(read(&mut stream)?);
                skip(&mut stream, n as usize)?;
            }
            _ => return Err(INVALID.into()),
        }
    }
    Ok(())
}
