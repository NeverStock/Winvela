use std::{net::IpAddr, path::Path};
use zeroize::Zeroizing;

pub fn endpoint(s: &str) -> Result<(String, Option<u16>), String> {
    let bad = "error.host".to_string();
    let s = s.trim();
    if let Ok(ip) = s.parse::<IpAddr>() {
        return Ok((ip.to_string(), None));
    }
    let (h, p) = if s.starts_with('[') && s.ends_with(']') {
        (s, None)
    } else if let Some((h, p)) = s.rsplit_once(':') {
        let p = p
            .parse::<u16>()
            .ok()
            .filter(|p| *p > 0)
            .ok_or("error.port")?;
        (h, Some(p))
    } else {
        (s, None)
    };
    if h.starts_with('[') && h.ends_with(']') {
        return Ok((
            h[1..h.len() - 1]
                .parse::<IpAddr>()
                .map_err(|_| bad)?
                .to_string(),
            p,
        ));
    }
    if h.is_empty()
        || h.len() > 253
        || h.starts_with('-')
        || !h
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || "._-".contains(c))
    {
        return Err(bad);
    }
    Ok((h.to_string(), p))
}
use crate::library::{Record, Ret};
use std::{path::PathBuf, process::Command};
pub const WIN: &str = "Windows App";
#[derive(Default)]
pub struct Batch {
    pub entries: Vec<Record>,
    pub skipped: usize,
}
fn clean(s: &str, limit: usize) -> String {
    s.trim()
        .chars()
        .filter(|ch| {
            !ch.is_control() && !matches!(ch,'\u{202a}'..='\u{202e}'|'\u{2066}'..='\u{2069}')
        })
        .take(limit)
        .collect()
}
fn parse(buf: &[u8], name: &str, folder: &str) -> Ret<Record> {
    if buf.len() > 262144 {
        return Err("error.readFile".into());
    }
    let decoded = Zeroizing::new(if buf.starts_with(&[255, 254]) || buf.get(1) == Some(&0) {
        let u = Zeroizing::new(
            buf.chunks_exact(2)
                .map(|b| u16::from_le_bytes([b[0], b[1]]))
                .collect::<Vec<u16>>(),
        );
        String::from_utf16_lossy(&u)
    } else {
        String::from_utf8_lossy(buf).into_owned()
    });
    let mut addr = None;
    let mut port = None;
    let mut domain = String::new();
    let mut dims = [0; 2];
    let mut dynamic = None;
    let mut r = Record::default();
    for line in decoded.trim_start_matches('\u{feff}').lines() {
        let mut pieces = line.splitn(3, ':');
        let (Some(k), Some(typ), Some(value)) = (pieces.next(), pieces.next(), pieces.next())
        else {
            continue;
        };
        let v = value.trim();
        match (k.trim().to_ascii_lowercase().as_str(), typ) {
            ("full address", "s") => addr = Some(endpoint(v)?),
            ("server port", "i") => {
                port = Some(
                    v.parse::<u16>()
                        .ok()
                        .filter(|&x| x > 0)
                        .ok_or("error.port")?,
                )
            }
            ("username", "s") => r.user = clean(v, 256),
            ("domain", "s") => domain = clean(v, 128),
            ("desktopscalefactor", "i") => {
                if let Some(scale) = v
                    .parse::<u32>()
                    .ok()
                    .filter(|s| crate::library::SCALES.contains(s))
                {
                    r.scale = scale
                }
            }
            ("dynamic resolution", "i") if matches!(v, "0" | "1") => dynamic = Some(v == "1"),
            ("desktopwidth", "i") => dims[0] = v.parse().unwrap_or_default(),
            ("desktopheight", "i") => dims[1] = v.parse().unwrap_or_default(),
            ("gatewayhostname", "s") if !v.is_empty() => return Err("error.readFile".into()),
            ("remoteapplicationmode", "i") if v == "1" => return Err("error.readFile".into()),
            ("disableudp", "i") | ("disable udp", "i") if v == "1" => r.udp = false,
            _ => {}
        }
    }
    let (host, p) = addr.ok_or("error.host")?;
    r.host = host;
    r.port = p.or(port).unwrap_or(3389);
    r.name = clean(name, 120);
    if r.name.is_empty() {
        r.name = r.host.clone()
    }
    if !r.user.is_empty() && !domain.is_empty() && !r.user.contains(['\\', '@']) {
        r.user = format!("{domain}\\{}", r.user)
    }
    r.fit_window = dynamic.unwrap_or(!Record::valid_size(dims));
    if Record::valid_size(dims) {
        r.size = dims
    }
    r.folder = folder.to_owned();
    Ok(r)
}
fn read(p: &Path) -> Ret<Record> {
    if !p.extension().is_some_and(|s| s.eq_ignore_ascii_case("rdp")) {
        return Err("error.readFile".into());
    }
    let m = p.metadata().map_err(|_| "error.readFile")?;
    if !m.is_file() || m.len() > 262144 {
        return Err("error.readFile".into());
    }
    let bytes = Zeroizing::new(std::fs::read(p).map_err(|_| "error.readFile")?);
    parse(
        &bytes,
        p.file_stem().and_then(|n| n.to_str()).unwrap_or(""),
        "",
    )
}
pub fn files(paths: &[PathBuf]) -> Batch {
    let mut out = Batch::default();
    for path in paths {
        match read(path) {
            Ok(r) => out.entries.push(r),
            Err(_) => out.skipped += 1,
        }
    }
    out
}
fn windows(args: &[&str]) -> Ret<Zeroizing<Vec<u8>>> {
    let out = Command::new("/Applications/Windows App.app/Contents/MacOS/Windows App")
        .args(["--script", "bookmark"])
        .args(args)
        .output()
        .map_err(|_| "error.import")?;
    let bytes = Zeroizing::new(out.stdout);
    if !out.status.success() {
        return Err("error.import".into());
    }
    Ok(bytes)
}
fn row(line: &str) -> Option<(&str, &str)> {
    let (n, id) = line.rsplit_once(',')?;
    let id = id.trim().trim_matches('"');
    if id.is_empty()
        || id.starts_with('-')
        || id.len() > 96
        || !id.bytes().all(|c| c.is_ascii_alphanumeric() || c == b'-')
    {
        return None;
    }
    Some((n.trim().trim_matches('"'), id))
}
pub fn from_windows() -> Ret<Batch> {
    let bytes = windows(&["list"])?;
    let list = std::str::from_utf8(&bytes).map_err(|_| "error.import")?;
    let mut batch = Batch::default();
    for line in list.lines().filter(|l| !l.trim().is_empty()) {
        let Some((name, id)) = row(line) else {
            batch.skipped += 1;
            continue;
        };
        match windows(&["export", id])
            .and_then(|data| parse(&data, &name.replace("\"\"", "\""), WIN))
        {
            Ok(r) => batch.entries.push(r),
            Err(_) => batch.skipped += 1,
        }
    }
    Ok(batch)
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn parse_address() {
        assert_eq!(endpoint("[::1]:3390").unwrap(), ("::1".into(), Some(3390)));
        assert_eq!(endpoint("[::1]").unwrap(), ("::1".into(), None));
        for bad in [
            "",
            "/v:other",
            "a\nb",
            "a:65536",
            "a:0",
            "x user",
            "https://host",
        ] {
            assert!(endpoint(bad).is_err())
        }
    }
    #[test]
    fn bookmark() {
        assert_eq!(
            row("\"name, office\", 1832-855"),
            Some(("name, office", "1832-855"))
        );
        assert!(row("x, --help").is_none());
    }
    #[test]
    fn allowlist() {
        let s="\u{feff}full address:s:worker\r\nserver port:i:3391\r\nusername:s:mark\r\ndomain:s:xyz\r\npassword 51:b:discard\r\ndesktopwidth:i:1920\r\ndesktopheight:i:1080\r\n";
        for b in [
            s.as_bytes().to_vec(),
            s.encode_utf16().flat_map(u16::to_le_bytes).collect(),
        ] {
            let p = parse(&b, "Lab", "").unwrap();
            assert_eq!(p.user, "xyz\\mark");
            assert_eq!(p.port, 3391);
            assert!(p.key.is_none());
            assert_eq!(p.size, [1920, 1080]);
            assert!(!serde_json::to_string(&p).unwrap().contains("discard"))
        }
        assert!(parse(b"full address:s:example\ngatewayhostname:s:rdg", "Lab", "").is_err())
    }
    #[test]
    #[ignore]
    fn local_export() {
        let batch = from_windows().unwrap();
        println!(
            "Read {} profiles, skipped {}",
            batch.entries.len(),
            batch.skipped
        );
        assert!(batch
            .entries
            .iter()
            .all(|p| p.key.is_none() && !p.host.is_empty()));
    }
}
