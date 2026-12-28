// MS-RDPECLIP file lists use a count followed by packed 592-byte FILEDESCRIPTORW
// records. The peer can ask for byte ranges by index, never for a local path.
use super::progress::Meter;
use super::*;
use std::{
    collections::HashSet,
    fs::{self, DirBuilder, File, OpenOptions},
    io::{self, Write},
    os::unix::{
        fs::{DirBuilderExt, FileExt, MetadataExt, OpenOptionsExt},
        io::AsRawFd,
    },
    path::PathBuf,
    sync::{atomic::Ordering, mpsc, Arc},
    time::{Duration, SystemTime, UNIX_EPOCH},
};
pub(crate) const FILES: u32 = 0xc001;
const RECORD: usize = 592;
const NEED_HUGE: i32 = -4;
const BLOCK: u32 = 512 * 1024;
const ATTRIBUTES: u32 = 4;
const SIZE: u32 = 64;
const DIRECTORY: u32 = 16;
const REPARSE: u32 = 1024;
const LIMIT: i32 = -3;
const FAILED: i32 = -1;
const UNSUPPORTED: i32 = -2;
type Result<T> = std::result::Result<T, i32>;

fn name_ok(name: &str) -> bool {
    if name.is_empty()
        || name.ends_with(['.', ' '])
        || name.contains(['\\', '/', ':', '<', '>', '"', '|', '?', '*'])
        || name.chars().any(char::is_control)
    {
        return false;
    }
    let stem = name
        .split('.')
        .next()
        .unwrap()
        .trim_end()
        .to_ascii_uppercase();
    !(matches!(
        stem.as_str(),
        "CON" | "PRN" | "AUX" | "NUL" | "CONIN$" | "CONOUT$"
    ) || ((stem.starts_with("COM") || stem.starts_with("LPT"))
        && stem.len() == 4
        && stem.as_bytes()[3].is_ascii_digit()))
}
fn dword(record: &[u8], start: usize) -> u32 {
    u32::from_le_bytes(record[start..start + 4].try_into().unwrap())
}
fn put(record: &mut [u8], start: usize, x: u32) {
    record[start..start + 4].copy_from_slice(&x.to_le_bytes())
}
fn add_size(total: &mut u64, n: u64) -> Result<()> {
    *total = total.checked_add(n).ok_or(LIMIT)?;
    Ok(())
}

fn check_size(bytes: u64, huge: bool) -> Result<()> {
    if !huge && bytes > u32::MAX as u64 {
        return Err(NEED_HUGE);
    }
    Ok(())
}

struct Source {
    base: u64,
    path: PathBuf,
    stat: fs::Metadata,
}
impl Source {
    fn read(&self, kind: u32, offset: u64, count: u32) -> io::Result<Vec<u8>> {
        let invalid = io::ErrorKind::InvalidInput;
        if !self.stat.is_file() {
            return Err(invalid.into());
        }
        let length = self.stat.len();
        if kind == 1 && offset == 0 && count == 8 {
            return Ok(length.to_le_bytes().to_vec());
        }
        if kind != 2 || count > 8 * 1024 * 1024 || offset > length {
            return Err(invalid.into());
        }
        let f = OpenOptions::new()
            .read(true)
            .custom_flags(libc::O_NOFOLLOW_ANY | libc::O_NONBLOCK)
            .open(&self.path)?;
        let m = f.metadata()?;
        let unchanged = |m: &fs::Metadata| {
            m.is_file()
                && m.dev() == self.stat.dev()
                && m.ino() == self.stat.ino()
                && m.len() == length
                && m.mtime() == self.stat.mtime()
                && m.mtime_nsec() == self.stat.mtime_nsec()
        };
        if !unchanged(&m) {
            return Err(invalid.into());
        }
        let mut buf = vec![0; (length - offset).min(count as u64) as usize];
        f.read_exact_at(&mut buf, offset)?;
        if !unchanged(&f.metadata()?) {
            return Err(invalid.into());
        }
        Ok(buf)
    }
}
pub(super) struct Offer {
    list: Vec<u8>,
    items: Vec<Source>,
    names: HashSet<String>,
    total: u64,
    huge: bool,
}
impl Offer {
    fn build(paths: Vec<PathBuf>, huge: bool, alive: impl Fn() -> bool) -> Result<Self> {
        let mut out = Self {
            list: vec![0; 4],
            items: vec![],
            names: HashSet::new(),
            total: 0,
            huge,
        };
        if paths.is_empty() {
            return Err(LIMIT);
        }
        for path in paths {
            if !path.is_absolute() {
                return Err(FAILED);
            }
            // /var and /tmp are system symlinks on macOS. Resolve the selected
            // parent once. Never follow a link in the selected tree itself.
            let parent = path
                .parent()
                .ok_or(FAILED)?
                .canonicalize()
                .map_err(|_| FAILED)?;
            let root = parent.join(path.file_name().ok_or(FAILED)?);
            out.append(root, "", &alive)?;
        }
        // Drop the temporary uniqueness index before publishing the list.
        out.names = HashSet::new();
        put(&mut out.list, 0, out.items.len() as u32);
        Ok(out)
    }
    fn append(&mut self, path: PathBuf, prefix: &str, alive: &impl Fn() -> bool) -> Result<()> {
        if !alive() {
            return Err(FAILED);
        }
        // The CLIPRDR format-data packet has a 32-bit length including its
        // header. Bound only its metadata, not the number or contents of files.
        if self.list.len() > u32::MAX as usize - RECORD - 16 {
            return Err(LIMIT);
        }
        self.list.try_reserve(RECORD).map_err(|_| LIMIT)?;
        self.items.try_reserve(1).map_err(|_| LIMIT)?;
        self.names.try_reserve(1).map_err(|_| LIMIT)?;
        let name = path
            .file_name()
            .and_then(|n| n.to_str())
            .filter(|v| name_ok(v))
            .ok_or(FAILED)?;
        let relative = format!("{prefix}{name}");
        if relative.encode_utf16().count() >= 260 {
            return Err(LIMIT);
        }
        if !self.names.insert(relative.to_lowercase()) {
            return Err(FAILED);
        }
        let stat = path.symlink_metadata().map_err(|_| FAILED)?;
        if !stat.is_file() && !stat.is_dir() {
            return Err(FAILED);
        }
        let file = OpenOptions::new()
            .read(true)
            .custom_flags(libc::O_NOFOLLOW_ANY | libc::O_NONBLOCK)
            .open(&path)
            .map_err(|_| FAILED)?;
        let actual = file.metadata().map_err(|_| FAILED)?;
        if actual.dev() != stat.dev() || actual.ino() != stat.ino() {
            return Err(FAILED);
        }
        let dir = stat.is_dir();
        let size = if dir { 0 } else { stat.len() };
        check_size(size, self.huge)?;
        let base = self.total;
        add_size(&mut self.total, size)?;
        let mut r = [0u8; RECORD];
        let mut flags = ATTRIBUTES | SIZE | 0x4000; // FD_PROGRESSUI
        put(&mut r, 36, if dir { DIRECTORY } else { 0x80 });
        if let Some(t) = stat
            .mtime()
            .checked_add(11644473600)
            .and_then(|s| s.checked_mul(10000000))
        {
            if t > 0 {
                flags |= 0x20;
                r[56..64].copy_from_slice(&(t + stat.mtime_nsec() / 100).to_le_bytes());
            }
        }
        put(&mut r, 0, flags);
        put(&mut r, 64, (size >> 32) as u32);
        put(&mut r, 68, size as u32);
        for (pair, ch) in r[72..].chunks_exact_mut(2).zip(relative.encode_utf16()) {
            pair.copy_from_slice(&ch.to_le_bytes());
        }
        self.list.extend_from_slice(&r);
        self.items.push(Source {
            base,
            path: path.clone(),
            stat,
        });
        if dir {
            let prefix = format!("{relative}\\");
            for child in fs::read_dir(&path).map_err(|_| FAILED)? {
                let child = child.map_err(|_| FAILED)?;
                if child.file_name() == ".DS_Store" {
                    continue;
                }
                self.append(child.path(), &prefix, alive)?;
            }
        }
        Ok(())
    }
}
struct Entry {
    relative: PathBuf,
    dir: bool,
    size: Option<u64>,
}
#[cfg(test)]
fn parse(data: &[u8]) -> Result<Vec<Entry>> {
    parse_while(data, || true)
}
fn parse_while(data: &[u8], alive: impl Fn() -> bool) -> Result<Vec<Entry>> {
    if data.len() < 4 {
        return Err(FAILED);
    }
    let n = dword(data, 0) as usize;
    if n == 0 || data.len() - 4 != n.checked_mul(RECORD).ok_or(FAILED)? {
        return Err(FAILED);
    }
    let mut entries = Vec::new();
    let mut names = HashSet::new();
    entries.try_reserve_exact(n).map_err(|_| LIMIT)?;
    names.try_reserve(n).map_err(|_| LIMIT)?;
    for (i, r) in data[4..].chunks_exact(RECORD).enumerate() {
        if i % 1024 == 0 && !alive() {
            return Err(FAILED);
        }
        let flags = dword(r, 0);
        let attr = if flags & ATTRIBUTES != 0 {
            dword(r, 36)
        } else {
            0
        };
        if attr & REPARSE != 0 {
            return Err(FAILED);
        }
        let dir = attr & DIRECTORY != 0;
        let size = if dir {
            Some(0)
        } else if flags & SIZE != 0 {
            Some((u64::from(dword(r, 64)) << 32) | u64::from(dword(r, 68)))
        } else {
            None
        };
        let chars: Vec<u16> = r[72..]
            .chunks_exact(2)
            .map(|p| u16::from_le_bytes([p[0], p[1]]))
            .take_while(|&v| v != 0)
            .collect();
        if chars.len() == 260 {
            return Err(FAILED);
        }
        let path = String::from_utf16(&chars).map_err(|_| FAILED)?;
        let mut relative = PathBuf::new();
        for name in path.split('\\') {
            if !name_ok(name) {
                return Err(FAILED);
            }
            relative.push(name);
        }
        if !names.insert(path.to_lowercase()) {
            return Err(FAILED);
        }
        entries.push(Entry {
            relative,
            dir,
            size,
        });
    }
    Ok(entries)
}

// A failed, cancelled or superseded download must never reach Finder.
struct Staging(PathBuf);
impl Drop for Staging {
    fn drop(&mut self) {
        if !self.0.as_os_str().is_empty() {
            let _ = fs::remove_dir_all(&self.0);
        }
    }
}
impl Staging {
    fn new() -> Result<Self> {
        let mut id = [0; 16];
        getrandom::fill(&mut id).map_err(|_| FAILED)?;
        let tmp = std::env::temp_dir().canonicalize().map_err(|_| FAILED)?;
        let path = tmp.join(format!(
            "Winvela-Clipboard-{:032x}",
            u128::from_le_bytes(id)
        ));
        DirBuilder::new()
            .mode(0o700)
            .create(&path)
            .map_err(|_| FAILED)?;
        Ok(Self(path))
    }
}
// Keep the quarantine mark on both the files and the enclosing folders
// when Finder subsequently copies the selection out of the staging area.
pub(in crate::session) fn quarantine(f: &File) -> Result<()> {
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs();
    let value = format!("0081;{now:x};Winvela;");
    let ret = unsafe {
        libc::fsetxattr(
            f.as_raw_fd(),
            c"com.apple.quarantine".as_ptr(),
            value.as_ptr().cast(),
            value.len(),
            0,
            0,
        )
    };
    if ret == 0 {
        Ok(())
    } else {
        Err(FAILED)
    }
}

#[derive(Clone, Copy)]
struct Request {
    stream: u32,
    index: u32,
    kind: u32,
    offset: u64,
    count: u32,
}
extern "C" {
    fn vk_file_request(
        s: Handle,
        stream: u32,
        index: u32,
        kind: u32,
        offset: u64,
        count: u32,
    ) -> i32;
    fn vk_file_reply(c: Handle, stream: u32, data: *const u8, len: u32) -> u32;
}

#[derive(Default)]
pub(super) struct Transfer {
    // 0 idle, 1 downloading, 102 preparing Finder selection, 103 sending.
    meter: Meter,
    // Negative values are one-shot errors consumed by the owning canvas.
    pub(super) status: i32,
    pub(super) offer: Option<Arc<Offer>>,
    last_access: Option<std::time::Instant>,
    request: Option<Request>,
    waiting: Option<(u32, mpsc::Sender<Vec<u8>>)>,
    complete: Option<(Staging, Vec<PathBuf>)>,
}
impl Transfer {
    pub(super) fn in_progress(&self) -> bool {
        self.status == 1
            || self.offer.is_some()
                && self
                    .last_access
                    .is_some_and(|at| at.elapsed() < Duration::from_secs(30))
    }
    pub(super) fn take_paths(&mut self) -> Option<Vec<u8>> {
        let (mut staging, paths) = self.complete.take()?;
        let data = serde_json::to_vec(&paths).ok()?;
        // The pasteboard owner now handles expiry of this directory.
        staging.0.clear();
        self.status = 0;
        Some(data)
    }
}
struct Job {
    shared: Arc<Shared>,
    revision: u64,
}
impl Job {
    fn lock(&self) -> Result<std::sync::MutexGuard<'_, Clipboard>> {
        let clip = self.shared.clip.lock().unwrap();
        if !clip.active
            || clip.revision != self.revision
            || self.shared.stop.load(Ordering::Acquire)
        {
            return Err(FAILED);
        }
        Ok(clip)
    }
    fn request(&self, index: usize, kind: u32, offset: u64, count: u32) -> Result<Vec<u8>> {
        let (tx, rx) = mpsc::channel();
        let mut clip = self.lock()?;
        clip.serial = clip.serial.wrapping_add(1);
        let stream = clip.serial;
        clip.files.request = Some(Request {
            stream,
            index: index as u32,
            kind,
            offset,
            count,
        });
        clip.files.waiting = Some((stream, tx));
        drop(clip);
        self.shared.wake(false);
        let bytes = rx
            .recv_timeout(Duration::from_secs(30))
            .map_err(|_| FAILED)?;
        if bytes.is_empty() || bytes.len() > count as usize {
            return Err(FAILED);
        }
        Ok(bytes)
    }
    fn download(&self, data: Zeroizing<Vec<u8>>) -> Result<()> {
        let mut entries = parse_while(&data, || self.lock().is_ok())?;
        drop(data);
        let mut total = 0;
        let huge = self.lock()?.huge;
        for (i, e) in entries.iter_mut().enumerate() {
            if e.size.is_none() {
                let buf = self.request(i, 1, 0, 8)?;
                e.size = Some(u64::from_le_bytes(buf.try_into().map_err(|_| FAILED)?));
            }
            check_size(e.size.unwrap(), huge)?;
            add_size(&mut total, e.size.unwrap())?;
        }
        let staging = Staging::new()?;
        let dir = File::open(&staging.0).map_err(|_| FAILED)?;
        // Space can change during a long copy. Keep a reserve for filesystem
        // metadata and check again as data and directories arrive.
        let space = |remaining: u64| -> Result<()> {
            let mut stats = std::mem::MaybeUninit::uninit();
            if unsafe { libc::fstatvfs(dir.as_raw_fd(), stats.as_mut_ptr()) } != 0 {
                return Err(FAILED);
            }
            let stats = unsafe { stats.assume_init() };
            let available = (stats.f_bavail as u64).saturating_mul(stats.f_frsize as u64);
            if available.saturating_sub(64 * 1024 * 1024) < remaining
                || available < 64 * 1024 * 1024
            {
                return Err(FAILED);
            }
            Ok(())
        };
        space(total)?;
        let mut roots = Vec::new();
        let mut root_names = HashSet::new();
        let mut dirs = HashSet::new();
        let mut done = 0u64;
        let mut checked = 0u64;
        self.lock()?.files.meter.start(total);
        for (i, entry) in entries.iter().enumerate() {
            self.lock().map(drop)?;
            if i > 0 && i % 1024 == 0 {
                space(total - done)?
            }
            let mut path = staging.0.clone();
            let mut parts = entry.relative.iter().peekable();
            while let Some(name) = parts.next() {
                path.push(name);
                if path.parent() == Some(staging.0.as_path()) && root_names.insert(path.clone()) {
                    roots.push(path.clone());
                }
                if (entry.dir || parts.peek().is_some()) && dirs.insert(path.clone()) {
                    if dirs.len() % 1024 == 0 {
                        space(total - done)?
                    }
                    DirBuilder::new()
                        .mode(0o700)
                        .create(&path)
                        .map_err(|_| FAILED)?;
                    quarantine(&File::open(&path).map_err(|_| FAILED)?)?;
                }
            }
            if entry.dir {
                continue;
            }
            let mut file = OpenOptions::new()
                .write(true)
                .create_new(true)
                .mode(0o600)
                .custom_flags(libc::O_NOFOLLOW_ANY)
                .open(&path)
                .map_err(|_| FAILED)?;
            quarantine(&file)?;
            let size = entry.size.unwrap();
            let mut offset = 0u64;
            while offset < size {
                let count = (size - offset).min(u64::from(BLOCK)) as u32;
                let buf = self.request(i, 2, offset, count)?;
                file.write_all(&buf).map_err(|_| FAILED)?;
                offset += buf.len() as u64;
                done += buf.len() as u64;
                if done - checked >= 128 * 1024 * 1024 {
                    space(total - done)?;
                    checked = done;
                }
                let repaint = self.lock()?.files.meter.received(buf.len());
                if repaint {
                    self.shared.gui.request_repaint();
                }
            }
            file.flush().map_err(|_| FAILED)?;
        }
        self.lock()?.files.complete = Some((staging, roots));
        Ok(())
    }
    fn upload(&self, data: &[u8]) -> Result<()> {
        let paths = serde_json::from_slice(data).map_err(|_| FAILED)?;
        let huge = self.lock()?.huge;
        let mut offer = Offer::build(paths, huge, || self.lock().is_ok())?;
        let mut clip = self.lock()?;
        clip.local = Some((FILES, Zeroizing::new(std::mem::take(&mut offer.list))));
        clip.files.offer = Some(Arc::new(offer));
        clip.files.status = 0;
        clip.files.last_access = Some(std::time::Instant::now());
        clip.outgoing = Some(FILES);
        Ok(())
    }
    fn fail(&self, code: i32) {
        if let Ok(mut clip) = self.lock() {
            clip.publish(0, &[]);
            clip.files.status = code;
        }
    }
    fn start(self, upload: bool, data: Zeroizing<Vec<u8>>) {
        let job = Self {
            shared: self.shared.clone(),
            revision: self.revision,
        };
        let thread = std::thread::Builder::new()
            .name("Clipboard files".into())
            .spawn(move || {
                let result = if upload {
                    job.upload(&data)
                } else {
                    job.download(data)
                };
                if let Err(code) = result {
                    job.fail(code)
                }
                job.shared.clipboard_changed();
            });
        if thread.is_err() {
            self.fail(FAILED);
            self.shared.clipboard_changed()
        }
    }
}
impl Session {
    pub(super) fn offer_files(&self, data: &[u8]) {
        let mut clip = self.shared.clip.lock().unwrap();
        clip.publish(0, &[]);
        if !clip.active || !clip.ready || !clip.can_files {
            clip.files.status = UNSUPPORTED;
            drop(clip);
            self.shared.clipboard_changed();
            return;
        }
        clip.files.status = 102;
        let job = Job {
            shared: self.shared.clone(),
            revision: clip.revision,
        };
        drop(clip);
        job.start(true, Zeroizing::new(data.to_vec()));
    }
    pub(super) fn download_files(&self, revision: u64, data: Zeroizing<Vec<u8>>) {
        Job {
            shared: self.shared.clone(),
            revision,
        }
        .start(false, data)
    }
    pub fn file_status(&self, progress: &mut Progress) -> i32 {
        let mut clip = self.shared.clip.lock().unwrap();
        if clip.files.status == 103 && !clip.files.in_progress() {
            clip.files.status = 0;
        }
        let status = clip.files.status;
        if matches!(status, 1 | 103) {
            *progress = clip.files.meter.snapshot(std::time::Instant::now());
        }
        if status < 0 {
            clip.files.status = 0
        }
        status
    }
}
impl Shared {
    pub(super) unsafe fn pump_files(&self, s: Handle) {
        let r = self.clip.lock().unwrap().files.request.take();
        if let Some(q) = r {
            if vk_file_request(s, q.stream, q.index, q.kind, q.offset, q.count) == 0 {
                vk_file_received(self, q.stream, std::ptr::null(), 0);
            }
        }
    }
}
#[no_mangle]
unsafe extern "C" fn vk_file_capability(s: &Shared, allow: i32, huge: i32) {
    let mut clip = s.clip.lock().unwrap();
    clip.can_files = allow != 0;
    clip.huge = allow != 0 && huge != 0;
}
#[no_mangle]
unsafe extern "C" fn vk_file_received(s: &Shared, stream: u32, ptr: *const u8, len: u32) {
    let mut clip = s.clip.lock().unwrap();
    if clip.files.waiting.as_ref().is_some_and(|v| v.0 == stream) {
        let (_, tx) = clip.files.waiting.take().unwrap();
        drop(clip);
        if !ptr.is_null() && len <= BLOCK {
            let _ = tx.send(std::slice::from_raw_parts(ptr, len as usize).to_vec());
        }
    }
}
#[no_mangle]
unsafe extern "C" fn vk_file_serve(
    s: &Shared,
    c: Handle,
    stream: u32,
    index: u32,
    kind: u32,
    offset: u64,
    count: u32,
) -> u32 {
    let clip = s.clip.lock().unwrap();
    let allowed = clip.active && clip.outgoing.is_none() && clip.accepted == Some(true);
    let revision = clip.revision;
    let offer = clip.files.offer.clone();
    drop(clip);
    if allowed {
        if let Some((offer, item)) = offer
            .as_ref()
            .and_then(|o| o.items.get(index as usize).map(|item| (o, item)))
        {
            let began = std::time::Instant::now();
            let bytes = item.read(kind, offset, count);
            let mut clip = s.clip.lock().unwrap();
            if clip.revision == revision && clip.active {
                if let Ok(data) = bytes {
                    clip.files.last_access = Some(std::time::Instant::now());
                    let rc = vk_file_reply(c, stream, data.as_ptr(), data.len() as u32);
                    if rc == 0 && kind == 2 && !data.is_empty() {
                        let files = &mut clip.files;
                        if files.status != 103 {
                            files.meter.start_at(offer.total, began);
                            files.status = 103;
                        }
                        let start = item.base + offset;
                        let repaint = files.meter.sent(start, start + data.len() as u64);
                        if files.meter.finished() {
                            files.status = 0
                        }
                        drop(clip);
                        if repaint {
                            s.gui.request_repaint()
                        }
                    }
                    return rc;
                }
                clip.publish(0, &[]);
                clip.files.status = FAILED;
                drop(clip);
                s.gui.request_repaint();
            }
        }
    }
    vk_file_reply(c, stream, std::ptr::null(), 0)
}

#[cfg(test)]
mod tests {
    use super::*;
    fn record(name: &str) -> Vec<u8> {
        let mut out = vec![0; 4 + RECORD];
        put(&mut out, 0, 1);
        put(&mut out, 4, ATTRIBUTES | SIZE);
        for (pair, ch) in out[76..].chunks_exact_mut(2).zip(name.encode_utf16()) {
            pair.copy_from_slice(&ch.to_le_bytes());
        }
        out
    }
    #[test]
    fn validate_remote_tree_before_creating_files() {
        for bad in [
            "..",
            "../file",
            r"..\file",
            r"\foo",
            r"a\\b",
            r"C:\dir",
            r"a\..\b",
            "file:stream",
            r"a\CON.txt",
            "/abs",
            r"a\LPT1",
            "odd.",
            "end ",
            "",
            "local/file",
        ] {
            assert!(parse(&record(bad)).is_err());
        }
        let mut list = record(r"папка\file");
        assert_eq!(
            parse(&list).unwrap()[0].relative,
            PathBuf::from("папка/file")
        );
        put(&mut list, 40, REPARSE);
        assert!(parse(&list).is_err());
        assert!(parse(&list[1..]).is_err());
        let mut two = record("Hello");
        two.extend_from_slice(&record("hello")[4..]);
        put(&mut two, 0, 2);
        assert!(parse(&two).is_err());
        assert!(parse(&record(&"x".repeat(260))).is_err());
        let mut sum = 1;
        add_size(&mut sum, u32::MAX as u64).unwrap();
        assert_eq!(sum, 1u64 << 32);
        assert_eq!(add_size(&mut sum, u64::MAX), Err(LIMIT));
    }

    #[test]
    fn local_selection_cannot_expand_after_paste() {
        let temp = Staging::new().unwrap();
        let file = temp.0.join("a.txt");
        fs::write(&file, b"sample").unwrap();
        let offer = Offer::build(vec![file.clone()], true, || true).unwrap();
        let entries = parse(&offer.list).unwrap();
        assert_eq!(entries[0].relative, PathBuf::from("a.txt"));
        assert_eq!(entries[0].size, Some(6));
        let item = &offer.items[0];
        assert_eq!(item.read(2, 3, 999).unwrap(), b"ple");
        assert_eq!(item.read(1, 0, 8).unwrap(), 6u64.to_le_bytes());
        assert!(item.read(2, 7, 1).is_err());
        assert!(item.read(2, 1, u32::MAX).is_err());
        assert!(item.read(3, 0, 8).is_err());
        let target = temp.0.join("moved");
        fs::rename(&file, &target).unwrap();
        std::os::unix::fs::symlink(&target, &file).unwrap();
        assert!(item.read(2, 0, 6).is_err());
        assert!(Offer::build(vec![file], true, || true).is_err());
        assert!(Offer::build(vec![temp.0.clone()], true, || true).is_err());
    }

    #[test]
    fn file_format_is_mapped_by_name_and_late_replies_are_ignored() {
        let mut c = Clipboard {
            active: true,
            ready: true,
            ..Default::default()
        };
        c.begin_copy();
        c.remote(13, 0xdc11);
        assert_eq!(c.files.status, UNSUPPORTED);
        assert!(c.next().is_none());
        c.can_files = true;
        c.begin_copy();
        c.remote(13, 0xdc11);
        assert!(c.next().is_none());
        assert!(c.begin_files());
        assert!(c.files.in_progress());
        assert_eq!(c.next(), Some((0xdc11, true)));
        c.remote(8, 0);
        c.receive(&record("old"));
        assert!(c.incoming.is_none());
        assert_eq!(c.next(), Some((8, true)));
        let (tx, rx) = mpsc::channel();
        c.files.waiting = Some((42, tx));
        c.select(false);
        assert!(matches!(
            rx.try_recv(),
            Err(mpsc::TryRecvError::Disconnected)
        ));
    }
}

#[cfg(test)]
mod large_tests {
    use super::*;
    #[test]
    fn huge_offers_preserve_high_words_and_legacy_peers_accept_large_totals() {
        let tmp = Staging::new().unwrap();
        let high = 1u64 << 32;
        let path = tmp.0.join("large.bin");
        let f = File::create(&path).unwrap();
        f.set_len(high + 256).unwrap();
        f.write_all_at(b"test", high + 33).unwrap();
        drop(f);
        let offer = Offer::build(vec![path.clone()], true, || true).unwrap();
        assert_eq!(parse(&offer.list).unwrap()[0].size, Some(high + 256));
        assert_eq!(offer.items[0].read(2, high + 33, 4).unwrap(), b"test");
        assert_eq!(
            offer.items[0].read(1, 0, 8).unwrap(),
            (high + 256).to_le_bytes()
        );
        assert!(matches!(
            Offer::build(vec![path.clone()], false, || true),
            Err(NEED_HUGE)
        ));
        let mut paths = Vec::new();
        for i in 0..5 {
            let p = tmp.0.join(format!("part{i}"));
            File::create(&p).unwrap().set_len(1 << 30).unwrap();
            paths.push(p);
        }
        let offer = Offer::build(paths, false, || true).unwrap();
        assert_eq!(offer.total, 5u64 << 30);
    }
    #[test]
    fn more_than_4096_entries_and_over_32_mib_of_descriptors() {
        let tmp = Staging::new().unwrap();
        for i in 0..4110 {
            File::create(tmp.0.join(format!("{i}"))).unwrap();
        }
        let offer = Offer::build(vec![tmp.0.clone()], false, || true).unwrap();
        assert_eq!(parse(&offer.list).unwrap().len(), 4111);
        let mut list = vec![0; 4];
        put(&mut list, 0, 60000);
        for i in 0..60000 {
            let mut r = [0u8; RECORD];
            for (dst, c) in r[72..]
                .chunks_exact_mut(2)
                .zip(format!("{i}").encode_utf16())
            {
                dst.copy_from_slice(&c.to_le_bytes());
            }
            list.extend_from_slice(&r);
        }
        assert!(list.len() > MAX_BYTES);
        assert_eq!(parse(&list).unwrap().len(), 60000);
    }
}
