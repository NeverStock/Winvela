mod clipboard;
mod network;
mod ssh;
mod vnc;
use crate::library::Protocol;
pub(crate) use vnc::validate_vnc_password;
pub use clipboard::Receive;
pub(crate) use clipboard::{Progress, FILES};
#[derive(Clone, Copy, Default)]
pub struct Context(pub Option<extern "C" fn()>);
impl Context {
    fn request_repaint(self) {
        if let Some(f) = self.0 {
            f()
        }
    }
}
#[cfg(test)]
struct ColorImage {
    size: [usize; 2],
    pixels: Vec<[u8; 4]>,
}
pub type Upload =
    unsafe extern "C" fn(*mut std::ffi::c_void, *const u8, u32, u32, u32, u32, u32, u32);
use std::{
    ffi::{c_char, c_void, CStr, CString},
    sync::{
        atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering::*},
        mpsc, Arc, Mutex, Once,
    },
    thread,
    time::Duration,
};
use zeroize::Zeroizing;

type Handle = *mut c_void;
extern "C" {
    fn vk_init();
    fn vk_new(owner: *const c_void) -> Handle;
    fn vk_config(
        s: Handle,
        h: *const c_char,
        p: u32,
        u: *const c_char,
        d: *const c_char,
        password: *const c_char,
        w: u32,
        height: u32,
        scale: u32,
        udp: i32,
        fit: i32,
        playback: i32,
        mic: i32,
        live_audio: i32,
        pinned: i32,
    ) -> i32;
    fn vk_audio_state(s: Handle) -> u32;
    fn vk_audio_set(s: Handle, bit: u32, on: i32) -> i32;
    fn vk_vpn(s: Handle,tcp:i32,udp:i32)->i32;
    fn vk_connect(s: Handle) -> i32;
    fn vk_layout(s: Handle, w: u32, h: u32) -> i32;
    fn vk_tick(s: Handle) -> i32;
    fn vk_udp(s: Handle) -> i32;
    fn vk_rtt(s: Handle) -> u32;
    fn vk_error(s: Handle) -> u32;
    fn vk_error_name(n: u32) -> *const c_char;
    fn vk_send(s: Handle, k: u32, code: u32, x: u32, y: u32) -> i32;
    fn vk_notify(s: Handle, stop: i32);
    fn vk_free(s: Handle);
}
pub(crate) struct Tunnel {
    pub port: u16,
    pub pin: String,
    pub user: String,
    pub private_key: Option<std::path::PathBuf>,
    pub password: Zeroizing<String>,
}
pub struct Profile {
    pub kind: Protocol,
    pub pin: Option<String>,
    pub host: String,
    pub port: u16,
    pub user: String,
    pub private_key: Option<std::path::PathBuf>,
    pub password: Zeroizing<String>,
    pub size: [u32; 2],
    pub scale: u32,
    pub udp: bool,
    pub fit_window: bool,
    pub live_audio: bool,
    pub playback: bool,
    pub microphone: bool,
}
pub enum State {
    Connecting,
    Verify {
        cn: String,
        fp: String,
        changed: bool,
        previous: Option<String>,
        current: bool,
        answer: mpsc::Sender<bool>,
    },
    Active,
    Ended(String),
}
#[derive(Debug, Clone, Copy)]
pub enum Action {
    Mouse(u16, u16, u16),
    Key(u16, bool, bool),
    Char(u16),
    Focus,
}
impl Action {
    fn parts(self) -> (u32, u32, u32, u32) {
        match self {
            Self::Mouse(f, x, y) => (0, f as u32, x as u32, y as u32),
            Self::Key(k, d, r) => (1, k as u32, d as u32, r as u32),
            Self::Char(c) => (2, c as u32, 0, 0),
            Self::Focus => (3, 0, 0, 0),
        }
    }
}
#[derive(Default)]
struct Surface {
    size: [usize; 2],
    pixels: Vec<u8>,
    // [left, top, right, bottom] in desktop coordinates. No frame backlog.
    dirty: Option<[usize; 4]>,
}
impl Surface {
    fn update(&mut self, src: &[u8], size: [usize; 2], stride: usize, r: [usize; 4]) {
        let [w, h] = size;
        let [x, y, right, bottom] = r;
        if self.size != size {
            self.size = size;
            self.pixels = vec![0; 4 * w * h];
            self.dirty = Some([0, 0, w, h]);
        }
        for row in y..bottom {
            let start = row * stride + 4 * x;
            let dst = row * w * 4 + 4 * x;
            let count = (right - x) * 4;
            self.pixels[dst..dst + count].copy_from_slice(&src[start..start + count]);
        }
        let [l, t, bx, by] = self.dirty.unwrap_or(r);
        self.dirty = Some([l.min(x), t.min(y), bx.max(right), by.max(bottom)]);
    }
    #[cfg(test)]
    fn take(&mut self) -> Option<([usize; 2], ColorImage, [usize; 2])> {
        let [x, y, r, b] = self.dirty.take()?;
        let mut pixels = Vec::with_capacity((b - y) * (r - x));
        for line in y..b {
            let start = 4 * (line * self.size[0] + x);
            let row = &self.pixels[start..start + 4 * (r - x)];
            // FreeRDP RGBX padding is not opacity. Expand in one pass.
            pixels.extend(row.chunks_exact(4).map(|c| [c[0], c[1], c[2], 255]));
        }
        let image = ColorImage {
            size: [r - x, b - y],
            pixels,
        };
        Some(([x, y], image, self.size))
    }
}
struct Shared {
    vpn: Option<crate::vpn::Route>,
    host: String,
    port: u16,
    pin: Option<String>,
    gui: Context,
    surface: Mutex<Surface>,
    tx: mpsc::Sender<State>,
    stop: AtomicBool,
    frames: AtomicU64,
    udp: AtomicU32,
    rtt: AtomicU32,
    // Session lifetime and cross-thread wakeup share this lock. Only the worker
    // calls the protocol library, except for its thread-safe wake/cancel functions.
    handle: Mutex<usize>,
    io_wake: Option<network::Wake>,
    ssh: Option<ssh::Pipe>,
    queue: Mutex<Vec<Action>>,
    layout: AtomicU64,
    clip: Mutex<clipboard::Clipboard>,
}
impl Shared {
    fn publish(&self, pixels: &[u8], size: [usize; 2], stride: usize, rect: [usize; 4]) -> bool {
        let Ok(mut frame) = self.surface.lock() else { return false };
        let wake = frame.dirty.is_none();
        frame.update(pixels, size, stride, rect);
        drop(frame);
        self.frames.fetch_add(1, Relaxed);
        if wake {
            self.gui.request_repaint()
        }
        true
    }
    fn status(&self, s: State) {
        let _ = self.tx.send(s);
        self.gui.request_repaint();
    }
    fn wake(&self, stop: bool) {
        if let Some(wake) = &self.io_wake {
            if stop {
                if let Some(pipe) = &self.ssh { pipe.close(); }
                wake.interrupt();
            }
            wake.signal();
            return;
        }
        let guard = self.handle.lock().unwrap();
        if *guard != 0 {
            unsafe { vk_notify(*guard as Handle, stop.into()) }
        }
    }
}
#[no_mangle]
unsafe extern "C" fn vk_frame(
    owner: *const Shared,
    src: *const u8,
    w: i32,
    h: i32,
    stride: i32,
    x: i32,
    y: i32,
    rw: i32,
    rh: i32,
) -> i32 {
    if src.is_null()
        || owner.is_null()
        || !(1..=8192).contains(&w)
        || !(1..=8192).contains(&h)
        || w * h > 16_777_216
        || stride < w * 4
        || stride > 65536
    {
        return 0;
    }
    let s = &*owner;
    let r = [
        x.clamp(0, w) as usize,
        y.clamp(0, h) as usize,
        x.saturating_add(rw).clamp(0, w) as usize,
        y.saturating_add(rh).clamp(0, h) as usize,
    ];
    if r[0] >= r[2] || r[1] >= r[3] {
        return 1;
    }
    let bytes = std::slice::from_raw_parts(src, stride as usize * h as usize);
    s.publish(bytes, [w as usize, h as usize], stride as usize, r).into()
}
unsafe fn text(p: *const c_char) -> String {
    if p.is_null() {
        return String::new();
    }
    CStr::from_ptr(p)
        .to_string_lossy()
        .chars()
        .filter(|v| !v.is_control())
        .take(160)
        .collect()
}
#[no_mangle]
unsafe extern "C" fn vk_cert(
    owner: *const Shared,
    host: *const c_char,
    port: u16,
    cn: *const c_char,
    der: *const u8,
    len: usize,
    changed: i32,
    current: i32,
) -> i32 {
    use sha2::{Digest, Sha256};
    if owner.is_null() || host.is_null() || der.is_null() || len == 0 {
        return 0;
    }
    let s = &*owner;
    if port != s.port || !CStr::from_ptr(host).to_bytes().eq_ignore_ascii_case(s.host.as_bytes()) || s.stop.load(Acquire) {
        return 0;
    }
    let digest = Sha256::digest(std::slice::from_raw_parts(der, len));
    let fp = digest.iter().map(|b| format!("{b:02X}")).collect::<Vec<_>>().join(":");
    if current != 0 && s.pin.as_deref() == Some(&fp) {
        return 1;
    }
    let changed = changed != 0 || s.pin.as_ref().is_some_and(|old| old != &fp);
    let (tx, rx) = mpsc::channel();
    s.status(State::Verify {
        cn: text(cn),
        fp,
        changed,
        previous: s.pin.clone(),
        current: current != 0,
        answer: tx,
    });
    while !s.stop.load(Acquire) {
        match rx.recv_timeout(Duration::from_millis(100)) {
            Ok(true) => {
                s.status(State::Connecting);
                return 1;
            }
            Err(mpsc::RecvTimeoutError::Timeout) => continue,
            _ => break,
        }
    }
    0
}

pub struct Session {
    shared: Arc<Shared>,
    pub state: State,
    rx: mpsc::Receiver<State>,
    worker: Option<thread::JoinHandle<()>>,
}
impl Session {
    #[cfg(test)]
    pub fn start(gui: Context, p: Profile) -> Self {
        Self::start_routed(gui,p,None,None)
    }
    pub(crate) fn start_routed(gui: Context, p: Profile, tunnel: Option<Tunnel>, vpn: Option<Zeroizing<String>>) -> Self {
        let (tx, rx) = mpsc::channel();
        let shared = Arc::new(Shared {
            vpn: vpn.as_ref().map(|_|crate::vpn::Route::default()),
            host: p.host.clone(),
            port: tunnel.as_ref().map_or(p.port, |ssh| ssh.port),
            pin: tunnel.as_ref().map(|ssh| ssh.pin.clone()).or_else(|| p.pin.clone()),
            gui,
            tx,
            stop: false.into(),
            surface: Mutex::default(),
            frames: 0.into(),
            udp: 0.into(),
            rtt: 0.into(),
            handle: Mutex::new(0),
            io_wake: (p.kind != Protocol::Rdp).then(network::Wake::default),
            ssh: p.kind.ssh().then(ssh::Pipe::default),
            queue: Mutex::default(),
            layout: 0.into(),
            clip: Mutex::default(),
        });
        let s = shared.clone();
        let spawn = thread::Builder::new()
            .name(format!("{:?}", p.kind))
            .stack_size(8 * 1024 * 1024)
            .spawn(move || {
                let udp = p.kind == Protocol::Rdp && p.udp;
                let work = || match p.kind {
                    Protocol::Rdp => run_rdp(&s, p),
                    Protocol::Vnc => vnc::run(&s, p, tunnel),
                    Protocol::Ssh | Protocol::Sftp => ssh::run(&s, p),
                };
                let result = match (vpn,&s.vpn) {
                    (None,None) => work(),
                    (Some(raw),Some(route)) => route.run(raw,&s.host,s.port,udp,&s.stop,work),
                    _ => Err("error.vpnConnect".into()),
                };
                if let Some(wake) = &s.io_wake { wake.interrupt(); }
                let msg = result.err().unwrap_or_default();
                s.status(State::Ended(if s.stop.load(Acquire) {
                    String::new()
                } else {
                    msg
                }));
            });
        if spawn.is_err() {
            shared.status(State::Ended("error.networkInit".into()));
        }
        Self {
            shared,
            rx,
            state: State::Connecting,
            worker: spawn.ok(),
        }
    }
    pub fn poll(&mut self) {
        while let Ok(s) = self.rx.try_recv() {
            self.state = s;
        }
    }
    pub fn audio(&self) -> u32 {
        let guard = self.shared.handle.lock().unwrap();
        if *guard == 0 {
            return 0;
        }
        unsafe { vk_audio_state(*guard as Handle) }
    }
    pub fn set_audio(&self, bit: u32, enabled: bool) -> bool {
        if !matches!(self.state, State::Active) || self.shared.stop.load(Acquire) {
            return false;
        }
        let guard = self.shared.handle.lock().unwrap();
        *guard != 0 && unsafe { vk_audio_set(*guard as Handle, bit, enabled.into()) != 0 }
    }
    pub fn stats(&self) -> (u64, u32, u32) {
        (
            self.shared.frames.load(Relaxed),
            self.shared.udp.load(Relaxed),
            self.shared.rtt.load(Relaxed),
        )
    }
    // This copy must not consume the Metal renderer's dirty rectangle.
    pub fn agent_size(&self) -> [usize; 2] {
        self.shared.surface.lock().unwrap().size
    }
    pub unsafe fn agent_frame(&self, user: *mut c_void, copy: Upload) {
        let surface = self.shared.surface.lock().unwrap();
        let [w,h] = surface.size;
        if w > 0 && h > 0 && w*h <= 16_777_216 && surface.pixels.len()==w*h*4 {
            copy(user,surface.pixels.as_ptr(),w as _,h as _,0,0,w as _,h as _);
        }
    }
    // The synchronous callback copies only dirty rows into Metal staging memory.
    // Pointers into the surface never outlive the guard.
    pub unsafe fn upload(&self, user: *mut c_void, copy: Upload, full: bool) {
        let mut s = self.shared.surface.lock().unwrap();
        let [w, h] = s.size;
        if w == 0 || h == 0 {
            return;
        }
        let dirty = s.dirty.take();
        if let Some([x, y, r, b]) = if full { Some([0, 0, w, h]) } else { dirty } {
            copy(
                user,
                s.pixels.as_ptr(),
                w as _,
                h as _,
                x as _,
                y as _,
                (r - x) as _,
                (b - y) as _,
            );
        }
    }
    #[cfg(test)]
    fn take(&self) -> Option<([usize; 2], ColorImage, [usize; 2])> {
        self.shared.surface.lock().unwrap().take()
    }
    pub fn send(&self, items: &[Action]) {
        if self.shared.ssh.is_some() || items.is_empty() || self.shared.stop.load(Acquire) {
            return;
        }
        let mut q = self.shared.queue.lock().unwrap();
        for a in items {
            // Only overwrite adjacent motion. Clicks, button releases and typing retain order.
            if matches!(a, Action::Mouse(0x0800, ..))
                && matches!(q.last(), Some(Action::Mouse(0x0800, ..)))
            {
                q.pop();
            }
            q.push(*a);
        }
        drop(q);
        self.shared.wake(false)
    }
    pub fn resize(&self, [width, height]: [u32; 2]) {
        let packed = ((width as u64) << 32) | height as u64;
        self.shared.layout.store(packed, Release);
        self.shared.wake(false);
    }
    pub fn stop(&self) {
        if !self.shared.stop.swap(true, AcqRel) {
            if let Some(vpn)=&self.shared.vpn {vpn.cancel()}
            self.shared.clip.lock().unwrap().select(false);
            self.shared.wake(true)
        }
    }
    // Transfer ownership of an exiting worker to Core so closing a window
    // need not block other sessions while FreeRDP releases its channels.
    pub fn stop_async(mut self) -> Option<thread::JoinHandle<()>> {
        self.stop();
        self.worker.take()
    }
}
impl Drop for Session {
    fn drop(&mut self) {
        self.stop();
        if let Some(worker) = self.worker.take() {
            let _ = worker.join();
        }
    }
}
fn run_rdp(shared: &Shared, p: Profile) -> Result<(), String> {
    static ONCE: Once = Once::new();
    ONCE.call_once(|| unsafe { vk_init() });
    use std::os::fd::AsRawFd;
    let sockets=shared.vpn.as_ref().map(|route| route.take()).transpose()?;
    let (domain, user) = p.user.split_once('\\').unwrap_or(("", &p.user));
    let to_c = |s: &str| CString::new(s).map_err(|_| "error.character".to_owned());
    let (host, user, domain) = (to_c(&p.host)?, to_c(user)?, to_c(domain)?);
    if p.password.contains('\0') {
        return Err("error.character".into());
    }
    let mut pass = Zeroizing::new(Vec::with_capacity(p.password.len() + 1));
    pass.extend_from_slice(p.password.as_bytes());
    pass.push(0);
    unsafe {
        let s = vk_new((shared as *const Shared).cast());
        if s.is_null() {
            return Err("error.networkInit".into());
        }
        #[cfg(all(test, feature = "audio-probe"))]
        assert_eq!(p.host, "127.0.0.1");
        let valid = vk_config(
            s,
            host.as_ptr(),
            p.port as u32,
            user.as_ptr(),
            domain.as_ptr(),
            pass.as_ptr().cast(),
            p.size[0],
            p.size[1],
            p.scale,
            p.udp.into(),
            p.fit_window.into(),
            p.playback.into(),
            p.microphone.into(),
            p.live_audio.into(),
            p.pin.is_some().into(),
        ) != 0;
        drop(pass);
        drop(p.password);
        *shared.handle.lock().unwrap() = s as usize;
        let result = (|| {
            if !valid {
                return Err("error.settings".into());
            }
            if shared.stop.load(Acquire) {
                return Ok(());
            }
            if let Some(io)=&sockets {
                if vk_vpn(s,io.tcp.as_raw_fd(),io.udp.as_ref().map_or(-1,AsRawFd::as_raw_fd))==0 {
                    return Err("error.vpnConnect".into());
                }
            }
            if vk_connect(s) == 0 {
                return Err(error(s));
            }
            shared.status(State::Active);
            let mut events = Vec::new();
            while !shared.stop.load(Acquire) {
                let udp = vk_udp(s) as u32;
                if shared.udp.swap(udp, Relaxed) != udp {
                    shared.gui.request_repaint()
                }
                shared.rtt.store(vk_rtt(s), Relaxed);
                std::mem::swap(&mut *shared.queue.lock().unwrap(), &mut events);
                for a in events.drain(..) {
                    let (k, c, x, y) = a.parts();
                    if vk_send(s, k, c, x, y) == 0 {
                        return Err(error(s));
                    }
                }
                // Keep only the latest request while waiting for Display Control capabilities.
                let pending = shared.layout.load(Acquire);
                if pending != 0 && vk_layout(s, (pending >> 32) as u32, pending as u32) != 0 {
                    let _ = shared.layout.compare_exchange(pending, 0, AcqRel, Relaxed);
                }
                shared.pump_clip(s);
                if vk_tick(s) == 0 {
                    break;
                }
            }
            if vk_error(s) == 0 {
                Ok(())
            } else {
                Err(error(s))
            }
        })();
        *shared.handle.lock().unwrap() = 0;
        vk_free(s);
        result
    }
}
unsafe fn error(s: Handle) -> String {
    let code = vk_error(s);
    let key = text(vk_error_name(code));
    let description = if ["LOGON_FAILURE", "AUTHENTICATION_FAILED", "WRONG_PASSWORD"]
        .iter()
        .any(|k| key.contains(k))
    {
        "error.auth"
    } else if key.contains("DNS") {
        "error.dns"
    } else if key.contains("TLS") {
        "error.tls"
    } else if key.contains("TRANSPORT") || key.contains("CONNECT_FAILED") {
        "error.connect"
    } else {
        "error.closed"
    };
    format!("{description}\n{key} ({code:#010x})")
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn partial_paint_and_resize() {
        let mut s = Surface::default();
        let bytes = [7; 64];
        s.update(&bytes, [4, 4], 16, [0, 0, 2, 2]);
        assert_eq!(s.take().unwrap().1.size, [4, 4]);
        s.update(&bytes, [4, 4], 16, [1, 2, 2, 3]);
        s.update(&bytes, [4, 4], 16, [3, 3, 4, 4]);
        let (at, img, _) = s.take().unwrap();
        assert_eq!(at, [1, 2]);
        assert_eq!(img.size, [3, 2]);
        assert_eq!(img.pixels[0], [7, 7, 7, 255]);
        assert!(s.take().is_none());
        s.update(&bytes, [2, 2], 8, [1, 1, 2, 2]);
        assert_eq!(s.take().unwrap().1.size, [2, 2])
    }
    #[cfg(feature = "audio-probe")]
    fn exercise_live_audio(s: &Session) {
        extern "C" {
            fn vk_audio_counts(s: Handle, counts: *mut u32);
        }
        let stats = || {
            let lock = s.shared.handle.lock().unwrap();
            assert_ne!(*lock, 0);
            let mut counts = [0; 4];
            unsafe { vk_audio_counts(*lock as Handle, counts.as_mut_ptr()) };
            counts
        };
        let wait = |pred: fn([u32; 4]) -> bool| {
            for _ in 0..100 {
                if pred(stats()) {
                    return;
                }
                thread::sleep(Duration::from_millis(20));
            }
            panic!("audio state {} counters {:?}", s.audio(), stats());
        };
        let wave = || {
            s.send(&[
                Action::Key(0x25, true, false),
                Action::Key(0x25, false, false),
            ])
        };
        assert_eq!(s.audio(), 12);
        wait(|c| c[0] == 0 && c[1] > 0 && c[2] == 0);
        let dropped = stats()[1];
        assert!(s.set_audio(1, true));
        wave();
        wait(|c| c[0] > 0 && c[2] == 0);
        thread::sleep(Duration::from_millis(300));
        let played = stats()[0];
        assert!(s.set_audio(1, false));
        assert!(s.set_audio(2, true));
        wave();
        wait(|c| c[2] == 1);
        thread::sleep(Duration::from_millis(350));
        assert!(stats()[1] > dropped && stats()[0] == played);
        assert!(s.set_audio(2, false));
        wait(|c| c[3] == 1);
        assert!(s.set_audio(1, true) && s.set_audio(2, true));
        wave();
        wait(|c| c[2] == 2);
        thread::sleep(Duration::from_millis(350));
        assert!(stats()[0] > played);
        assert!(s.set_audio(1, false) && s.set_audio(2, false));
        wait(|c| c[3] == 2);
        assert_eq!(s.audio(), 12);
        println!("verified live audio without reconnect {:?}", stats());
    }

    #[test]
    #[ignore]
    fn loopback() {
        let fp = std::env::var("TEST_CERT").unwrap();
        let defaults = crate::library::Audio::default();
        let mut cases = vec![
            (false, true, false, false, false),
            (false, false, true, false, false),
            (
                true,
                false,
                defaults.playback,
                defaults.microphone,
                defaults.live,
            ),
        ];
        if cfg!(feature = "audio-probe") {
            cases.extend([
                (false, false, true, true, false),
                (false, false, false, true, false),
                (false, false, false, false, true),
            ]);
        }
        let vpn=std::env::var_os("WINVELA_TEST_VPN_PATH");
        for (udp, reject, playback, microphone, live_audio) in cases {
            let raw=vpn.as_ref().map(|path|crate::library::vpn::fixture(path));
            let mut s = Session::start_routed(
                Context::default(),
                Profile {
                    kind: Protocol::Rdp,
                    pin: None,
                    host: if raw.is_some() {"pc.vpn.test".into()}else{"127.0.0.1".into()},
                    port: 33967,
                    user: "unit".into(),
                    private_key: None,
                    password: Zeroizing::new("sample".into()),
                    size: [1280, 800],
                    scale: 100,
                    fit_window: false,
                    live_audio,
                    playback,
                    microphone,
                    udp,
                }, None, raw,
            );
            let t = std::time::Instant::now();
            let mut saw_cert = false;
            let mut sent = false;
            let mut finished = false;
            loop {
                assert!(t.elapsed().as_secs() < 14, "timeout, stats {:?}", s.stats());
                s.poll();
                match &s.state {
                    State::Verify {
                        fp: hash, answer, ..
                    } => {
                        assert_eq!(hash.to_lowercase().replace(':', ""), fp);
                        saw_cert = true;
                        answer.send(!reject).unwrap();
                        s.state = State::Connecting;
                    }
                    State::Active => {
                        assert!(!reject);
                        if !sent {
                            s.send(&[
                                Action::Mouse(0x800, 234, 125),
                                Action::Key(0x1e, true, false),
                                Action::Key(0x1e, false, false),
                                Action::Char(0x430),
                            ]);
                            sent = true;
                        }
                        if !finished
                            && t.elapsed().as_secs() >= 2
                            && s.stats().0 > 0
                            && s.stats().1
                                == if udp && std::env::var("SERVER_UDP").as_deref() != Ok("") {
                                    2
                                } else {
                                    0
                                }
                        {
                            let (_, image, size) = s.take().unwrap();
                            assert!(image
                                .pixels
                                .iter()
                                .any(|c| c[0] > 0 || c[1] > 0 || c[2] > 0));
                            println!(
                                "requested UDP={udp} observed {:?}, pixels {size:?}",
                                s.stats()
                            );
                            // The loopback server draws once at each new pointer position.
                            let mut samples = Vec::new();
                            for step in 0..40u16 {
                                let before = s.stats().0;
                                let time = std::time::Instant::now();
                                s.send(&[Action::Mouse(0x800, 200 + 8 * step, 260)]);
                                while s.stats().0 < before + 2 {
                                    assert!(
                                        time.elapsed() < Duration::from_secs(1),
                                        "pointer did not update the test screen"
                                    );
                                    thread::sleep(Duration::from_micros(100));
                                }
                                let (_, patch, _) = s.take().expect("remote pixels");
                                assert!(patch.size[0] < 1280 && patch.size[1] < 800);
                                samples.push(time.elapsed().as_micros());
                            }
                            samples.sort_unstable();
                            println!("40 pointer roundtrips to dirty image, excluding presentation. Median {} µs, p95 {} µs",samples[20],samples[37]);
                            assert_eq!(s.audio() & 3, playback as u32 | ((microphone as u32) << 1));
                            if !live_audio && !playback {
                                assert!(!s.set_audio(1, true));
                            }
                            if !live_audio && !microphone {
                                assert!(!s.set_audio(2, true));
                            }
                            #[cfg(feature = "audio-probe")]
                            if live_audio {
                                exercise_live_audio(&s);
                            }
                            finished = true;
                            s.stop()
                        }
                    }
                    State::Ended(msg) => {
                        assert!(saw_cert && (reject || finished), "failure: {msg}");
                        break;
                    }
                    _ => {}
                }
                thread::sleep(Duration::from_millis(20));
            }
        }
    }

    #[test]
    #[ignore]
    fn simultaneous_desktops() {
        use std::time::Instant;
        let pin = std::env::var("TEST_CERT").unwrap();
        let udp = std::env::var("SERVER_UDP").as_deref() != Ok("");
        let ctx = Context::default();
        let start = |size, udp| {
            Session::start(
                ctx.clone(),
                Profile {
                    kind: Protocol::Rdp,
                    pin: None,
                    host: "127.0.0.1".into(),
                    port: 33967,
                    user: "unit".into(),
                    private_key: None,
                    password: Zeroizing::new("sample".into()),
                    size,
                    fit_window: false,
                    live_audio: false,
                    playback: true,
                    microphone: false,
                    scale: if udp { 150 } else { 125 },
                    udp,
                },
            )
        };
        let mut one = start([1024, 768], false);
        let mut two = start([1280, 800], true);
        let deadline = Instant::now() + Duration::from_secs(15);
        let mut approved = 0;
        loop {
            assert!(
                Instant::now() < deadline,
                "pair timeout {:?} {:?}",
                one.stats(),
                two.stats()
            );
            for s in [&mut one, &mut two] {
                s.poll();
                match &s.state {
                    State::Verify { fp, answer, .. } => {
                        assert_eq!(fp.to_lowercase().replace(':', ""), pin);
                        answer.send(true).unwrap();
                        approved += 1;
                        s.state = State::Connecting
                    }
                    State::Ended(err) => panic!("concurrent login: {err}"),
                    _ => {}
                }
            }
            if [&one, &two]
                .iter()
                .all(|s| matches!(s.state, State::Active) && s.stats().0 > 0)
                && two.stats().1 == if udp { 2 } else { 0 }
            {
                break;
            }
            thread::sleep(Duration::from_millis(10));
        }
        assert_eq!(approved, 2);
        assert_eq!(one.stats().1, 0);
        assert_eq!(one.take().unwrap().2, [1024, 768]);
        assert_eq!(two.take().unwrap().2, [1280, 800]);
        let interact = |s: &Session, x| {
            let before = s.stats().0;
            s.send(&[Action::Mouse(0x800, x, 250)]);
            while s.stats().0 <= before {
                assert!(Instant::now() < deadline, "did not receive frame");
                thread::sleep(Duration::from_millis(10))
            }
            assert!(s.take().is_some())
        };
        interact(&one, 240);
        interact(&two, 320);
        one.stop();
        loop {
            one.poll();
            if matches!(one.state, State::Ended(_)) {
                break;
            }
            assert!(Instant::now() < deadline);
            thread::sleep(Duration::from_millis(10))
        }
        interact(&two, 510);
        two.poll();
        assert!(matches!(two.state, State::Active));
        println!(
            "two independent desktops, second still receiving frames after first close, {:?}",
            two.stats()
        );
        two.stop();
    }

    #[test]
    #[ignore]
    fn live_resize() {
        let pin = std::env::var("TEST_CERT").unwrap();
        let mut s = Session::start(
            Context::default(),
            Profile {
                kind: Protocol::Rdp,
                pin: None,
                host: "127.0.0.1".into(),
                port: 33967,
                user: "unit".into(),
                private_key: None,
                password: Zeroizing::new("sample".into()),
                size: [1024, 768],
                scale: 150,
                udp: true,
                live_audio: false,
                playback: true,
                microphone: false,
                fit_window: true,
            },
        );
        let deadline = std::time::Instant::now() + Duration::from_secs(16);
        for size in [[1024, 768], [1462, 898], [3024, 1898], [912, 640]] {
            if size != [1024, 768] {
                s.resize(size);
                if std::env::var_os("WINVELA_NO_DISP").is_some() {
                    thread::sleep(Duration::from_millis(400));
                    assert_eq!(s.shared.surface.lock().unwrap().size, [1024, 768]);
                    break;
                }
            }
            loop {
                s.poll();
                assert!(
                    std::time::Instant::now() < deadline,
                    "no frame at {size:?}, stats {:?}",
                    s.stats()
                );
                match &s.state {
                    State::Verify { fp, answer, .. } => {
                        assert_eq!(fp.to_lowercase().replace(':', ""), pin);
                        answer.send(true).unwrap();
                        s.state = State::Connecting
                    }
                    State::Active => {
                        if let Some((pos, img, actual)) = s.take() {
                            if actual == size.map(|v| v as usize) {
                                assert_eq!(pos, [0, 0]);
                                assert_eq!(img.size, actual);
                                println!("live display frame {actual:?}");
                                break;
                            }
                        }
                    }
                    State::Ended(msg) => panic!("resize failed: {msg}"),
                    _ => (),
                }
                thread::sleep(Duration::from_millis(12))
            }
        }
        let before = s.stats().0;
        s.send(&[Action::Mouse(0x800, 422, 212)]);
        while s.stats().0 == before {
            assert!(std::time::Instant::now() < deadline);
            thread::sleep(Duration::from_millis(10))
        }
        s.stop();
    }
}
