mod plan;
use super::{wait, Pipe, Shared, State, Transport};
use crate::library::Ret;
use plan::{check_absent, Entry, Identity, Plan, Tree};
use serde::Deserialize;
use serde_json::{json, Value};
use ssh2::{ErrorCode, OpenFlags, OpenType, RenameFlags, Sftp};
use std::{
    ffi::CString,
    fs::{self, OpenOptions},
    io::{self, Read, Write},
    os::unix::{
        ffi::OsStrExt,
        fs::{DirBuilderExt, OpenOptionsExt},
        net::UnixStream,
    },
    path::{Path, PathBuf},
    sync::atomic::Ordering::*,
    time::{Duration, Instant},
};
const FAILED: &str = "error.sftp";
const LINK: &str = "error.sftpLink";
const EXISTS: &str = "error.exists";
const CANCELED: &str = "error.canceled";
type FileResult<T> = Result<T, &'static str>;

#[derive(Deserialize)]
#[serde(tag = "action", rename_all = "lowercase")]
pub(super) enum Request {
    List { path: PathBuf },
    Upload(Selection),
    Download(Selection),
}

#[derive(Deserialize)]
#[serde(untagged)]
pub(super) enum Selection {
    Batch { items: Vec<Pair> },
    Single(Pair),
}

#[derive(Deserialize)]
pub(super) struct Pair {
    local: PathBuf,
    remote: PathBuf,
}

#[derive(Clone, Copy, PartialEq)]
enum Direction {
    Upload,
    Download,
}

fn canceled(pipe: &Pipe) -> FileResult<()> {
    if pipe.cancel.load(Acquire) {
        Err(CANCELED)
    } else {
        Ok(())
    }
}
fn next_row(dir: &mut ssh2::File, pipe: &Pipe) -> FileResult<Option<(PathBuf, ssh2::FileStat)>> {
    canceled(pipe)?;
    match dir.readdir() {
        Ok(row) => Ok(Some(row)),
        // File::readdir reports LIBSSH2_ERROR_FILE at the end of a directory.
        Err(e) if e.code() == ErrorCode::Session(-16) => Ok(None),
        Err(_) => Err(FAILED),
    }
}

fn list(sftp: &Sftp, path: &Path, pipe: &Pipe) -> FileResult<Value> {
    let path = sftp.realpath(path).map_err(|_| FAILED)?;
    if !path.is_absolute() || path.to_str().is_none() {
        return Err(FAILED);
    }
    let mut dir = sftp.opendir(&path).map_err(|_| FAILED)?;
    let mut items = Vec::new();
    let mut size = 0;
    while let Some((name, stat)) = next_row(&mut dir, pipe)? {
        let Ok(name) = plan::component(&name) else {
            continue;
        };
        // Bound memory used by one untrusted directory listing. Transfers stream.
        size += name.len() + 128;
        if size > 16 * 1024 * 1024 {
            return Err(FAILED);
        }
        items.push(
            json!({"name":name,"dir":stat.is_dir(),"file":stat.is_file(),
            "size":stat.size.unwrap_or_default(),"mtime":stat.mtime.unwrap_or_default()}),
        );
    }
    Ok(json!({"event":"list","path":path,"items":items}))
}

struct Progress<'a> {
    shared: &'a Shared,
    pipe: &'a Pipe,
    total: u64,
    count: usize,
    done: u64,
    index: usize,
    last: Instant,
    block: Vec<u8>,
}

impl Progress<'_> {
    fn publish(&mut self, name: &str, force: bool) {
        if !force
            && (self.last.elapsed() < Duration::from_millis(160)
                || self.pipe.output.lock().unwrap().len() >= super::MAX_OUTPUT)
        {
            return;
        }
        self.last = Instant::now();
        let event = json!({
            "event":"progress", "done":self.done, "total":self.total,
            "index":self.index, "count":self.count, "name":name,
        });
        self.pipe
            .publish(self.shared, event.to_string().into_bytes());
    }

    fn copy(
        &mut self,
        path: &Path,
        src: &mut impl Read,
        dst: &mut impl Write,
        mut remaining: u64,
    ) -> FileResult<()> {
        let name = path.file_name().and_then(|s| s.to_str()).ok_or(FAILED)?;
        self.index += 1;
        self.publish(name, self.index == 1);
        while remaining > 0 {
            canceled(self.pipe)?;
            let count = remaining.min(self.block.len() as u64) as usize;
            let got = src.read(&mut self.block[..count]).map_err(|_| FAILED)?;
            if got == 0 {
                return Err(FAILED);
            }
            canceled(self.pipe)?;
            dst.write_all(&self.block[..got]).map_err(|_| FAILED)?;
            remaining -= got as u64;
            self.done += got as u64;
            self.publish(name, false);
        }
        canceled(self.pipe)?;
        dst.flush().map_err(|_| FAILED)?;
        self.publish(name, self.index == self.count);
        Ok(())
    }
}

fn staging(path: &Path) -> FileResult<PathBuf> {
    if !path.is_absolute() || path.file_name().is_none() {
        return Err(FAILED);
    }
    let mut nonce = [0u8; 16];
    getrandom::fill(&mut nonce).map_err(|_| FAILED)?;
    Ok(path.with_file_name(format!(".winvela-{:032x}.part", u128::from_ne_bytes(nonce))))
}
fn commit_download(src: &Path, dst: &Path) -> FileResult<()> {
    let cstr = |path: &Path| CString::new(path.as_os_str().as_bytes()).map_err(|_| FAILED);
    let (a, b) = (cstr(src)?, cstr(dst)?);
    // RENAME_EXCL handles files and symlinks created during the transfer.
    if unsafe { libc::renamex_np(a.as_ptr(), b.as_ptr(), libc::RENAME_EXCL) } == 0 {
        return Ok(());
    }
    Err(local_error(io::Error::last_os_error()))
}
fn local_error(e: io::Error) -> &'static str {
    if e.kind() == io::ErrorKind::AlreadyExists {
        EXISTS
    } else {
        FAILED
    }
}

fn download(
    progress: &mut Progress<'_>,
    sftp: &Sftp,
    entry: &Entry,
    remote: &Path,
    local: &Path,
    created: &mut usize,
) -> FileResult<()> {
    let quarantine = crate::session::clipboard::quarantine;
    let Some(size) = entry.size else {
        if !sftp.lstat(remote).map_err(|_| FAILED)?.is_dir() {
            return Err(LINK);
        }
        fs::DirBuilder::new()
            .mode(0o700)
            .create(local)
            .map_err(local_error)?;
        *created += 1;
        let dir = OpenOptions::new()
            .read(true)
            .custom_flags(libc::O_NOFOLLOW_ANY | libc::O_DIRECTORY)
            .open(local)
            .map_err(|_| FAILED)?;
        return quarantine(&dir).map_err(|_| FAILED);
    };
    if !sftp.lstat(remote).map_err(|_| FAILED)?.is_file() {
        return Err(LINK);
    }
    let mut src = sftp.open(remote).map_err(|_| FAILED)?;
    let stat = src.stat().map_err(|_| FAILED)?;
    if !stat.is_file() || stat.size != Some(size) {
        return Err(FAILED);
    }
    let mut dst = OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .custom_flags(libc::O_NOFOLLOW_ANY)
        .open(local)
        .map_err(local_error)?;
    *created += 1;
    quarantine(&dst).map_err(|_| FAILED)?;
    progress.copy(remote, &mut src, &mut dst, size)?;
    dst.sync_all().map_err(|_| FAILED)
}

fn upload(
    progress: &mut Progress<'_>,
    sftp: &Sftp,
    entry: &Entry,
    local: &Path,
    remote: &Path,
    created: &mut usize,
) -> FileResult<()> {
    let Some(size) = entry.size else {
        sftp.mkdir(remote, 0o700).map_err(|_| FAILED)?;
        *created += 1;
        return Ok(());
    };
    let mut src = entry.open_local(local)?;
    let mut dst = sftp
        .open_mode(
            remote,
            OpenFlags::WRITE | OpenFlags::EXCLUSIVE,
            0o600,
            OpenType::File,
        )
        .map_err(|_| FAILED)?;
    *created += 1;
    let result = progress.copy(local, &mut src, &mut dst, size);
    let closed = dst.close().map_err(|_| FAILED);
    result.and(closed)?;
    let stat = src.metadata().map_err(|_| FAILED)?;
    if stat.len() != size || Some(Identity::of(&stat)) != entry.identity {
        return Err(FAILED);
    }
    Ok(())
}

// Stage a complete top-level item under a random sibling name. Keep the
// already committed items if a later item fails or the user cancels.
fn transfer_tree(
    progress: &mut Progress<'_>,
    sftp: &Sftp,
    way: Direction,
    tree: Tree,
) -> FileResult<()> {
    let temp = staging(&tree.dest)?;
    let mut created = 0;
    let result = (|| {
        for entry in &tree.entries {
            canceled(progress.pipe)?;
            let src = entry.at(&tree.source);
            let dst = entry.at(&temp);
            match way {
                Direction::Upload => upload(progress, sftp, entry, &src, &dst, &mut created)?,
                Direction::Download => download(progress, sftp, entry, &src, &dst, &mut created)?,
            }
        }
        canceled(progress.pipe)?;
        if way == Direction::Download {
            return commit_download(&temp, &tree.dest);
        }
        check_absent(sftp, &tree.dest, way)?;
        canceled(progress.pipe)?;
        sftp.rename(&temp, &tree.dest, Some(RenameFlags::empty()))
            .map_err(|_| {
                if sftp.lstat(&tree.dest).is_ok() {
                    EXISTS
                } else {
                    FAILED
                }
            })
    })();
    if result.is_err() {
        // Never recurse into a destination on cleanup. Remove only the
        // entries this transfer created, in child-before-parent order.
        for entry in tree.entries[..created].iter().rev() {
            let path = entry.at(&temp);
            match (way, entry.size) {
                (Direction::Upload, Some(_)) => {
                    let _ = sftp.unlink(&path);
                }
                (Direction::Upload, None) => {
                    let _ = sftp.rmdir(&path);
                }
                (Direction::Download, Some(_)) => {
                    let _ = fs::remove_file(&path);
                }
                (Direction::Download, None) => {
                    let _ = fs::remove_dir(&path);
                }
            }
        }
    }
    result
}

fn handle(shared: &Shared, pipe: &Pipe, sftp: &Sftp, req: Request) -> FileResult<Value> {
    canceled(pipe)?;
    let (way, selection) = match req {
        Request::List { path } => return list(sftp, &path, pipe),
        Request::Upload(selection) => (Direction::Upload, selection),
        Request::Download(selection) => (Direction::Download, selection),
    };
    let items = match selection {
        Selection::Single(item) => vec![item],
        Selection::Batch { items } => {
            pipe.publish(shared, json!({"event":"scanning"}).to_string().into_bytes());
            items
        }
    };
    let plan = Plan::build(sftp, pipe, way, items)?;
    let mut progress = Progress {
        shared,
        pipe,
        total: plan.total,
        count: plan.count,
        done: 0,
        index: 0,
        last: Instant::now(),
        block: vec![0u8; 128 * 1024],
    };
    if plan.count == 0 {
        progress.publish("", true);
    }
    for tree in plan.trees {
        transfer_tree(&mut progress, sftp, way, tree)?;
    }
    Ok(json!({"event":"done"}))
}

pub(super) fn run(
    shared: &Shared,
    pipe: &Pipe,
    transport: &Transport,
    wake: &mut UnixStream,
) -> Ret<()> {
    let sftp = transport.sftp().map_err(|_| FAILED)?;
    shared.status(State::Active);
    while !shared.stop.load(Acquire) {
        let req = pipe.request.lock().unwrap().take();
        if let Some(request) = req {
            let event = handle(shared, pipe, &sftp, request)
                .unwrap_or_else(|msg| json!({"event":"error","message":msg}));
            pipe.busy.store(false, Release);
            pipe.publish(shared, event.to_string().into_bytes());
        } else if wait(wake, transport, 0, 30000)? {
            // Check idle connections without retaining a directory handle.
            sftp.realpath(Path::new(".")).map_err(|_| super::CLOSED)?;
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn exclusive_commit_never_replaces_a_file_or_symlink() {
        use std::os::unix::fs::symlink;
        let base = staging(&std::env::temp_dir().join("test")).unwrap();
        fs::create_dir(&base).unwrap();
        let src = base.join("data.part");
        let dest = base.join("data");
        fs::write(&src, b"new").unwrap();
        fs::write(&dest, b"existing").unwrap();
        assert_eq!(commit_download(&src, &dest), Err(EXISTS));
        assert_eq!(fs::read(&dest).unwrap(), b"existing");
        fs::remove_file(&dest).unwrap();
        symlink(base.join("missing"), &dest).unwrap();
        assert_eq!(commit_download(&src, &dest), Err(EXISTS));
        fs::remove_file(&dest).unwrap();
        commit_download(&src, &dest).unwrap();
        assert_eq!(fs::read(&dest).unwrap(), b"new");
        fs::remove_dir_all(base).unwrap();
    }
}
