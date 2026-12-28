// Build a flat, parent-first plan. Even an untrusted, deeply nested SFTP tree
// uses one open directory handle at a time and no recursion on the worker stack.
use super::{canceled, next_row, Direction, FileResult, Pair, Pipe, Sftp, EXISTS, FAILED, LINK};
use std::{
    collections::HashSet,
    fs::{self, File, OpenOptions},
    io,
    os::unix::fs::{MetadataExt, OpenOptionsExt},
    path::{Path, PathBuf},
};

pub(super) fn component(name: &Path) -> FileResult<&str> {
    name.to_str()
        .filter(|n| !matches!(*n, "" | "." | "..") && !n.contains(['/', '\\', '\0']))
        .ok_or(FAILED)
}

fn checked_name(path: &Path) -> FileResult<&str> {
    let text = path.to_str().ok_or(FAILED)?;
    if !path.is_absolute() || text.split('/').any(|s| matches!(s, "." | "..")) {
        return Err(FAILED);
    }
    component(Path::new(path.file_name().ok_or(FAILED)?))
}

pub(super) fn check_absent(sftp: &Sftp, dest: &Path, way: Direction) -> FileResult<()> {
    let missing = if way == Direction::Upload {
        sftp.lstat(dest).map(|_| ()).map_err(io::Error::from)
    } else {
        fs::symlink_metadata(dest).map(|_| ())
    };
    match missing {
        Ok(_) => Err(EXISTS),
        Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(()),
        Err(_) => Err(FAILED),
    }
}

// A selected local file must not be replaced between discovery and upload.
#[derive(Clone, Copy, PartialEq)]
pub(super) struct Identity {
    device: u64,
    inode: u64,
    modified: (i64, i64),
}

impl Identity {
    pub(super) fn of(stat: &fs::Metadata) -> Self {
        Self {
            device: stat.dev(),
            inode: stat.ino(),
            modified: (stat.mtime(), stat.mtime_nsec()),
        }
    }
}

pub(super) struct Entry {
    pub relative: PathBuf,
    pub size: Option<u64>, // None is a directory, Some(0) is an empty file.
    pub identity: Option<Identity>,
}

impl Entry {
    pub(super) fn at(&self, base: &Path) -> PathBuf {
        if self.relative.as_os_str().is_empty() {
            base.to_owned()
        } else {
            base.join(&self.relative)
        }
    }

    pub(super) fn open_local(&self, path: &Path) -> FileResult<File> {
        let file = OpenOptions::new()
            .read(true)
            .custom_flags(libc::O_NOFOLLOW_ANY | libc::O_NONBLOCK)
            .open(path)
            .map_err(|_| FAILED)?;
        let stat = file.metadata().map_err(|_| FAILED)?;
        let matches = match self.size {
            Some(n) => stat.is_file() && stat.len() == n,
            None => stat.is_dir(),
        };
        if !matches || Some(Identity::of(&stat)) != self.identity {
            return Err(FAILED);
        }
        Ok(file)
    }
}

pub(super) struct Tree {
    pub source: PathBuf,
    pub dest: PathBuf,
    pub entries: Vec<Entry>,
}

#[derive(Default)]
pub(super) struct Plan {
    pub trees: Vec<Tree>,
    pub total: u64,
    pub count: usize,
    metadata_size: usize,
}

impl Plan {
    pub(super) fn build(
        sftp: &Sftp,
        pipe: &Pipe,
        way: Direction,
        items: Vec<Pair>,
    ) -> FileResult<Self> {
        if items.is_empty() {
            return Err(FAILED);
        }
        let mut plan = Plan::default();
        let mut targets = HashSet::new();
        for Pair { local, remote } in items {
            canceled(pipe)?;
            let name = checked_name(&local)?;
            if checked_name(&remote)? != name {
                return Err(FAILED);
            }
            // macOS /tmp and /var are system links. Resolve only the selected
            // parent, never a selected file or any child of a selected folder.
            let local = local
                .parent()
                .ok_or(FAILED)?
                .canonicalize()
                .map_err(|_| FAILED)?
                .join(name);
            // Drop trailing separators before lstat so a directory symlink
            // cannot be dereferenced by an implicit trailing slash.
            let remote = remote.parent().ok_or(FAILED)?.join(name);
            let (source, dest) = match way {
                Direction::Upload => (local, remote),
                Direction::Download => (remote, local),
            };
            if !targets.insert(dest.clone()) {
                return Err(EXISTS);
            }
            check_absent(sftp, &dest, way)?;
            let mut tree = Tree {
                source,
                dest,
                entries: Vec::new(),
            };
            plan.add(&mut tree, PathBuf::new(), sftp, way, None)?;
            let mut cursor = 0;
            while cursor < tree.entries.len() {
                canceled(pipe)?;
                let entry = &tree.entries[cursor];
                cursor += 1;
                if entry.size.is_some() {
                    continue;
                }
                let path = entry.at(&tree.source);
                let relative = entry.relative.clone();
                match way {
                    Direction::Upload => {
                        let _dir = entry.open_local(&path)?;
                        for child in fs::read_dir(&path).map_err(|_| FAILED)? {
                            canceled(pipe)?;
                            let name = child.map_err(|_| FAILED)?.file_name();
                            let name = component(Path::new(&name))?;
                            plan.add(&mut tree, relative.join(name), sftp, way, None)?;
                        }
                    }
                    Direction::Download => {
                        // Recheck a child at descent. The listing can already
                        // be stale by the time a large folder is processed.
                        if !entry.relative.as_os_str().is_empty()
                            && !sftp.lstat(&path).map_err(|_| FAILED)?.is_dir()
                        {
                            return Err(LINK);
                        }
                        let mut dir = sftp.opendir(&path).map_err(|_| FAILED)?;
                        let mut seen = HashSet::new();
                        while let Some((name, stat)) = next_row(&mut dir, pipe)? {
                            if name.as_os_str() == "." || name.as_os_str() == ".." {
                                continue;
                            }
                            let child = relative.join(component(&name)?);
                            if !seen.insert(name) {
                                return Err(EXISTS);
                            }
                            plan.add(&mut tree, child, sftp, way, Some(stat))?;
                        }
                    }
                }
            }
            plan.trees.push(tree);
        }
        Ok(plan)
    }

    fn add(
        &mut self,
        tree: &mut Tree,
        relative: PathBuf,
        sftp: &Sftp,
        way: Direction,
        listed: Option<ssh2::FileStat>,
    ) -> FileResult<()> {
        // Limit untrusted listing metadata, never the bytes in a file.
        self.metadata_size += 160 + relative.as_os_str().len();
        if self.metadata_size > 128 * 1024 * 1024 {
            return Err(FAILED);
        }
        let mut entry = Entry {
            relative,
            size: None,
            identity: None,
        };
        let path = entry.at(&tree.source);
        let local = entry.at(if way == Direction::Upload {
            &tree.source
        } else {
            &tree.dest
        });
        if local.as_os_str().len() >= libc::PATH_MAX as usize {
            return Err(FAILED);
        }
        match way {
            Direction::Upload => {
                let stat = fs::symlink_metadata(path).map_err(|_| FAILED)?;
                if stat.is_file() {
                    entry.size = Some(stat.len());
                } else if !stat.is_dir() {
                    return Err(LINK);
                }
                entry.identity = Some(Identity::of(&stat));
            }
            Direction::Download => {
                // READDIR usually supplies all attributes needed for sizing.
                // Avoid one network round trip per file here. Validate again
                // with LSTAT immediately before using each source.
                let stat = match listed {
                    Some(s) if s.file_type().is_symlink() => return Err(LINK),
                    Some(s) if s.is_dir() || (s.is_file() && s.size.is_some()) => s,
                    _ => sftp.lstat(&path).map_err(|_| FAILED)?,
                };
                if stat.is_file() {
                    entry.size = Some(stat.size.ok_or(FAILED)?);
                } else if !stat.is_dir() {
                    return Err(LINK);
                }
            }
        }
        if let Some(size) = entry.size {
            self.total = self.total.checked_add(size).ok_or(FAILED)?;
            self.count += 1;
        }
        tree.entries.push(entry);
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn paths_require_a_safe_basename_and_one_child_component() {
        for invalid in [
            "",
            ".",
            "..",
            "/",
            "../secret",
            "folder/file",
            "folder/",
            "a\\b",
            "x\0",
        ] {
            assert!(component(Path::new(invalid)).is_err());
        }
        for invalid in [
            "/",
            "relative/file",
            "/folder/../file",
            "/folder/.",
            "/folder/..",
        ] {
            assert!(checked_name(Path::new(invalid)).is_err());
        }
        assert_eq!(checked_name(Path::new("/папка/深い/")), Ok("深い"));
        assert_eq!(component(Path::new(".hidden")), Ok(".hidden"));
    }

    #[test]
    fn upload_does_not_follow_a_swapped_parent_even_to_the_same_file() {
        use std::os::unix::fs::symlink;
        let root =
            super::super::staging(&std::env::temp_dir().canonicalize().unwrap().join("test"))
                .unwrap();
        let folder = root.join("folder");
        let source = folder.join("file");
        fs::create_dir_all(&folder).unwrap();
        fs::write(&source, b"ok").unwrap();
        let entry = Entry {
            relative: PathBuf::from("folder/file"),
            size: Some(2),
            identity: Some(Identity::of(&source.metadata().unwrap())),
        };
        assert!(entry.open_local(&source).is_ok());
        fs::rename(&folder, root.join("moved")).unwrap();
        symlink(root.join("moved"), &folder).unwrap();
        assert!(entry.open_local(&source).is_err());
        fs::remove_dir_all(root).unwrap();
    }
}
