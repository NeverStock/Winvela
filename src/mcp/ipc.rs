// One short-lived, authenticated local socket per tool call. Only the running
// GUI can inspect the live model, request consent or deliver an input event.
use std::{
    ffi::{c_char, CStr, CString},
    fs::{self, File, OpenOptions},
    io::{self, BufRead, BufReader, Read, Write},
    os::unix::{
        fs::{FileTypeExt, MetadataExt, OpenOptionsExt, PermissionsExt},
        io::{AsRawFd, FromRawFd, IntoRawFd},
        net::{UnixListener, UnixStream},
    },
    path::PathBuf,
    sync::Mutex,
    time::Duration,
};

extern "C" {
    fn wv_mcp_same_binary(fd: i32) -> bool;
    fn wv_mcp_user_dir(buf: *mut c_char, size: usize) -> bool;
}

fn path() -> io::Result<PathBuf> {
    let mut bytes = [0; 1024];
    if !unsafe { wv_mcp_user_dir(bytes.as_mut_ptr(), bytes.len()) } {
        return Err(io::ErrorKind::NotFound.into());
    }
    let dir = PathBuf::from(
        unsafe { CStr::from_ptr(bytes.as_ptr()) }
            .to_string_lossy()
            .as_ref(),
    );
    let meta = dir.symlink_metadata()?;
    if !meta.is_dir() || meta.uid() != unsafe { libc::geteuid() } || meta.mode() & 0o077 != 0 {
        return Err(io::ErrorKind::PermissionDenied.into());
    }
    Ok(dir.join("local.winvela.mcp-v1.sock"))
}

pub fn connect() -> io::Result<UnixStream> {
    let peer = UnixStream::connect(path()?)?;
    if !unsafe { wv_mcp_same_binary(peer.as_raw_fd()) } {
        return Err(io::ErrorKind::PermissionDenied.into());
    }
    peer.set_read_timeout(Some(Duration::from_secs(65)))?;
    peer.set_write_timeout(Some(Duration::from_secs(2)))?;
    Ok(peer)
}

struct Listener {
    socket: UnixListener,
    _lock: File,
    path: PathBuf,
}
static LISTENER: Mutex<Option<Listener>> = Mutex::new(None);

fn open() -> io::Result<i32> {
    let mut current = LISTENER.lock().unwrap();
    if current.is_some() {
        return Err(io::ErrorKind::AlreadyExists.into());
    }
    let path = path()?;
    let lock = OpenOptions::new()
        .read(true)
        .write(true)
        .create(true)
        .truncate(false)
        .mode(0o600)
        .custom_flags(libc::O_NOFOLLOW)
        .open(path.with_extension("lock"))?;
    if unsafe { libc::flock(lock.as_raw_fd(), libc::LOCK_EX | libc::LOCK_NB) } != 0 {
        return Err(io::Error::last_os_error());
    }
    if let Ok(meta) = path.symlink_metadata() {
        if !meta.file_type().is_socket() || meta.uid() != unsafe { libc::geteuid() } {
            return Err(io::ErrorKind::AlreadyExists.into());
        }
        fs::remove_file(&path)?;
    }
    let socket = UnixListener::bind(&path)?;
    fs::set_permissions(&path, fs::Permissions::from_mode(0o600))?;
    socket.set_nonblocking(true)?;
    let fd = socket.as_raw_fd();
    *current = Some(Listener {
        socket,
        _lock: lock,
        path,
    });
    Ok(fd)
}

#[no_mangle]
pub extern "C" fn vc_mcp_open() -> i32 {
    open().unwrap_or(-1)
}

#[no_mangle]
pub extern "C" fn vc_mcp_close(fd: i32) {
    let mut current = LISTENER.lock().unwrap();
    if let Some(l) = current.as_ref().filter(|l| l.socket.as_raw_fd() == fd) {
        let _ = fs::remove_file(&l.path);
        *current = None;
    }
}

#[no_mangle]
pub extern "C" fn vc_mcp_accept(fd: i32) -> i32 {
    let current = LISTENER.lock().unwrap();
    let Some(l) = current.as_ref().filter(|l| l.socket.as_raw_fd() == fd) else {
        return -1;
    };
    l.socket
        .accept()
        .map(|(s, _)| s.into_raw_fd())
        .unwrap_or(-1)
}

fn read_call(peer: &UnixStream) -> Option<CString> {
    let fd = peer.as_raw_fd();
    if !unsafe { wv_mcp_same_binary(fd) } {
        return None;
    }
    peer.set_nonblocking(false).ok()?;
    peer.set_read_timeout(Some(Duration::from_secs(3))).ok()?;
    peer.set_write_timeout(Some(Duration::from_secs(5))).ok()?;
    let mut bytes = vec![];
    BufReader::new(peer.take(131072))
        .read_until(b'\n', &mut bytes)
        .ok()?;
    if bytes.pop()? != b'\n' {
        return None;
    }
    // Never accept a PID or an agent-selected application command over IPC.
    let mut pid: libc::pid_t = 0;
    let mut len = std::mem::size_of_val(&pid) as libc::socklen_t;
    if unsafe {
        libc::getsockopt(
            fd,
            libc::SOL_LOCAL,
            libc::LOCAL_PEERPID,
            (&mut pid as *mut i32).cast(),
            &mut len,
        )
    } != 0
        || pid <= 1
    {
        return None;
    }
    let mut call: serde_json::Value = serde_json::from_slice(&bytes).ok()?;
    if !super::tools::valid(call["name"].as_str()?, &call["arguments"]) {
        return None;
    }
    call["pid"] = pid.into();
    CString::new(call.to_string()).ok()
}

#[no_mangle]
pub unsafe extern "C" fn vc_mcp_read(fd: i32) -> *mut c_char {
    let peer = std::mem::ManuallyDrop::new(UnixStream::from_raw_fd(fd));
    read_call(&peer).map_or(std::ptr::null_mut(), CString::into_raw)
}

#[no_mangle]
pub unsafe extern "C" fn vc_mcp_pending(fd: i32) -> bool {
    let mut byte = 0u8;
    let n = libc::recv(
        fd,
        (&mut byte as *mut u8).cast(),
        1,
        libc::MSG_PEEK | libc::MSG_DONTWAIT,
    );
    n < 0 && io::Error::last_os_error().kind() == io::ErrorKind::WouldBlock
}

#[no_mangle]
pub unsafe extern "C" fn vc_mcp_reply(fd: i32, response: *const c_char) {
    let mut peer = UnixStream::from_raw_fd(fd);
    if !response.is_null() && vc_mcp_pending(fd) {
        let _ = peer.write_all(CStr::from_ptr(response).to_bytes());
    }
}
