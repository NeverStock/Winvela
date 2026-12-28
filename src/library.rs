pub mod vpn;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::{
    collections::{BTreeMap, BTreeSet},
    ffi::{c_char, CString},
    fs::{self, File, OpenOptions},
    io::{self, Write},
    os::unix::{
        fs::{DirBuilderExt, OpenOptionsExt},
        io::AsRawFd,
    },
    path::{Path, PathBuf},
};
use zeroize::Zeroizing;
pub type Secret = Zeroizing<String>;
pub type Ret<T> = Result<T, String>;
pub const DEFAULT_SIZE: [u32; 2] = [1280, 800];

pub const SCALES: [u32; 9] = [100, 125, 150, 175, 200, 250, 300, 400, 500];
fn standard_scale() -> u32 {
    100
}
fn new_id() -> String {
    let mut b = [0u8; 16];
    getrandom::fill(&mut b).expect("macOS RNG");
    format!("{:032x}", u128::from_be_bytes(b))
}

#[derive(Clone, Copy, Debug, Default, Serialize, Deserialize, PartialEq)]
pub struct Audio {
    pub playback: bool,
    pub microphone: bool,
    #[serde(default)]
    pub live: bool,
}

#[derive(Clone, Copy, Debug, Default, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum Protocol {
    #[default]
    Rdp,
    Vnc,
    Ssh,
    Sftp,
}
impl Protocol {
    pub fn ssh(self) -> bool {
        matches!(self, Self::Ssh | Self::Sftp)
    }
    fn is_rdp(&self) -> bool {
        *self == Self::Rdp
    }
    fn port(self) -> u16 {
        match self {
            Self::Rdp => 3389,
            Self::Vnc => 5900,
            Self::Ssh | Self::Sftp => 22,
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
#[serde(deny_unknown_fields)]
pub struct Record {
    // Never infer the protocol from a port. Old RDP-only lists retain their format.
    #[serde(default, skip_serializing_if = "Protocol::is_rdp")]
    pub kind: Protocol,
    pub id: String,
    pub name: String,
    pub host: String,
    pub port: u16,
    pub user: String,
    pub folder: String,
    pub size: [u32; 2],
    // Older versions reject unknown JSON keys. Keep display settings
    // in independent files. Legacy profiles with no fit entry stay fixed.
    #[serde(skip)]
    pub fit_window: bool,
    #[serde(skip)]
    pub separate: bool,
    #[serde(skip, default = "standard_scale")]
    pub scale: u32,
    pub udp: bool,
    #[serde(skip)]
    pub audio: Audio,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub key: Option<String>,
    // User-selected SSH key location. The file contents and passphrase never
    // enter the profile or the password store.
    #[serde(skip)]
    pub private_key: Option<PathBuf>,
    // Only an explicit reference to an SSH profile on this same computer.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub ssh_tunnel: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub vpn: Option<String>,
}
impl Default for Record {
    fn default() -> Self {
        Self {
            kind: Protocol::Rdp,
            id: new_id(),
            name: String::new(),
            host: String::new(),
            port: 3389,
            user: String::new(),
            folder: String::new(),
            size: DEFAULT_SIZE,
            fit_window: true,
            separate: false,
            scale: standard_scale(),
            udp: true,
            audio: Audio::default(),
            key: None,
            private_key: None,
            ssh_tunnel: None,
            vpn: None,
        }
    }
}
impl Record {
    fn category(&self) -> &'static str {
        if self.vpn.is_some() {return VPN_CONNECTIONS;}
        match self.kind {
            Protocol::Rdp => FILE,
            Protocol::Ssh | Protocol::Sftp => SSH,
            Protocol::Vnc if self.ssh_tunnel.is_some() => TUNNELS,
            Protocol::Vnc => VNC,
        }
    }
    pub fn valid_identity(&self) -> bool {
        self.private_key.as_ref().is_none_or(|path| {
            self.kind.ssh() && path.is_absolute() && path.file_name().is_some()
                && path.to_str().is_some_and(|s| !s.contains(['\0', '\r', '\n']))
        })
    }
    pub fn target_eq(&self, b: &Self) -> bool {
        self.kind == b.kind && self.host.eq_ignore_ascii_case(&b.host)
            && self.port == b.port && self.user == b.user && self.ssh_tunnel == b.ssh_tunnel
    }
    pub fn address(&self) -> String {
        if self.port == self.kind.port() {
            self.host.clone()
        } else if self.host.contains(':') {
            format!("[{}]:{}", self.host, self.port)
        } else {
            format!("{}:{}", self.host, self.port)
        }
    }
    pub fn valid_size([w, h]: [u32; 2]) -> bool {
        (320..=8192).contains(&w)
            && (200..=8192).contains(&h)
            && u64::from(w) * u64::from(h) <= 16_777_216
    }
    // Winvela Access stores a non-empty login and a secret as one pair.
    // Classic VNC does not send a login to the server.
    fn credential_user(&self) -> &str {
        match self.kind {
            Protocol::Rdp | Protocol::Ssh | Protocol::Sftp => &self.user,
            Protocol::Vnc => "VNC",
        }
    }
    // Preserve existing RDP accounts. Separate keys even for identical endpoints.
    fn account(&self) -> Option<CString> {
        let key = self.key.as_ref()?;
        let mut hash = Sha256::new();
        for part in [&self.id, key, &self.host.to_ascii_lowercase()] {
            hash.update((part.len() as u64).to_le_bytes());
            hash.update(part.as_bytes())
        }
        hash.update(self.port.to_le_bytes());
        match self.kind {
            Protocol::Rdp => {},
            Protocol::Vnc => {
                hash.update(b"winvela/vnc");
                if let Some(id) = &self.ssh_tunnel {
                    hash.update(b"/ssh/");
                    hash.update(id.as_bytes());
                }
            }
            Protocol::Ssh => hash.update(b"winvela/ssh"),
            Protocol::Sftp => hash.update(b"winvela/sftp"),
        }
        Some(CString::new(format!("{:x}", hash.finalize())).unwrap())
    }
    fn vault(&self, login_only: bool, silent: bool) -> Ret<Zeroizing<Vec<u8>>> {
        let account = self.account().ok_or("error.password")?;
        let mut bytes = Zeroizing::new(vec![0u8; 8192]);
        let mut len = 0;
        status(unsafe {
            vk_load(
                account.as_ptr(),
                bytes.as_mut_ptr(),
                bytes.len(),
                &mut len,
                login_only.into(),
                silent.into(),
            )
        })?;
        bytes.truncate(len);
        Ok(bytes)
    }
    fn login(&self) -> Ret<String> {
        let bytes = self.vault(true, true)?;
        let user = std::str::from_utf8(&bytes).map_err(|_| "error.passwordMismatch")?;
        if user.is_empty() || user.contains('\0') {
            return Err("error.passwordMismatch".into());
        }
        Ok(user.to_owned())
    }
    pub fn secret(&self) -> Ret<Secret> {
        self.read_password(false)
    }
    fn read_password(&self, silent: bool) -> Ret<Secret> {
        let bytes = self.vault(false, silent)?;
        let (user, pass) = std::str::from_utf8(&bytes)
            .ok()
            .and_then(|s| s.split_once('\0'))
            .ok_or("error.passwordMismatch")?;
        if user != self.credential_user() || user.is_empty() || pass.is_empty() || pass.contains('\0') {
            return Err("error.passwordMismatch".into());
        }
        Ok(Zeroizing::new(pass.to_owned()))
    }
}
extern "C" {
    fn vk_store(id: *const c_char, value: *const u8, len: usize, login_len: usize) -> i32;
    fn vk_load(
        id: *const c_char,
        value: *mut u8,
        capacity: usize,
        len: *mut usize,
        login_only: i32,
        silent: i32,
    ) -> i32;
    fn vk_forget(id: *const c_char) -> i32;
    fn flock(fd: i32, operation: i32) -> i32;
}
fn status(code: i32) -> Ret<()> {
    match code {
        0 => Ok(()),
        -25300 => Err("error.keychainMissing".into()),
        -128 | -25293 | -25308 => Err("error.keychainAccess".into()),
        _ => Err(format!("error.keychain\n({code})")),
    }
}
fn forget(id: &CString) -> Ret<()> {
    match unsafe { vk_forget(id.as_ptr()) } {
        -25300 => Ok(()),
        x => status(x),
    }
}
#[derive(Clone, Serialize, Deserialize, Debug, PartialEq, Default)]
#[serde(deny_unknown_fields)]
pub struct Book {
    pub folders: Vec<String>,
    pub items: Vec<Record>,
}
impl Book {
    pub fn find(&self, id: &str) -> Option<&Record> {
        self.items.iter().find(|r| r.id == id)
    }
    pub fn duplicate(&self, r: &Record) -> bool {
        self.items
            .iter()
            .any(|o| o.target_eq(r) && o.name.eq_ignore_ascii_case(&r.name))
    }
    pub fn batch(&mut self, records: impl IntoIterator<Item = Record>) -> usize {
        let mut count = 0;
        for mut r in records {
            if self.duplicate(&r) {
                continue;
            }
            r.key = None;
            if !r.folder.is_empty() && !self.folders.contains(&r.folder) {
                self.folders.push(r.folder.clone())
            }
            self.items.push(r);
            count += 1
        }
        count
    }
    pub fn folder(&mut self, old: Option<&str>, name: &str) -> Ret<()> {
        let name = name.trim();
        if name.is_empty() && old.is_none() {
            return Err("error.folder".into());
        }
        if self
            .folders
            .iter()
            .any(|f| Some(f.as_str()) != old && f.to_lowercase() == name.to_lowercase())
        {
            return Err("error.duplicate".into());
        }
        if let Some(old) = old {
            self.folders.retain(|f| f != old);
            for item in &mut self.items {
                if item.folder == old {
                    item.folder = name.to_string()
                }
            }
        }
        if !name.is_empty() {
            self.folders.push(name.to_string())
        }
        Ok(())
    }
    fn validate(&self) -> Ret<()> {
        let mut ids = std::collections::HashSet::new();
        let valid_id = |s: &str| s.len() == 32 && s.bytes().all(|b| b.is_ascii_hexdigit());
        for r in &self.items {
            if !valid_id(&r.id)
                || !ids.insert(&r.id)
                || r.port == 0
                || !Self::res_ok(r)
                || !r.valid_identity()
                || r.vpn.as_deref().is_some_and(|id| !vpn::valid_id(id))
                || r.ssh_tunnel.as_ref().is_some_and(|id| r.kind != Protocol::Vnc || !valid_id(id))
                || !SCALES.contains(&r.scale)
                || r.key.as_ref().is_some_and(|s| !valid_id(s))
                || r.name.trim().is_empty()
                || r.user.contains('\0')
                || crate::profile::endpoint(&r.host)?.1.is_some()
                || (!r.folder.is_empty() && !self.folders.contains(&r.folder))
            {
                return Err("error.readList".into());
            }
        }
        Ok(())
    }
    fn res_ok(r: &Record) -> bool {
        Record::valid_size(r.size)
    }
}
// Keep old clients able to read ssh-v1.json without handing them a password
// for a profile now configured for key-only authentication.
#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Identity {
    kind: Protocol,
    host: String,
    port: u16,
    user: String,
    path: PathBuf,
    previous_password_id: Option<String>,
}

pub struct Library {
    pub book: Book,
    dir: PathBuf,
    last: Option<Vec<u8>>,
    last_scales: Option<Vec<u8>>,
    last_fit: Option<Vec<u8>>,
    last_separate: Option<Vec<u8>>,
    last_audio: Option<Vec<u8>>,
    last_vnc: Option<Vec<u8>>,
    last_tunnels: Option<Vec<u8>>,
    last_vpn: Option<Vec<u8>>,
    last_ssh: Option<Vec<u8>>,
    last_identities: Option<Vec<u8>>,
    pub warning: String,
    blocked: bool,
}
fn read(p: &Path) -> io::Result<Option<Vec<u8>>> {
    match fs::read(p) {
        Ok(data) => Ok(Some(data)),
        Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(None),
        Err(e) => Err(e),
    }
}
fn ioerr(e: io::Error) -> String {
    format!("error.openList\n{e}")
}
const BUTTON_POSITION: &str = "panel-button-v1.json";
const AUDIO: &str = "audio-v1.json";
const SEPARATE: &str = "separate-window-v1.json";
const FIT: &str = "window-fit-v1.json";
const DISPLAY: &str = "display-scales-v1.json";
const SSH: &str = "ssh-v1.json";
const IDENTITIES: &str = "ssh-identities-v1.json";
const HOST_KEYS: &str = "ssh-host-keys-v1.json";
const VNC: &str = "vnc-v1.json";
// Older releases must never open these profiles as plain TCP.
const VPN_CONNECTIONS: &str = "vpn-connections-v1.json";
const TUNNELS: &str = "vnc-ssh-v1.json";
const FILE: &str = "connections-v1.json";
const CERTIFICATES: &str = "certificates-v1.json";

// One TLS identity per endpoint, independent of the Windows account, profile
// name, or whether the user chose to save a password.
fn valid_fingerprint(fp: &str) -> bool {
    fp.len() == 95 && fp.bytes().enumerate().all(|(i, b)| {
        if i % 3 == 2 { b == b':' } else { b.is_ascii_hexdigit() && !b.is_ascii_lowercase() }
    })
}
fn valid_host_key(fp: &str) -> bool {
    use base64::{engine::general_purpose::STANDARD_NO_PAD, Engine};
    fp.strip_prefix("SHA256:").is_some_and(|v|
        v.len() == 43 && STANDARD_NO_PAD.decode(v).is_ok_and(|digest| digest.len() == 32))
}
impl Library {
    pub fn open(dir: PathBuf) -> Self {
        let mut db = Self {
            dir,
            last: None,
            last_scales: None,
            last_fit: None,
            last_separate: None,
            last_audio: None,
            last_vnc: None,
            last_tunnels: None,
            last_vpn: None,
            last_ssh: None,
            last_identities: None,
            book: Book::default(),
            warning: String::new(),
            blocked: false,
        };
        if let Err(e) = db.reload() {
            db.blocked = true;
            db.warning = e;
        }
        db
    }
    // No network activity or writes. Check each stored login via the same
    // binding and password parser as connect. Only return aggregate counts.
    pub fn check_credentials(&self, silent: bool) -> Option<(usize, usize)> {
        if self.blocked {
            return None;
        }
        let mut total = 0;
        let mut passed = 0;
        for pc in self.book.items.iter().filter(|pc| pc.key.is_some() && pc.private_key.is_none()) {
            total += 1;
            if !pc.credential_user().is_empty() && pc.read_password(silent).is_ok() {
                passed += 1;
            }
        }
        Some((passed, total))
    }
    fn reload(&mut self) -> Ret<()> {
        self.last = read(&self.dir.join(FILE)).map_err(ioerr)?;
        self.last_scales = read(&self.dir.join(DISPLAY)).map_err(ioerr)?;
        self.last_fit = read(&self.dir.join(FIT)).map_err(ioerr)?;
        self.last_separate = read(&self.dir.join(SEPARATE)).map_err(ioerr)?;
        self.last_audio = read(&self.dir.join(AUDIO)).map_err(ioerr)?;
        // The sidecar keeps older application versions able to open the library.
        // Bind audio opt-in to its endpoint in case an older build edits a PC.
        let audio: BTreeMap<String, (String, u16, Audio)> = self
            .last_audio
            .as_deref()
            .map(serde_json::from_slice)
            .transpose()
            .map_err(|_| "error.readList")?
            .unwrap_or_default();
        let separate: BTreeSet<String> = self
            .last_separate
            .as_deref()
            .map(serde_json::from_slice)
            .transpose()
            .map_err(|_| "error.readList")?
            .unwrap_or_default();
        let fit: BTreeSet<String> = self
            .last_fit
            .as_deref()
            .map(serde_json::from_slice)
            .transpose()
            .map_err(|_| "error.readList")?
            .unwrap_or_default();
        let scales: BTreeMap<String, u32> = self
            .last_scales
            .as_ref()
            .and_then(|b| serde_json::from_slice(b).ok())
            .unwrap_or_default();
        // Previous releases reject unknown fields in connections-v1.json.
        // Keep non-RDP hosts out of their auto-login path altogether.
        self.last_vnc = read(&self.dir.join(VNC)).map_err(ioerr)?;
        self.last_vpn = read(&self.dir.join(VPN_CONNECTIONS)).map_err(ioerr)?;
        self.last_tunnels = read(&self.dir.join(TUNNELS)).map_err(ioerr)?;
        self.last_ssh = read(&self.dir.join(SSH)).map_err(ioerr)?;
        self.last_identities = read(&self.dir.join(IDENTITIES)).map_err(ioerr)?;
        let mut identities: BTreeMap<String, Identity> = self.last_identities.as_deref()
            .map(serde_json::from_slice).transpose().map_err(|_| "error.readList")?
            .unwrap_or_default();
        if self.last.is_some() || self.last_vnc.is_some() || self.last_ssh.is_some() || self.last_tunnels.is_some() || self.last_vpn.is_some() {
            let mut parsed: Book = self.last.as_deref().map(serde_json::from_slice)
                .transpose().map_err(|_| "error.readList")?.unwrap_or_default();
            if parsed.items.iter().any(|r| r.category() != FILE) {
                return Err("error.readList".into());
            }
            // A VPN-bound computer belongs to exactly one protected list. In
            // particular an older client must not see it as a direct connection.
            for (file, category) in [
                (&self.last_vnc, VNC), (&self.last_ssh, SSH),
                (&self.last_tunnels, TUNNELS), (&self.last_vpn, VPN_CONNECTIONS),
            ] {
                let Some(data) = file else {continue};
                let mut extras: Vec<Record> = serde_json::from_slice(data).map_err(|_| "error.readList")?;
                for r in &mut extras {
                    if r.category()!=category {return Err("error.readList".into());}
                    if let Some(identity) = identities.remove(&r.id) {
                        // An older app may have changed the endpoint or account.
                        if r.kind.ssh() && r.key.is_none() && r.kind == identity.kind
                            && r.host.eq_ignore_ascii_case(&identity.host)
                            && r.port == identity.port && r.user == identity.user
                        {
                            r.private_key = Some(identity.path);
                            r.key = identity.previous_password_id;
                        }
                    }
                    if !parsed.folders.contains(&r.folder) { r.folder.clear(); }
                }
                parsed.items.extend(extras);
            }
            for r in &mut parsed.items {
                r.separate = separate.contains(&r.id);
                if r.kind != Protocol::Rdp {
                    if r.kind == Protocol::Vnc {r.user.clear();}
                    r.udp = false;
                    continue;
                }
                r.fit_window = fit.contains(&r.id);
                if let Some((host, port, a)) = audio.get(&r.id) {
                    if r.host.eq_ignore_ascii_case(host) && r.port == *port {
                        r.audio = *a;
                    }
                }
                if let Some(scale) = scales.get(&r.id).filter(|v| SCALES.contains(v)) {
                    r.scale = *scale;
                }
            }
            parsed.validate()?;
            for r in parsed.items.iter_mut().filter(|r| r.kind != Protocol::Vnc && r.key.is_some() && r.private_key.is_none()) {
                r.user = r.login().unwrap_or_else(|e| {
                    self.warning = e;
                    String::new()
                });
            }
            self.book = parsed
        }
        Ok(())
    }
    pub fn host_keys(&self) -> Ret<BTreeMap<String, String>> {
        let Some(bytes) = read(&self.dir.join(HOST_KEYS)).map_err(|_| "error.sshStore")? else {
            return Ok(BTreeMap::new());
        };
        let keys: BTreeMap<String, String> = serde_json::from_slice(&bytes).map_err(|_| "error.sshStore")?;
        if !keys.values().all(|fp| valid_host_key(fp)) {
            return Err("error.sshStore".into());
        }
        Ok(keys)
    }
    pub fn certificates(&self) -> Ret<BTreeMap<String, String>> {
        let path = self.dir.join(CERTIFICATES);
        let Some(bytes) = read(&path).map_err(|_| "error.certStore")? else {
            return Ok(BTreeMap::new());
        };
        let pins: BTreeMap<String, String> =
            serde_json::from_slice(&bytes).map_err(|_| "error.certStore")?;
        if !pins.values().all(|s| valid_fingerprint(s)) {
            return Err("error.certStore".into());
        }
        Ok(pins)
    }
    pub fn certificate(&self, target: &Record) -> Ret<Option<String>> {
        if target.kind.ssh() {return Ok(self.host_keys()?.remove(&target.address().to_ascii_lowercase()));}
        if target.kind != Protocol::Rdp { return Ok(None); }
        Ok(self.certificates()?.remove(&target.address().to_ascii_lowercase()))
    }
    pub fn update_certificate(
        &self, target: &Record, expected: Option<&str>, next: Option<&str>,
    ) -> Ret<()> {
        if target.kind == Protocol::Vnc { return Err("error.tls".into()); }
        let ssh = target.kind.ssh();
        let (file, error) = if ssh { (HOST_KEYS, "error.sshStore") } else { (CERTIFICATES, "error.certStore") };
        let _lock = self.write_lock().map_err(|_| error)?;
        let mut pins = if ssh {self.host_keys()?} else {self.certificates()?};
        let address = target.address().to_ascii_lowercase();
        // Two connection windows can be awaiting a decision for the same PC.
        // Never let a stale confirmation silently replace a newer decision.
        let old = pins.get(&address).map(String::as_str);
        if old == next { return Ok(()); }
        if old != expected { return Err("error.modified".into()); }
        match next {
            Some(fp) if ssh && valid_host_key(fp) || !ssh && valid_fingerprint(fp) => { pins.insert(address, fp.to_owned()); }
            Some(_) => return Err(if ssh {"error.sshKey"} else {"error.tls"}.into()),
            None => { pins.remove(&address); }
        }
        let data = serde_json::to_vec_pretty(&pins).map_err(|_| error)?;
        self.atomic(&self.dir.join(file), &data).map_err(|_| error.into())
    }
    fn write_lock(&self) -> Ret<File> {
        fs::DirBuilder::new()
            .mode(0o700)
            .recursive(true)
            .create(&self.dir)
            .map_err(ioerr)?;
        let lock = OpenOptions::new()
            .write(true)
            .create(true)
            .truncate(false)
            .mode(0o600)
            .open(self.dir.join("profiles.lock"))
            .map_err(ioerr)?;
        // LOCK_EX | LOCK_NB. File close releases the lock automatically.
        if unsafe { flock(lock.as_raw_fd(), 6) } != 0 {
            return Err("error.writeList".into());
        }
        Ok(lock)
    }
    fn persist(&mut self, next: Book) -> Ret<()> {
        if self.blocked {
            return Err("error.writeList".into());
        }
        next.validate()?;
        let _lock = self.write_lock()?;
        let file = self.dir.join(FILE);
        let display_file = self.dir.join(DISPLAY);
        let fit_file = self.dir.join(FIT);
        let separate_file = self.dir.join(SEPARATE);
        let audio_file = self.dir.join(AUDIO);
        let vnc_file = self.dir.join(VNC);
        let tunnel_file = self.dir.join(TUNNELS);
        let vpn_file = self.dir.join(VPN_CONNECTIONS);
        let ssh_file = self.dir.join(SSH);
        let identities_file = self.dir.join(IDENTITIES);
        if self.last != read(&file).map_err(ioerr)?
            || self.last_scales != read(&display_file).map_err(ioerr)?
            || self.last_fit != read(&fit_file).map_err(ioerr)?
            || self.last_separate != read(&separate_file).map_err(ioerr)?
            || self.last_audio != read(&audio_file).map_err(ioerr)?
            || self.last_vnc != read(&vnc_file).map_err(ioerr)?
            || self.last_vpn != read(&vpn_file).map_err(ioerr)?
            || self.last_tunnels != read(&tunnel_file).map_err(ioerr)?
            || self.last_ssh != read(&ssh_file).map_err(ioerr)?
            || self.last_identities != read(&identities_file).map_err(ioerr)?
        {
            return Err("error.modified".into());
        }
        let mut disk = next.clone();
        let mut identities = BTreeMap::new();
        for r in &mut disk.items {
            if let Some(path) = r.private_key.take() {
                identities.insert(r.id.clone(), Identity {
                    kind: r.kind,
                    host: r.host.clone(),
                    port: r.port,
                    user: r.user.clone(),
                    path,
                    previous_password_id: r.key.take(),
                });
            } else if r.key.is_some() {
                r.user.clear();
            }
        }
        let identities_bytes = if identities.is_empty() && self.last_identities.is_none() {
            None
        } else {
            Some(serde_json::to_vec_pretty(&identities).map_err(|e| e.to_string())?)
        };
        let extras = |category: &str, old: &Option<Vec<u8>>| -> Ret<Option<Vec<u8>>> {
            let rows: Vec<_> = disk.items.iter().filter(|r| r.category()==category).collect();
            if rows.is_empty() && old.is_none() {return Ok(None);}
            serde_json::to_vec_pretty(&rows).map(Some).map_err(|e| e.to_string())
        };
        let vpn_bytes = extras(VPN_CONNECTIONS, &self.last_vpn)?;
        let vnc_bytes = extras(VNC, &self.last_vnc)?;
        let tunnel_bytes = extras(TUNNELS, &self.last_tunnels)?;
        let ssh_bytes = extras(SSH, &self.last_ssh)?;
        disk.items.retain(|r| r.category()==FILE);
        let bytes = serde_json::to_vec_pretty(&disk).map_err(|e| e.to_string())?;
        let scales: BTreeMap<_, _> = next
            .items
            .iter()
            .filter(|r| r.scale != 100)
            .map(|r| (&r.id, r.scale))
            .collect();
        let display_bytes = if scales.is_empty() && self.last_scales.is_none() {
            None
        } else {
            Some(serde_json::to_vec_pretty(&scales).map_err(|e| e.to_string())?)
        };
        let flags =
            |selected: fn(&Record) -> bool, previous: &Option<Vec<u8>>| -> Ret<Option<Vec<u8>>> {
                let ids: BTreeSet<_> = next
                    .items
                    .iter()
                    .filter(|r| selected(r))
                    .map(|r| &r.id)
                    .collect();
                if ids.is_empty() && previous.is_none() {
                    Ok(None)
                } else {
                    serde_json::to_vec_pretty(&ids)
                        .map(Some)
                        .map_err(|e| e.to_string())
                }
            };
        let audio: BTreeMap<_, _> = next
            .items
            .iter()
            .filter(|r| r.audio != Audio::default())
            .map(|r| (&r.id, (&r.host, r.port, r.audio)))
            .collect();
        let audio_bytes = if audio.is_empty() && self.last_audio.is_none() {
            None
        } else {
            Some(serde_json::to_vec_pretty(&audio).map_err(|e| e.to_string())?)
        };
        let fit_bytes = flags(|r| r.fit_window, &self.last_fit)?;
        let separate_bytes = flags(|r| r.separate, &self.last_separate)?;
        let bytes = Some(bytes);
        let updates = [
            (&display_file, &self.last_scales, &display_bytes),
            (&fit_file, &self.last_fit, &fit_bytes),
            (&separate_file, &self.last_separate, &separate_bytes),
            (&audio_file, &self.last_audio, &audio_bytes),
            (&vpn_file, &self.last_vpn, &vpn_bytes),
            (&vnc_file, &self.last_vnc, &vnc_bytes),
            (&tunnel_file, &self.last_tunnels, &tunnel_bytes),
            (&identities_file, &self.last_identities, &identities_bytes),
            (&ssh_file, &self.last_ssh, &ssh_bytes),
            (&file, &self.last, &bytes),
        ];
        for (idx, &(path, old, new)) in updates.iter().enumerate() {
            if old == new {
                continue;
            }
            if let Err(error) = self.atomic(path, new.as_ref().expect("changed file has content")) {
                for &(path, old, new) in updates[..idx].iter().rev() {
                    if old == new {
                        continue;
                    }
                    if let Some(data) = old {
                        self.atomic(path, data)?
                    } else {
                        fs::remove_file(path).map_err(ioerr)?;
                    }
                }
                return Err(error);
            }
        }
        self.last_vpn = vpn_bytes;
        self.last_ssh = ssh_bytes;
        self.last_identities = identities_bytes;
        self.last_vnc = vnc_bytes;
        self.last_tunnels = tunnel_bytes;
        self.last_audio = audio_bytes;
        self.last_fit = fit_bytes;
        self.last_separate = separate_bytes;
        self.last_scales = display_bytes;
        let _ = File::open(&self.dir).and_then(|d| d.sync_all());
        self.last = bytes;
        self.book = next;
        Ok(())
    }
    pub fn button_position(&self) -> Option<[f32; 2]> {
        let data = fs::read(self.dir.join(BUTTON_POSITION)).ok()?;
        let pos: [f32; 2] = serde_json::from_slice(&data).ok()?;
        pos.iter().all(|v| (0.0..=1.0).contains(v)).then_some(pos)
    }
    pub fn save_button_position(&self, pos: [f32; 2]) -> Ret<()> {
        fs::DirBuilder::new()
            .mode(0o700)
            .recursive(true)
            .create(&self.dir)
            .map_err(ioerr)?;
        self.atomic(
            &self.dir.join(BUTTON_POSITION),
            &serde_json::to_vec(&pos).map_err(|e| e.to_string())?,
        )
    }
    fn atomic(&self, file: &Path, bytes: &[u8]) -> Ret<()> {
        let tmp = self.dir.join(format!(".{}.tmp", new_id()));
        let mut output = OpenOptions::new()
            .create_new(true)
            .write(true)
            .mode(0o600)
            .open(&tmp)
            .map_err(ioerr)?;
        if let Err(e) = output
            .write_all(bytes)
            .and_then(|_| output.sync_all())
            .and_then(|_| fs::rename(&tmp, file))
        {
            let _ = fs::remove_file(tmp);
            return Err(ioerr(e));
        }
        Ok(())
    }
    pub fn save(&mut self, mut entry: Record, remember: bool, password: &str) -> Ret<Record> {
        let old = self.book.find(&entry.id);
        let old_key = old.and_then(Record::account);
        // A fresh random Keychain item is staged before each rotation. If writing
        // the file fails, the old reference remains valid.
        entry.key = None;
        let mut staged = None;
        if entry.private_key.is_some() {
            // Switching authentication on the same account leaves its saved
            // password dormant. Never store a key passphrase as a password.
            entry.key = old.filter(|r| entry.target_eq(r)).and_then(|r| r.key.clone());
        } else if remember {
            if entry.credential_user().is_empty() {
                return Err("error.user".into());
            }
            if password.is_empty() {
                entry.key = old
                    .filter(|r| entry.target_eq(r))
                    .and_then(|r| r.key.clone());
                if entry.key.is_none() {
                    return Err("error.password".into());
                }
            } else {
                entry.key = Some(new_id());
                let id = entry.account().unwrap();
                let login = entry.credential_user();
                let mut pair =
                    Zeroizing::new(Vec::with_capacity(login.len() + 1 + password.len()));
                pair.extend_from_slice(login.as_bytes());
                pair.push(0);
                pair.extend_from_slice(password.as_bytes());
                if pair.len() > 8192 || password.contains('\0') || login.contains('\0') {
                    return Err("error.passwordMismatch".into());
                }
                status(unsafe {
                    vk_store(id.as_ptr(), pair.as_ptr(), pair.len(), login.len())
                })?;
                staged = Some(id)
            }
        }
        let mut next = self.book.clone();
        if let Some(r) = next.items.iter_mut().find(|r| r.id == entry.id) {
            *r = entry.clone()
        } else {
            next.items.push(entry.clone())
        }
        if let Err(e) = self.persist(next) {
            if let Some(id) = staged {
                forget(&id)?
            }
            return Err(e);
        }
        if let Some(id) = old_key.filter(|id| Some(id) != entry.account().as_ref()) {
            self.cleanup(&id)
        }
        Ok(entry)
    }
    fn cleanup(&mut self, id: &CString) {
        if let Err(e) = forget(id) {
            self.warning = format!("error.keychainCleanup\n{e}")
        }
    }
    pub fn remove(&mut self, id: &str) -> Ret<()> {
        let old = self.book.find(id).and_then(Record::account);
        let mut next = self.book.clone();
        next.items.retain(|r| r.id != id);
        self.persist(next)?;
        if let Some(k) = old {
            self.cleanup(&k)
        }
        Ok(())
    }
    pub fn folder(&mut self, old: Option<&str>, new: &str) -> Ret<()> {
        let mut book = self.book.clone();
        book.folder(old, new)?;
        self.persist(book)
    }
    pub fn import(&mut self, items: Vec<Record>) -> Ret<usize> {
        let mut book = self.book.clone();
        let n = book.batch(items);
        if n > 0 {
            self.persist(book)?
        }
        Ok(n)
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    fn fresh() -> Library {
        Library::open(std::env::temp_dir().join(new_id()))
    }
    #[test]
    fn vpn_saved_connections_require_a_route_even_after_restart() {
        let mut l=fresh();
        let id=new_id();
        let profile=vpn::VpnProfile{id:id.clone(),name:"Test".into(),awg:true,openvpn:false};
        fs::create_dir_all(&l.dir).unwrap();
        fs::write(l.dir.join("vpn-profiles-v1.json"),serde_json::to_vec(&[profile]).unwrap()).unwrap();
        for kind in [Protocol::Rdp,Protocol::Ssh,Protocol::Sftp,Protocol::Vnc]{
            let mut r=entry();
            r.kind=kind;
            r.vpn=Some(id.clone());
            if kind.ssh() { r.private_key=Some("/tmp/test-client-identity".into()); }
            l.save(r,false,"").unwrap();
        }
        let l=Library::open(l.dir.clone());
        assert!(!l.blocked);
        assert_eq!(l.book.items.len(),4);
        for row in &l.book.items {
            assert_eq!(l.route(row).unwrap(),Some(id.as_str()));
            assert_eq!(row.private_key.is_some(),row.kind.ssh());
            for file in [FILE,VNC,TUNNELS,SSH] {
                assert!(!fs::read_to_string(l.dir.join(file)).unwrap_or_default().contains(&row.id));
            }
        }
        assert!(l.change_vpn(&id,None).is_err());
        l.change_vpn(&id,Some("Renamed")).unwrap();
        assert_eq!(l.vpns().unwrap()[0].name,"Renamed");
        let mut vnc=entry();
        vnc.kind=Protocol::Vnc;
        vnc.ssh_tunnel=Some(l.book.items.iter().find(|r|r.kind==Protocol::Ssh).unwrap().id.clone());
        assert_eq!(l.route(&vnc).unwrap(),Some(id.as_str()));
        vnc.vpn=Some(new_id());
        assert_eq!(l.route(&vnc).unwrap_err(),"error.vpnConflict");
        fs::remove_file(l.dir.join("vpn-profiles-v1.json")).unwrap();
        assert!(l.route(&l.book.items[0]).is_err());
        fs::remove_dir_all(l.dir).unwrap();
    }
    fn entry() -> Record {
        Record {
            host: "127.0.0.1".into(),
            name: "Работа".into(),
            user: "test".into(),
            ..Record::default()
        }
    }
    #[test]
    fn ssh_identity_keeps_the_password_reference_dormant() {
        let mut db = fresh();
        let mut r = entry();
        r.kind = Protocol::Ssh;
        r.port = 22;
        // Only a synthetic reference. No credential needs to be read or written.
        r.key = Some(new_id());
        let original = r.account();
        db.book.items.push(r.clone());
        r.private_key = Some(db.dir.join("selected-key"));
        db.save(r.clone(), false, "").unwrap();
        let disk: Vec<Record> = serde_json::from_slice(&fs::read(db.dir.join(SSH)).unwrap()).unwrap();
        assert!(disk[0].key.is_none() && disk[0].private_key.is_none());
        let mut reopened = Library::open(db.dir.clone());
        assert!(reopened.warning.is_empty());
        let mut saved = reopened.book.find(&r.id).unwrap().clone();
        assert_eq!(saved.private_key, r.private_key);
        assert_eq!(saved.account(), original);
        assert_eq!(reopened.check_credentials(true), Some((0, 0)));
        saved.private_key = None;
        assert_eq!(reopened.save(saved, true, "").unwrap().account(), original);
        assert_eq!(fs::read_to_string(db.dir.join(IDENTITIES)).unwrap(), "{}");
        fs::remove_dir_all(db.dir).unwrap();
    }
    #[test]
    fn ssh_identity_is_bound_to_the_saved_account() {
        let mut db = fresh();
        let mut r = entry();
        r.private_key = Some(db.dir.join("key"));
        assert!(!r.valid_identity());
        r.kind = Protocol::Sftp;
        assert!(r.valid_identity());
        db.save(r.clone(), false, "").unwrap();
        let mut stale = Library::open(db.dir.clone());
        r.private_key = Some(db.dir.join("second-key"));
        db.save(r.clone(), false, "").unwrap();
        assert_eq!(stale.save(r.clone(), false, "").unwrap_err(), "error.modified");
        // An older app changed only the profile file.
        r.user = "someone-else".into();
        fs::write(db.dir.join(SSH), serde_json::to_vec(&[&r]).unwrap()).unwrap();
        let reopened = Library::open(db.dir.clone());
        assert!(reopened.book.find(&r.id).unwrap().private_key.is_none());
        fs::remove_dir_all(db.dir).unwrap();
    }
    #[test]
    fn certificate_scope_rotation_and_forgetting() {
        let db = fresh();
        let mut pc = entry();
        pc.host = "Lab.Example".into();
        let fp = ["0A"; 32].join(":");
        let other = ["B4"; 32].join(":");
        assert_eq!(db.certificate(&pc).unwrap(), None);
        assert!(db.update_certificate(&pc, None, Some("bogus")).is_err());
        db.update_certificate(&pc, None, Some(&fp)).unwrap();
        let db = Library::open(db.dir.clone());
        pc.host.make_ascii_lowercase();
        assert_eq!(db.certificate(&pc).unwrap().as_ref(), Some(&fp));
        pc.port = 3390;
        assert_eq!(db.certificate(&pc).unwrap(), None);
        pc.port = 3389;
        pc.host = "other.example".into();
        assert_eq!(db.certificate(&pc).unwrap(), None);
        pc.host = "lab.example".into();
        assert!(db.update_certificate(&pc, None, Some(&other)).is_err());
        db.update_certificate(&pc, Some(&fp), Some(&other)).unwrap();
        assert!(db.update_certificate(&pc, Some(&fp), None).is_err());
        assert_eq!(db.certificate(&pc).unwrap().as_ref(), Some(&other));
        db.update_certificate(&pc, Some(&other), None).unwrap();
        assert_eq!(db.certificate(&pc).unwrap(), None);
        fs::write(db.dir.join(CERTIFICATES), b"broken").unwrap();
        assert!(db.certificate(&pc).is_err());
        assert!(db.update_certificate(&pc, None, Some(&fp)).is_err());
        fs::remove_dir_all(db.dir).unwrap();
    }
    #[test]
    fn folder_lifecycle() {
        let mut l = fresh();
        let mut p = entry();
        l.folder(None, "test").unwrap();
        p.folder = "test".into();
        p.size = [1920, 1080];
        p.udp = false;
        l.save(p.clone(), false, "private password").unwrap();
        let mut q = entry();
        q.host = "192.0.2.2".into();
        l.save(q.clone(), false, "").unwrap();
        l.folder(Some("test"), "новая").unwrap();
        let mut l = Library::open(l.dir.clone());
        assert_eq!(l.book.items.len(), 2);
        let r = l.book.find(&p.id).unwrap();
        assert_eq!(r.folder, "новая");
        assert!(!r.udp);
        assert_eq!(r.size, [1920, 1080]);
        assert_eq!(l.book.find(&q.id), Some(&q));
        assert!(!fs::read_to_string(l.dir.join(FILE))
            .unwrap()
            .contains("private password"));
        l.folder(Some("новая"), "").unwrap();
        assert!(l.book.find(&p.id).unwrap().folder.is_empty());
        l.remove(&p.id).unwrap();
        assert_eq!(l.book.items, vec![q]);
        fs::remove_dir_all(l.dir).unwrap();
    }
    #[test]
    fn window_preference_survives_rename_and_old_readers() {
        let mut lib = fresh();
        let mut first = lib.save(entry(), false, "").unwrap();
        assert!(!lib.dir.join(SEPARATE).exists());
        assert!(
            !Library::open(lib.dir.clone())
                .book
                .find(&first.id)
                .unwrap()
                .separate
        );
        let mut second = entry();
        second.name = "Другой".into();
        let second = lib.save(second, false, "").unwrap();
        let old = fs::read(lib.dir.join(FILE)).unwrap();
        let mut concurrent = Library::open(lib.dir.clone());
        first.separate = true;
        lib.save(first.clone(), false, "").unwrap();
        assert_eq!(fs::read(lib.dir.join(FILE)).unwrap(), old);
        assert!(concurrent.save(second.clone(), false, "").is_err());
        first.name = "Новое имя".into();
        lib.save(first.clone(), false, "").unwrap();
        let mut reloaded = Library::open(lib.dir.clone());
        assert!(reloaded.book.find(&first.id).unwrap().separate);
        assert!(!reloaded.book.find(&second.id).unwrap().separate);
        reloaded.remove(&first.id).unwrap();
        assert_eq!(fs::read_to_string(lib.dir.join(SEPARATE)).unwrap(), "[]");
        fs::remove_dir_all(lib.dir).unwrap();
    }
    #[test]
    fn old_audio_settings_do_not_arm_live_channels() {
        let old: Audio = serde_json::from_str(r#"{"playback":true,"microphone":false}"#).unwrap();
        assert!(old.playback && !old.microphone && !old.live);
    }
    #[test]
    fn audio_is_scoped_to_profile_and_endpoint() {
        let mut lib = fresh();
        let mut first = lib.save(entry(), false, "").unwrap();
        let second = lib.save(entry(), false, "").unwrap();
        let legacy = fs::read(lib.dir.join(FILE)).unwrap();
        assert!(!lib.dir.join(AUDIO).exists());
        assert_eq!(
            first.audio,
            Audio {
                playback: false,
                microphone: false,
                live: false,
            }
        );
        let mut concurrent = Library::open(lib.dir.clone());
        first.audio = Audio {
            playback: true,
            microphone: true,
            live: true,
        };
        lib.save(first.clone(), false, "").unwrap();
        assert_eq!(fs::read(lib.dir.join(FILE)).unwrap(), legacy);
        assert!(concurrent.save(second.clone(), false, "").is_err());
        let current = Library::open(lib.dir.clone());
        assert_eq!(current.book.find(&first.id), Some(&first));
        assert_eq!(current.book.find(&second.id), Some(&second));
        // A legacy editor cannot clear the audio sidecar on an endpoint change.
        for (host, port) in [("other.example", first.port), (&*first.host, 3390)] {
            let mut edited: Book = serde_json::from_slice(&legacy).unwrap();
            let r = edited.items.iter_mut().find(|r| r.id == first.id).unwrap();
            r.host = host.into();
            r.port = port;
            fs::write(lib.dir.join(FILE), serde_json::to_vec(&edited).unwrap()).unwrap();
            let updated = Library::open(lib.dir.clone());
            assert_eq!(
                updated.book.find(&first.id).unwrap().audio,
                Audio::default()
            );
        }
        fs::write(lib.dir.join(FILE), legacy).unwrap();
        lib.remove(&first.id).unwrap();
        assert_eq!(fs::read_to_string(lib.dir.join(AUDIO)).unwrap(), "{}");
        fs::remove_dir_all(lib.dir).unwrap();
    }
    #[test]
    fn conflicts() {
        let mut l = fresh();
        let mut other = Library::open(l.dir.clone());
        assert_eq!(l.import(vec![entry(), entry()]).unwrap(), 1);
        assert!(other.import(vec![entry()]).is_err());
        fs::write(l.dir.join(FILE), b"bad data").unwrap();
        let mut bad = Library::open(l.dir.clone());
        assert!(bad.import(vec![entry()]).is_err());
        assert_eq!(fs::read(l.dir.join(FILE)).unwrap(), b"bad data");
        fs::remove_dir_all(l.dir).unwrap();
    }
    #[test]
    fn target_binding() {
        let mut r = entry();
        r.key = Some(new_id());
        let key = r.account();
        let mut vnc = r.clone();
        vnc.kind = Protocol::Vnc;
        assert_ne!(vnc.account(), key);
        assert!(!r.target_eq(&vnc));
        let mut ssh = r.clone();
        ssh.kind = Protocol::Ssh;
        let mut files = ssh.clone();
        files.kind = Protocol::Sftp;
        assert_ne!(ssh.account(), files.account());
        assert_ne!(ssh.account(), key);
        assert_ne!(files.account(), vnc.account());
        assert!(!ssh.target_eq(&files));
        r.folder = "home".into();
        r.name = "title".into();
        assert_eq!(r.account(), key);
        r.port = 3388;
        assert_ne!(r.account(), key);
        r.port = 3389;

        r.host = "elsewhere".into();
        assert_ne!(r.account(), key);
    }
    #[test]
    #[ignore]
    fn keychain_live_wrong_peer() {
        // A validly signed but unrelated app must fail at the IPC boundary.
        // An unassigned key avoids touching even the test login.
        let mut r = entry();
        r.key = Some(new_id());
        assert!(matches!(r.login(), Err(e) if e == "error.keychain\n(-25291)"));
    }
    #[test]
    #[ignore]
    fn keychain_live() {
        let mut l = fresh();
        let mut item = entry();
        item.user = "ЛогинТест".into();
        let first = l.save(item, true, "mac test 1").unwrap();
        let disk = fs::read_to_string(l.dir.join(FILE)).unwrap();
        let opened = Library::open(l.dir.clone());
        assert_eq!(opened.check_credentials(true), Some((1, 1)));
        let mut changed = first.clone();
        changed.user = "test2".into();
        let mismatch = changed.secret().is_err() && l.save(changed, true, "").is_err();
        let a = first.secret();
        let next = l.save(first.clone(), true, "кириллица 2").unwrap();
        let b = next.secret();
        let old_missing = first.secret().is_err();
        l.remove(&next.id).unwrap();
        let removed = next.secret().is_err();
        assert_eq!(opened.check_credentials(true), Some((0, 1)));
        assert_eq!(l.check_credentials(true), Some((0, 0)));
        fs::remove_dir_all(l.dir).unwrap();
        assert!(a.is_ok_and(|s| s.as_str() == "mac test 1"));
        assert!(b.is_ok_and(|s| s.as_str() == "кириллица 2"));
        assert!(old_missing && removed && mismatch);
        assert_eq!(opened.book.items[0].user, "ЛогинТест");
        assert!(!disk.contains("ЛогинТест") && !disk.contains("mac test 1"));
    }
}
