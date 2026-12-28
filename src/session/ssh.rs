//! The worker owns all libssh2 objects. Only plain bytes and file operations
//! cross the UI boundary. A socket clone allows closing stalled handshakes.
mod files;
use super::{network, Profile, Session, Shared, State};
use crate::library::{Protocol, Ret};
use base64::{engine::general_purpose::STANDARD_NO_PAD, Engine};
use serde_json::Value;
use sha2::{Digest, Sha256};
use ssh2::{ExtendedData, MethodType, Session as Transport};
use std::{
    collections::VecDeque,
    fs::OpenOptions,
    io::{self, Read, Write},
    os::{fd::AsRawFd, unix::fs::OpenOptionsExt, unix::net::UnixStream},
    path::Path,
    sync::{
        atomic::{AtomicBool, Ordering::*},
        mpsc, Mutex,
    },
    time::Duration,
};
use zeroize::Zeroizing;

const SSH: &str = "error.ssh";
const KEY: &str = "error.sshKey";
const CLOSED: &str = "error.closed";
const MAX_OUTPUT: usize = 32;

#[derive(Default)]
pub(super) struct Pipe {
    input: Mutex<Zeroizing<Vec<u8>>>,
    output: Mutex<VecDeque<Vec<u8>>>,
    request: Mutex<Option<files::Request>>,
    busy: AtomicBool,
    cancel: AtomicBool,
}
impl Pipe {
    pub(super) fn close(&self) {
        self.cancel.store(true, Release);
    }
    fn publish(&self, shared: &Shared, bytes: Vec<u8>) {
        let mut queue = self.output.lock().unwrap();
        let first = queue.is_empty();
        queue.push_back(bytes);
        drop(queue);
        if first {
            shared.gui.request_repaint();
        }
    }
}

impl Session {
    pub fn ssh_output(&self) -> Option<Vec<u8>> {
        let pipe = self.shared.ssh.as_ref()?;
        let mut q = pipe.output.lock().unwrap();
        let full = q.len() >= MAX_OUTPUT;
        let next = q.pop_front();
        drop(q);
        if full {
            self.shared.wake(false);
        }
        next
    }
    pub fn ssh_input(&self, bytes: &[u8]) -> bool {
        let Some(pipe) = &self.shared.ssh else {
            return false;
        };
        if !matches!(self.state, State::Active) || self.shared.stop.load(Acquire) {
            return false;
        }
        let mut input = pipe.input.lock().unwrap();
        if input.len() + bytes.len() > 8 * 1024 * 1024 {
            return false;
        }
        input.extend_from_slice(bytes);
        drop(input);
        self.shared.wake(false);
        true
    }
    pub fn sftp_request(&self, message: &Value) -> Ret<()> {
        let pipe = self.shared.ssh.as_ref().ok_or(CLOSED)?;
        if !matches!(self.state, State::Active) || self.shared.stop.load(Acquire) {
            return Err(CLOSED.into());
        }
        if message["action"] == "cancel" {
            pipe.cancel.store(true, Release);
        } else {
            let req = serde_json::from_value(message.clone()).map_err(|_| "error.sftp")?;
            if pipe.busy.swap(true, AcqRel) {
                return Err("error.sftp".into());
            }
            pipe.cancel.store(false, Release);
            *pipe.request.lock().unwrap() = Some(req);
        }
        self.shared.wake(false);
        Ok(())
    }
}

fn verify(shared: &Shared, transport: &Transport, pinned_only: bool) -> Ret<()> {
    let (public_key, _) = transport.host_key().ok_or(KEY)?;
    let fp = format!(
        "SHA256:{}",
        STANDARD_NO_PAD.encode(Sha256::digest(public_key))
    );
    if shared.pin.as_ref() == Some(&fp) {
        return Ok(());
    }
    if pinned_only {
        return Err("error.vncTunnelKey".into());
    }
    let (answer, rx) = mpsc::channel();
    shared.status(State::Verify {
        cn: transport
            .methods(MethodType::HostKey)
            .unwrap_or("SSH")
            .to_owned(),
        fp,
        changed: shared.pin.is_some(),
        previous: shared.pin.clone(),
        current: true,
        answer,
    });
    while !shared.stop.load(Acquire) {
        match rx.recv_timeout(Duration::from_millis(100)) {
            Ok(true) => {
                shared.status(State::Connecting);
                return Ok(());
            }
            Ok(false) | Err(mpsc::RecvTimeoutError::Disconnected) => break,
            Err(mpsc::RecvTimeoutError::Timeout) => continue,
        }
    }
    Err(KEY.into())
}

// Open only the selected file, after verifying the server. Read from this
// descriptor so a second path lookup cannot substitute a different key.
fn read_identity(path: &Path) -> Ret<Zeroizing<String>> {
    const ERROR: &str = "error.sshPrivateKey";
    const LIMIT: u64 = 1024 * 1024;
    let file = OpenOptions::new()
        .read(true)
        .custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK)
        .open(path)
        .map_err(|_| ERROR)?;
    let metadata = file.metadata().map_err(|_| ERROR)?;
    if !metadata.is_file() || !(1..=LIMIT).contains(&metadata.len()) {
        return Err(ERROR.into());
    }
    let mut key = Zeroizing::new(String::with_capacity(metadata.len() as usize));
    file.take(metadata.len()).read_to_string(&mut key).map_err(|_| ERROR)?;
    if key.len() as u64 != metadata.len() || key.contains('\0') || !key.starts_with("-----BEGIN ") {
        return Err(ERROR.into());
    }
    Ok(key)
}

fn authenticate(
    shared: &Shared, user: &str, private_key: Option<&Path>,
    password: Zeroizing<String>, pinned_only: bool,
) -> Ret<Transport> {
    let tcp = network::connect(shared)?;
    shared.io_wake.as_ref().unwrap().watch(&tcp)?;
    if shared.stop.load(Acquire) { return Err(CLOSED.into()); }
    let mut transport = Transport::new().map_err(|_| SSH)?;
    transport.set_tcp_stream(tcp);
    transport.set_timeout(15000);
    transport.handshake().map_err(|_| SSH)?;
    // Never send even the login name before verifying the server.
    verify(shared, &transport, pinned_only)?;
    if shared.stop.load(Acquire) { return Err(CLOSED.into()); }
    let auth_error = if let Some(path) = private_key {
        let key = read_identity(path)?;
        let phrase = (!password.is_empty()).then_some(password.as_str());
        // Never fall back to sending a key passphrase as a password.
        transport.userauth_pubkey_memory(user, None, &key, phrase)
            .map_err(|_| "error.sshKeyAuth")?;
        "error.sshKeyAuth"
    } else {
        transport.userauth_password(user, &password).map_err(|_| "error.sshAuth")?;
        "error.sshAuth"
    };
    if !transport.authenticated() { return Err(auth_error.into()); }
    Ok(transport)
}

pub(super) fn open_vnc(
    shared: &Shared, login: super::Tunnel, port: u16,
) -> Ret<(Transport, ssh2::Channel)> {
    let transport = authenticate(shared, &login.user, login.private_key.as_deref(), login.password, true)?;
    // There is no local listener. The only destination is the SSH host itself.
    let channel = transport.channel_direct_tcpip("127.0.0.1", port, None)
        .map_err(|_| "error.vncTunnelOpen")?;
    transport.set_timeout(4000);
    transport.set_blocking(false);
    Ok((transport, channel))
}

pub(super) fn run(shared: &Shared, p: Profile) -> Ret<()> {
    let pipe = shared.ssh.as_ref().unwrap();
    let (mut wake, writer) = UnixStream::pair().map_err(|_| SSH)?;
    network::no_sigpipe(&writer)?;
    writer.set_nonblocking(true).map_err(|_| SSH)?;
    *shared.io_wake.as_ref().unwrap().0.lock().unwrap() = Some(writer);
    let result = (|| {
        let transport = authenticate(shared, &p.user, p.private_key.as_deref(), p.password, false)?;
        if p.kind == Protocol::Sftp {
            files::run(shared, pipe, &transport, &mut wake)
        } else {
            shell(shared, pipe, &transport, &mut wake)
        }
    })();
    shared.io_wake.as_ref().unwrap().0.lock().unwrap().take();
    result
}

// Poll inbound SSH traffic and the local signal together. A full output queue
// pauses network reads until AppKit drains it, including for parked terminals.
fn wait(wake: &mut UnixStream, transport: &Transport, events: i16, timeout: i32) -> Ret<bool> {
    let mut fds = [
        libc::pollfd {
            fd: wake.as_raw_fd(),
            events: libc::POLLIN,
            revents: 0,
        },
        libc::pollfd {
            fd: if events == 0 {
                -1
            } else {
                transport.as_raw_fd()
            },
            events,
            revents: 0,
        },
    ];
    let n = unsafe { libc::poll(fds.as_mut_ptr(), 2, timeout) };
    if n < 0 {
        if io::Error::last_os_error().kind() == io::ErrorKind::Interrupted {
            return Ok(false);
        }
        return Err(CLOSED.into());
    }
    if fds[0].revents != 0 && wake.read(&mut [0u8; 2048]).map_err(|_| CLOSED)? == 0 {
        return Err(CLOSED.into());
    }
    Ok(n == 0)
}

fn shell(shared: &Shared, pipe: &Pipe, transport: &Transport, wake: &mut UnixStream) -> Ret<()> {
    let mut channel = transport.channel_session().map_err(|_| SSH)?;
    channel
        .handle_extended_data(ExtendedData::Merge)
        .map_err(|_| SSH)?;
    channel
        .request_pty("xterm-256color", None, Some((80, 24, 0, 0)))
        .map_err(|_| SSH)?;
    channel.shell().map_err(|_| SSH)?;
    transport.set_blocking(false);
    shared.status(State::Active);
    let mut buffer = [0u8; 32768];
    let mut sending = Zeroizing::new(Vec::new());
    let mut offset = 0;
    let mut resize = 0;
    while !shared.stop.load(Acquire) {
        if sending.is_empty() {
            std::mem::swap(&mut sending, &mut *pipe.input.lock().unwrap());
        }
        let mut active = false;
        if !sending.is_empty() {
            // Keep the exact same slice for retries after LIBSSH2_ERROR_EAGAIN.
            match channel.write(&sending[offset..]) {
                Ok(n) if n > 0 => {
                    active = true;
                    offset += n;
                    if offset == sending.len() {
                        sending = Zeroizing::new(Vec::new());
                        offset = 0;
                    }
                }
                Err(e) if e.kind() == io::ErrorKind::WouldBlock => {}
                _ => return Err(CLOSED.into()),
            }
        } else {
            if resize == 0 {
                resize = shared.layout.swap(0, AcqRel);
            }
            if resize != 0 {
                match channel.request_pty_size((resize >> 32) as u32, resize as u32, None, None) {
                    Ok(()) => resize = 0,
                    Err(e) => {
                        if io::Error::from(e).kind() != io::ErrorKind::WouldBlock {
                            return Err(CLOSED.into());
                        }
                    }
                }
            }
        }
        let full = pipe.output.lock().unwrap().len() >= MAX_OUTPUT;
        if !full {
            match channel.read(&mut buffer) {
                Ok(0) => return Ok(()),
                Ok(n) => {
                    pipe.publish(shared, buffer[..n].to_vec());
                    active = true;
                }
                Err(e) if e.kind() == io::ErrorKind::WouldBlock => {}
                _ => return Err(CLOSED.into()),
            }
        }
        if !active {
            let pending = resize != 0 || !sending.is_empty();
            let events = if full { 0 } else { libc::POLLIN };
            wait(wake, transport, events, if pending { 10 } else { -1 })?;
        }
    }
    Ok(())
}
