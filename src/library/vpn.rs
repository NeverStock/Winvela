// Metadata and opaque references only. The complete configuration lives in
// independent Winvela Access items, never in the connection JSON or in MCP.
use super::*;
use crate::vpn::Kind;
use std::io::Read;

const INDEX: &str = "vpn-profiles-v1.json";
const INVALID: &str = "error.vpnConfig";
const MISSING: &str = "error.vpnMissing";
#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
#[serde(deny_unknown_fields)]
pub struct VpnProfile {
    pub id: String,
    pub name: String,
    pub awg: bool,
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub openvpn: bool,
}
pub fn valid_id(id: &str) -> bool {
    id.len() == 32 && id.bytes().all(|c| c.is_ascii_hexdigit())
}
fn account(id: &str) -> Ret<CString> {
    if !valid_id(id) {
        return Err(MISSING.into());
    }
    let hash = Sha256::digest(format!("winvela/vpn/v1/{id}"));
    Ok(CString::new(format!("{hash:x}")).unwrap())
}
#[cfg(not(test))]
mod vault {
    use super::*;
    pub(super) fn put(key: &CString, bytes: &[u8]) -> Ret<()> {
        status(unsafe { vk_store(key.as_ptr(), bytes.as_ptr(), bytes.len(), 3) })
    }
    pub(super) fn forget(key: &CString) -> Ret<()> {
        let rc = unsafe { vk_forget(key.as_ptr()) };
        if rc == -25300 {
            Ok(())
        } else {
            status(rc)
        }
    }
    pub(super) fn get(id: &CString) -> Ret<Zeroizing<Vec<u8>>> {
        let mut data = Zeroizing::new(vec![0u8; 8192]);
        let mut len = 0;
        status(unsafe { vk_load(id.as_ptr(), data.as_mut_ptr(), data.len(), &mut len, 0, 0) })?;
        data.truncate(len);
        Ok(data)
    }
}
// No Mac Keychain access from unit tests or loopback fixtures.
#[cfg(test)]
mod vault {
    use super::*;
    use std::sync::Mutex;
    static TEST: Mutex<BTreeMap<CString, Zeroizing<Vec<u8>>>> = Mutex::new(BTreeMap::new());
    pub(super) fn put(key: &CString, bytes: &[u8]) -> Ret<()> {
        TEST.lock()
            .unwrap()
            .insert(key.clone(), Zeroizing::new(bytes.to_vec()));
        Ok(())
    }
    pub(super) fn forget(key: &CString) -> Ret<()> {
        TEST.lock().unwrap().remove(key);
        Ok(())
    }
    pub(super) fn get(id: &CString) -> Ret<Zeroizing<Vec<u8>>> {
        TEST.lock()
            .unwrap()
            .get(id)
            .cloned()
            .ok_or_else(|| MISSING.into())
    }
}
// Keep existing single-item WireGuard profiles byte-compatible. The signed
// Access helper has an 8192-byte limit, so larger inline certificate bundles
// use independent items under the same random profile ID. Write the root last.
const PART: usize = 8100;
const OPEN_MAX: usize = 128 * 1024;
const PREFIX: &str = "!winvela-ovpn-v1\n";
const MULTI: &[u8] = b"VPN\0!parts:";
fn part(id: &str, index: usize) -> Ret<CString> {
    if index == 0 {
        return account(id);
    }
    if !valid_id(id) {
        return Err(MISSING.into());
    }
    let hash = Sha256::digest(format!("winvela/vpn/v1/{id}/{index}"));
    Ok(CString::new(format!("{hash:x}")).unwrap())
}
fn layout(data: &[u8]) -> Ret<(usize, &[u8])> {
    if let Some(rest) = data.strip_prefix(MULTI) {
        let split = rest.iter().position(|&b| b == b'\n').ok_or(INVALID)?;
        let size = std::str::from_utf8(&rest[..split])
            .ok()
            .and_then(|s| s.parse::<usize>().ok())
            .ok_or(INVALID)?;
        if !(8189..=OPEN_MAX + 550).contains(&size) || rest.len() - split - 1 != PART {
            return Err(INVALID.into());
        }
        return Ok((size, &rest[split + 1..]));
    }
    let raw = data.strip_prefix(b"VPN\0").ok_or(INVALID)?;
    Ok((raw.len(), raw))
}
fn persist(id: &str, raw: &[u8]) -> Ret<()> {
    let span = if raw.len() <= 8188 { 8188 } else { PART };
    let count = raw.len().div_ceil(span);
    for i in (0..count).rev() {
        let mut data = Zeroizing::new(Vec::with_capacity(8192));
        if i == 0 && count > 1 {
            data.extend_from_slice(MULTI);
            data.extend_from_slice(format!("{}\n", raw.len()).as_bytes());
        } else {
            data.extend_from_slice(b"VPN\0")
        }
        data.extend_from_slice(&raw[i * span..raw.len().min((i + 1) * span)]);
        if let Err(e) = vault::put(&part(id, i)?, &data) {
            for j in i + 1..count {
                let _ = vault::forget(&part(id, j)?);
            }
            return Err(e);
        }
    }
    Ok(())
}
fn erase(id: &str, openvpn: bool) -> Ret<()> {
    let root = account(id)?;
    if openvpn {
        let item = vault::get(&root)?;
        let (size, first) = layout(&item)?;
        if size > first.len() {
            for i in 1..size.div_ceil(PART) {
                vault::forget(&part(id, i)?)?;
            }
        }
    }
    vault::forget(&root)
}
pub fn load(id: &str) -> Ret<Secret> {
    let root = vault::get(&account(id)?)?;
    let (size, first) = layout(&root)?;
    let mut raw = Zeroizing::new(Vec::with_capacity(size));
    raw.extend_from_slice(first);
    if first.len() < size {
        for i in 1..size.div_ceil(PART) {
            let data = vault::get(&part(id, i)?)?;
            let chunk = data.strip_prefix(b"VPN\0").ok_or(INVALID)?;
            if chunk.len() != (size - raw.len()).min(PART) {
                return Err(INVALID.into());
            }
            raw.extend_from_slice(chunk);
        }
    }
    let text = std::str::from_utf8(&raw).map_err(|_| INVALID)?;
    if text.is_empty() || text.contains('\0') {
        return Err(INVALID.into());
    }
    Ok(Zeroizing::new(text.to_owned()))
}
fn read_profile(path: &Path, user: &str, pass: &str) -> Ret<(Secret, Kind, String)> {
    let openvpn = path
        .extension()
        .is_some_and(|ext| ext.eq_ignore_ascii_case("ovpn"));
    let invalid = if openvpn { "error.ovpnConfig" } else { INVALID };
    let limit = if openvpn { OPEN_MAX } else { 8188 };
    let f = OpenOptions::new()
        .read(true)
        .custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK)
        .open(path)
        .map_err(|_| invalid)?;
    if !f.metadata().is_ok_and(|m| m.is_file()) {
        return Err(invalid.into());
    }
    for field in [user, pass] {
        if field.len() > 255 || field.contains(['\r', '\n', '\0']) || !openvpn && !field.is_empty()
        {
            return Err("error.ovpnAuth".into());
        }
    }
    let mut file = Zeroizing::new(Vec::with_capacity(limit + 1));
    f.take(limit as u64 + 1)
        .read_to_end(&mut file)
        .map_err(|_| invalid)?;
    if file.len() > limit {
        return Err(if openvpn {
            "error.ovpnSize"
        } else {
            "error.vpnSize"
        }
        .into());
    }
    let text = std::str::from_utf8(&file).map_err(|_| invalid)?;
    if text.contains('\0') || text.starts_with(PREFIX) {
        return Err(invalid.into());
    }
    let stamp = format!("{:x}", Sha256::digest(&file[..]));
    let mut raw = Zeroizing::new(String::with_capacity(file.len() + 550));
    if openvpn {
        raw.push_str(PREFIX);
        raw.push_str(user);
        raw.push('\n');
        raw.push_str(pass);
        raw.push('\n');
    }
    raw.push_str(text);
    let kind = crate::vpn::validate(raw.as_bytes())?;
    Ok((raw, kind, stamp))
}
pub fn inspect(path: &Path) -> Ret<(bool, String)> {
    let (_, kind, stamp) = read_profile(path, "", "")?;
    Ok((kind == Kind::OpenVpnLogin, stamp))
}
#[cfg(test)]
pub fn fixture(path: impl AsRef<Path>) -> Secret {
    read_profile(path.as_ref(), "", "").unwrap().0
}
fn checked_name(s: &str) -> Ret<String> {
    let s = s.trim();
    if s.is_empty() || s.chars().count() > 80 || s.chars().any(char::is_control) {
        return Err(INVALID.into());
    }
    Ok(s.to_owned())
}
impl Library {
    pub fn vpns(&self) -> Ret<Vec<VpnProfile>> {
        let Some(data) = read(&self.dir.join(INDEX)).map_err(ioerr)? else {
            return Ok(vec![]);
        };
        let profiles: Vec<VpnProfile> =
            serde_json::from_slice(&data).map_err(|_| "error.readList")?;
        let mut ids = BTreeSet::new();
        for profile in &profiles {
            if !valid_id(&profile.id)
                || (profile.awg && profile.openvpn)
                || !ids.insert(&profile.id)
                || checked_name(&profile.name).is_err()
            {
                return Err("error.readList".into());
            }
        }
        Ok(profiles)
    }
    fn write_vpns(&self, profiles: &[VpnProfile]) -> Ret<()> {
        let data = serde_json::to_vec_pretty(profiles).map_err(|_| "error.writeList")?;
        self.atomic(&self.dir.join(INDEX), &data)
    }
    pub fn add_vpn(
        &self,
        path: &Path,
        name: &str,
        expected: &str,
        user: &str,
        pass: &str,
    ) -> Ret<String> {
        if self.blocked {
            return Err("error.writeList".into());
        }
        let name = checked_name(name)?;
        let (raw, kind, stamp) = read_profile(path, user, pass)?;
        if stamp != expected {
            return Err("error.vpnChanged".into());
        }
        if kind == Kind::OpenVpnLogin && (user.trim().is_empty() || pass.is_empty()) {
            return Err("error.ovpnAuth".into());
        }
        let openvpn = matches!(kind, Kind::OpenVpn | Kind::OpenVpnLogin);
        let id = new_id();
        let _lock = self.write_lock()?;
        let mut profiles = self.vpns()?;
        if profiles
            .iter()
            .any(|p| p.name.to_lowercase() == name.to_lowercase())
        {
            return Err("error.vpnName".into());
        }
        persist(&id, raw.as_bytes())?;
        profiles.push(VpnProfile {
            id: id.clone(),
            name,
            awg: kind == Kind::AmneziaWG,
            openvpn,
        });
        if let Err(e) = self.write_vpns(&profiles) {
            let _ = erase(&id, openvpn);
            return Err(e);
        }
        Ok(id)
    }
    pub fn change_vpn(&self, id: &str, name: Option<&str>) -> Ret<()> {
        let _lock = self.write_lock()?;
        let mut profiles = self.vpns()?;
        let index = profiles.iter().position(|p| p.id == id).ok_or(MISSING)?;
        if let Some(name) = name {
            let name = checked_name(name)?;
            if profiles
                .iter()
                .any(|p| p.id != id && p.name.to_lowercase() == name.to_lowercase())
            {
                return Err("error.vpnName".into());
            }
            profiles[index].name = name;
            return self.write_vpns(&profiles);
        }
        if self.blocked
            || self.last_vpn != read(&self.dir.join(VPN_CONNECTIONS)).map_err(ioerr)?
            || self.book.items.iter().any(|r| r.vpn.as_deref() == Some(id))
        {
            return Err("error.vpnUsed".into());
        }
        let removed = profiles.remove(index);
        self.write_vpns(&profiles)?;
        if let Err(e) = erase(id, removed.openvpn) {
            profiles.insert(index, removed);
            self.write_vpns(&profiles)?;
            return Err(e);
        }
        Ok(())
    }
    // An SSH transport's route is mandatory for VNC. A different
    // explicitly selected VPN is an error rather than a silent override.
    pub fn route<'a>(&'a self, r: &'a Record) -> Ret<Option<&'a str>> {
        let via = r
            .ssh_tunnel
            .as_deref()
            .and_then(|id| self.book.find(id))
            .and_then(|ssh| ssh.vpn.as_deref());
        let own = r.vpn.as_deref();
        if via.is_some() && own.is_some() && via != own {
            return Err("error.vpnConflict".into());
        }
        let selected = own.or(via);
        if let Some(id) = selected {
            if !self.vpns()?.iter().any(|p| p.id == id) {
                return Err(MISSING.into());
            }
        }
        Ok(selected)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn vault_roundtrip() {
        for size in [200, 8101, 8188, 8189, 16200, OPEN_MAX + 530] {
            let id = new_id();
            let mut input = format!("{PREFIX}name\npassword\n");
            input.push_str(&"x".repeat(size - input.len()));
            persist(&id, input.as_bytes()).unwrap();
            assert_eq!(&*load(&id).unwrap(), &input);
            if size > 8188 {
                let last = part(&id, input.len().div_ceil(PART) - 1).unwrap();
                vault::forget(&last).unwrap();
                assert!(load(&id).is_err());
            }
            erase(&id, true).unwrap();
            assert!(load(&id).is_err());
            assert!(vault::get(&part(&id, 1).unwrap()).is_err());
        }
    }
}
