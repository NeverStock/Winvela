mod library;
mod profile;
mod session;
use library::{Library, Record, Ret, Secret, SCALES};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use session::{Action, Context, Profile, Session, State, Upload};
use std::{
    collections::BTreeMap,
    ffi::{c_char, c_void, CStr, CString},
    path::PathBuf,
};

struct Live {
    target: Record,
    s: Session,
}
pub struct Core {
    store: Library,
    gui: Context,
    live: BTreeMap<u64, Live>,
    closing: Vec<std::thread::JoinHandle<()>>,
    next: u64,
}

// The UI never gets a Keychain identifier or a saved password.
#[derive(Serialize, Deserialize)]
struct Pc {
    id: String,
    name: String,
    host: String,
    port: String,
    user: String,
    folder: String,
    size: [u32; 2],
    scale: u32,
    fit: bool,
    #[serde(default)]
    separate: bool,
    udp: bool,
    #[serde(default)]
    audio: library::Audio,
    remember: bool,
}
fn pc(r: &Record) -> Pc {
    Pc {
        id: r.id.clone(),
        name: r.name.clone(),
        host: r.host.clone(),
        port: r.port.to_string(),
        user: r.user.clone(),
        folder: r.folder.clone(),
        size: r.size,
        scale: r.scale,
        fit: r.fit_window,
        separate: r.separate,
        udp: r.udp,
        audio: r.audio,
        remember: r.key.is_some(),
    }
}
impl Pc {
    fn record(self, lib: &Library, new: bool) -> Ret<Record> {
        let mut r = if new || self.id.is_empty() {
            Record::default()
        } else {
            lib.book.find(&self.id).ok_or("error.profile")?.clone()
        };
        let (host, port) = profile::endpoint(&self.host)?;
        r.port = port
            .or_else(|| self.port.trim().parse().ok())
            .filter(|n| *n > 0)
            .ok_or("error.port")?;
        r.name = self.name.trim().to_owned();
        if r.name.is_empty() {
            r.name = host.clone()
        }
        r.host = host;
        r.user = self.user.trim().to_owned();
        r.folder = self.folder.trim().to_owned();
        if !SCALES.contains(&self.scale) || !Record::valid_size(self.size) || r.user.contains('\0')
        {
            return Err("error.settings".into());
        }
        r.scale = self.scale;
        r.size = self.size;
        r.fit_window = self.fit;
        r.separate = self.separate;
        r.udp = self.udp;
        // An imported profile must not opt the user into either audio stream.
        r.audio = if new {
            library::Audio::default()
        } else {
            self.audio
        };
        Ok(r)
    }
}
fn field<'a>(v: &'a Value, key: &str) -> Ret<&'a str> {
    v[key]
        .as_str()
        .ok_or_else(|| format!("error.settings\n{key}"))
}
fn parse_pc(v: &Value) -> Ret<Pc> {
    serde_json::from_value(v.clone()).map_err(|_| "error.settings".into())
}
impl Drop for Core {
    fn drop(&mut self) {
        self.shutdown();
    }
}
impl Core {
    // Stop all connections first. Even previously disconnected workers must
    // finish vk_free before the process tears down WinPR's global state.
    fn shutdown(&mut self) {
        for live in self.live.values() {
            live.s.stop();
        }
        self.live.clear();
        for worker in self.closing.drain(..) {
            let _ = worker.join();
        }
    }
    fn request(&mut self, v: Value, pass: &str) -> Ret<Value> {
        let op = field(&v, "op")?;
        let id = v["id"].as_u64().unwrap_or_default();
        let mut result = json!({});
        match op {
            "list" => {}
            "position" => {
                let p: [f32; 2] =
                    serde_json::from_value(v["point"].clone()).map_err(|_| "error.settings")?;
                self.store.save_button_position(p)?;
                return Ok(result);
            }
            "folder" => self
                .store
                .folder(v["old"].as_str(), field(&v, "name")?.trim())?,
            "delete" => self.store.remove(field(&v, "profile")?)?,
            "save" | "connect" => {
                let item = parse_pc(&v["pc"])?;
                let remember = item.remember;
                let mut r = item.record(&self.store, false)?;
                let old = self.store.book.find(&r.id);
                let stored =
                    old.filter(|saved| saved.key.is_some() && saved.target_eq(&r) && remember);
                let mut password = Secret::new(pass.to_owned());
                if op == "connect" {
                    if r.user.is_empty() {
                        return Err("error.user".into());
                    }
                    if pass.is_empty() {
                        password = stored.ok_or("error.password")?.secret()?;
                    }
                }
                if op == "save" || (remember && (!pass.is_empty() || old != Some(&r))) {
                    r = self.store.save(r, remember, pass)?;
                }
                result["pc"] = json!(pc(&r));
                if op == "connect" {
                    let size = if r.fit_window {
                        serde_json::from_value(v["size"].clone())
                            .ok()
                            .filter(|s| Record::valid_size(*s))
                            .unwrap_or(r.size)
                    } else {
                        r.size
                    };
                    self.next += 1;
                    let s = Session::start(
                        self.gui,
                        Profile {
                            pin: self.store.certificate(&r)?,
                            host: r.host.clone(),
                            port: r.port,
                            user: r.user.clone(),
                            password,
                            size,
                            scale: r.scale,
                            fit_window: r.fit_window,
                            udp: r.udp,
                            playback: r.audio.playback,
                            live_audio: r.audio.live,
                            microphone: r.audio.microphone && v["allowMicrophone"] == true,
                        },
                    );
                    self.live.insert(self.next, Live { target: r, s });
                    result["id"] = json!(self.next);
                }
            }
            "import" => {
                let folder = field(&v, "folder")?.trim();
                let mut records = Vec::new();
                for row in v["rows"].as_array().ok_or("error.settings")? {
                    let mut r = parse_pc(row)?.record(&self.store, true)?;
                    r.folder = folder.to_owned();
                    records.push(r);
                }
                result["count"] = json!(self.store.import(records)?);
            }
            "audio" => {
                let session = &self.live.get(&id).ok_or("error.closed")?.s;
                let on = v["enabled"].as_bool().ok_or("error.settings")?;
                let bit = match v["channel"].as_str() {
                    Some("speaker") => 1,
                    Some("mic") if !on || v["allowMicrophone"] == true => 2,
                    _ => return Err("error.settings".into()),
                };
                if !session.set_audio(bit, on) {
                    return Err("error.settings".into());
                }
                return Ok(result);
            }
            "disconnect" => {
                if let Some(live) = self.live.remove(&id) {
                    self.closing.extend(live.s.stop_async());
                }
                return Ok(result);
            }
            "shutdown" => {
                self.shutdown();
                return Ok(result);
            }
            "forgetCertificate" => {
                let target = self.store.book.find(field(&v, "profile")?).ok_or("error.profile")?;
                self.store.update_certificate(target, Some(field(&v, "fp")?), None)?;
            }
            "answer" => {
                let l = self.live.get_mut(&id).ok_or("error.tls")?;
                let State::Verify {answer, fp, previous, current, ..} = &l.s.state else {
                    return Err("error.tls".into());
                };
                if field(&v, "fp")? != fp { return Err("error.tls".into()); }
                let allow = v["allow"] == true;
                if allow && v["remember"] == true {
                    if !current { return Err("error.tls".into()); }
                    self.store.update_certificate(&l.target, previous.as_deref(), Some(fp))?;
                }
                answer.send(allow).map_err(|_| "error.tls")?;
                l.s.state = State::Connecting;
                if v["remember"] != true { return Ok(result); }
            }
            "poll" => {
                self.closing.retain(|worker| !worker.is_finished());
                let mut rows = Vec::new();
                self.live.retain(|&id,l|{
                    l.s.poll();
                    let (frames,udp,rtt)=l.s.stats();
                    let mut row=json!({"id":id,"name":l.target.name,"address":l.target.address(),"scale":l.target.scale,
                        "fit":l.target.fit_window,"frames":frames,"udp":udp,"rtt":rtt,"audio":l.s.audio()});
                    row["state"]=match &l.s.state{
                        State::Connecting=>json!("waiting"),
                        State::Active=>json!("active"),
                        State::Ended(e)=>{row["message"]=json!(e);json!("ended")},
                        State::Verify{fp,cn,changed,previous,current,..}=>{
                            row["previous"]=json!(previous);
                            row["current"]=json!(current);
                            row["fp"]=json!(fp);row["cn"]=json!(cn);row["changed"]=json!(changed);json!("verify")
                        }
                    };
                    rows.push(row);
                    !matches!(l.s.state,State::Ended(_))
                });
                return Ok(json!({"sessions":rows}));
            }
            _ => return Err("error.generic".into()),
        }
        if let Ok(pins) = self.store.certificates() {
            let known: BTreeMap<_, _> = self.store.book.items.iter().filter_map(|pc| {
                pins.get(&pc.address().to_ascii_lowercase()).map(|fp| (&pc.id, fp))
            }).collect();
            result["pins"] = json!(known);
        }
        result["items"] = json!(self.store.book.items.iter().map(pc).collect::<Vec<_>>());
        result["folders"] = json!(self.store.book.folders);
        result["warning"] = json!(std::mem::take(&mut self.store.warning));
        result["point"] = json!(self.store.button_position());
        Ok(result)
    }
}
fn reply(f: impl FnOnce() -> Ret<Value>) -> *mut c_char {
    let value = std::panic::catch_unwind(std::panic::AssertUnwindSafe(f))
        .unwrap_or_else(|_| Err("error.generic".into()))
        .unwrap_or_else(|e| json!({"error":e}));
    CString::new(value.to_string()).unwrap().into_raw()
}
unsafe fn string<'a>(s: *const c_char) -> &'a str {
    if s.is_null() {
        ""
    } else {
        CStr::from_ptr(s).to_str().unwrap_or("")
    }
}
// One-shot local diagnostic, called before the UI and connection workers exist.
#[no_mangle]
pub unsafe extern "C" fn vc_check_keychain(path: *const c_char, silent: i32) -> i32 {
    let library = Library::open(PathBuf::from(string(path)));
    if let Some((available, total)) = library.check_credentials(silent != 0) {
        println!("Winvela Access {available}/{total}");
        return if total == available { 0 } else { 1 };
    }
    2
}

// All Core calls and frame copies are serialized on the main thread. The only
// callback made from workers queues a wakeup without referencing the UI.
#[no_mangle]
pub unsafe extern "C" fn vc_open(path: *const c_char, wake: Option<extern "C" fn()>) -> *mut Core {
    Box::into_raw(Box::new(Core {
        store: Library::open(PathBuf::from(string(path))),
        live: BTreeMap::new(),
        closing: Vec::new(),
        gui: Context(wake),
        next: 0,
    }))
}
#[no_mangle]
pub unsafe extern "C" fn vc_close(core: *mut Core) {
    drop(Box::from_raw(core))
}
#[no_mangle]
pub unsafe extern "C" fn vc_request(
    core: *mut Core,
    msg: *const c_char,
    pass: *const c_char,
) -> *mut c_char {
    reply(|| {
        (*core).request(
            serde_json::from_str(string(msg)).map_err(|_| "error.settings")?,
            string(pass),
        )
    })
}
#[no_mangle]
pub unsafe extern "C" fn vc_sources(paths: *const c_char) -> *mut c_char {
    reply(|| {
        let batch = if paths.is_null() {
            profile::from_windows()?
        } else {
            profile::files(
                &serde_json::from_str::<Vec<PathBuf>>(string(paths))
                    .map_err(|_| "error.readFile")?,
            )
        };
        Ok(
            json!({"items":batch.entries.iter().map(pc).collect::<Vec<_>>(),"skipped":batch.skipped}),
        )
    })
}
#[no_mangle]
pub unsafe extern "C" fn vc_release(data: *mut c_char) {
    drop(CString::from_raw(data))
}
#[no_mangle]
pub unsafe extern "C" fn vc_upload(
    core: *const Core,
    id: u64,
    full: i32,
    target: *mut c_void,
    copy: Upload,
) {
    if let Some(l) = (*core).live.get(&id) {
        l.s.upload(target, copy, full != 0)
    }
}
#[no_mangle]
pub unsafe extern "C" fn vc_input(core: *const Core, id: u64, k: u32, code: u32, x: u32, y: u32) {
    if let Some(l) = (*core).live.get(&id) {
        let key = code as u16;
        let a = match k {
            0 => Action::Mouse(key, x as u16, y as u16),
            1 => Action::Key(key, x != 0, y != 0),
            2 => Action::Char(key),
            3 => Action::Focus,
            4 if l.target.fit_window && Record::valid_size([x, y]) => {
                l.s.resize([x, y]);
                return;
            }
            _ => return,
        };
        l.s.send(&[a])
    }
}
#[no_mangle]
pub unsafe extern "C" fn vc_text(core: *const Core, id: u64, data: *const c_char) {
    if let Some(l) = (*core).live.get(&id) {
        let mut actions = Vec::new();
        for c in string(data).replace("\r\n", "\n").encode_utf16().take(4096) {
            match c {
                9 | 10 | 13 => {
                    let k = if c == 9 { 15 } else { 28 };
                    actions.extend([Action::Key(k, true, false), Action::Key(k, false, false)])
                }
                32.. => actions.push(Action::Char(c)),
                _ => {}
            }
        }
        l.s.send(&actions)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn core(path: PathBuf) -> Core {
        Core {
            store: Library::open(path),
            gui: Context::default(),
            live: BTreeMap::new(),
            closing: Vec::new(),
            next: 0,
        }
    }
    #[test]
    fn shutdown_joins_disconnected_workers() {
        let path = std::env::temp_dir().join(Record::default().id);
        let mut c = core(path.clone());
        let (done, received) = std::sync::mpsc::channel();
        c.closing.push(std::thread::spawn(move || {
            done.send(()).unwrap();
        }));
        c.request(json!({"op":"shutdown"}), "").unwrap();
        assert!(c.closing.is_empty());
        assert!(received.try_recv().is_ok());
        c.request(json!({"op":"shutdown"}), "").unwrap();
        if path.is_dir() {
            std::fs::remove_dir_all(path).unwrap();
        }
    }
    #[test]
    #[ignore] // Requires the isolated NLA server launched by scripts/test.sh.
    fn certificate_reconnect() {
        use std::time::{Duration, Instant};
        let path = std::env::temp_dir().join(Record::default().id);
        let mut pc = pc(&Record::default());
        pc.id.clear();
        pc.name = "TLS test".into();
        pc.host = "127.0.0.1".into();
        pc.port = "33967".into();
        pc.user = "unit".into();
        pc.udp = false;
        let mut c = core(path.clone());
        let saved = c.request(json!({"op":"save","pc":pc}), "").unwrap()["pc"].clone();
        let profile = saved["id"].as_str().unwrap();
        let expected = std::env::var("TEST_CERT").unwrap();
        let different = ["BB"; 32].join(":");
        for step in ["once", "remember", "reuse", "changed", "replace", "reuse", "forget"] {
            let mut c = core(path.clone());
            let target = c.store.book.find(profile).unwrap();
            if step == "changed" {
                let old = c.store.certificate(target).unwrap().unwrap();
                c.store.update_certificate(target, Some(&old), Some(&different)).unwrap();
            }
            if step == "forget" {
                let fp = c.store.certificate(target).unwrap().unwrap();
                let reply = c.request(json!({"op":"forgetCertificate","profile":profile,"fp":fp}), "").unwrap();
                assert!(reply["pins"][profile].is_null());
            }
            let id = c.request(json!({"op":"connect","pc":saved}), "sample").unwrap()["id"].clone();
            let start = Instant::now();
            let mut asked = false;
            loop {
                assert!(start.elapsed() < Duration::from_secs(14), "timeout at {step}");
                let response = c.request(json!({"op":"poll"}), "").unwrap();
                let row = &response["sessions"][0];
                match row["state"].as_str().unwrap() {
                    "verify" => {
                        assert!(!asked && step != "reuse", "unexpected prompt at {step}");
                        asked = true;
                        assert_eq!(row["current"], true);
                        let mismatch = matches!(step, "changed" | "replace");
                        assert_eq!(row["changed"], mismatch);
                        assert_eq!(row["previous"].as_str(), mismatch.then_some(different.as_str()));
                        let fp = row["fp"].as_str().unwrap();
                        assert_eq!(fp.replace(':', "").to_lowercase(), expected);
                        if step == "forget" {
                            c.request(json!({"op":"disconnect","id":id}), "").unwrap();
                            break;
                        }
                        assert!(c.request(json!({"op":"answer","id":id,"fp":"bad",
                            "allow":true,"remember":true}), "").is_err());
                        let remember = matches!(step, "remember" | "replace");
                        let reply = c.request(json!({"op":"answer","id":id,"fp":fp,
                            "allow":true,"remember":remember}), "").unwrap();
                        if remember { assert_eq!(reply["pins"][profile], fp); }
                    }
                    "active" if row["frames"].as_u64().unwrap() > 0 => {
                        assert_eq!(asked, step != "reuse");
                        break;
                    }
                    "waiting" | "active" => {}
                    _ => panic!("failure at {step}: {row}"),
                }
                std::thread::sleep(Duration::from_millis(15));
            }
            c.shutdown();
            let target = c.store.book.find(profile).unwrap();
            let pin = c.store.certificate(target).unwrap();
            match step {
                "once" | "forget" => assert_eq!(pin, None),
                "changed" => assert_eq!(pin.as_deref(), Some(different.as_str())),
                _ => assert_eq!(pin.unwrap().replace(':', "").to_lowercase(), expected),
            }
            eprintln!("certificate {step}: prompted={asked}");
        }
        std::fs::remove_dir_all(path).unwrap();
    }
    #[test]
    fn ui_round_trip() {
        let path = std::env::temp_dir().join(Record::default().id);
        let mut c = core(path.clone());
        let mut entry = pc(&Record::default());
        entry.id.clear();
        entry.name = "Работа".into();
        entry.host = "office.example:3391".into();
        entry.scale = 150;
        entry.user = "demo".into();
        let saved = c
            .request(json!({"op":"save","pc":entry}), "private")
            .unwrap();
        assert_eq!(saved["pc"]["port"], "3391");
        assert!(saved["pc"].get("key").is_none());
        assert!(!saved.to_string().contains("private"));
        let mut item = saved["pc"].clone();
        let loaded = core(path.clone())
            .request(json!({"op":"list"}), "")
            .unwrap();
        assert_eq!(loaded["items"][0], item);
        item["fit"] = json!(false);
        item["separate"] = json!(true);
        assert_eq!(
            item["audio"],
            json!({"playback":false,"microphone":false,"live":false})
        );
        item["audio"] = json!({"playback":true,"microphone":false,"live":true});
        item["size"] = json!([1920, 1080]);
        c.request(json!({"op":"save","pc":item}), "").unwrap();
        c.request(json!({"op":"position","point":[0.75,0.2]}), "")
            .unwrap();
        let data = core(path.clone())
            .request(json!({"op":"list"}), "")
            .unwrap();
        assert_eq!(data["items"][0], item);
        assert_eq!(data["point"][0], 0.75);
        assert_eq!(data["items"].as_array().unwrap().len(), 1);
        assert!(c.request(json!({"op":"connect","pc":item}), "").is_err());
        assert!(c.live.is_empty());
        std::fs::remove_dir_all(path).unwrap();
    }
    #[test]
    fn import_and_move() {
        let path = std::env::temp_dir().join(Record::default().id);
        let mut c = core(path.clone());
        let mut item = pc(&Record::default());
        item.name = "Demo".into();
        item.host = "demo.example".into();
        item.audio.live = true;
        item.audio.playback = true;
        item.audio.microphone = true;
        let data = c
            .request(json!({"op":"import","rows":[item,item],"folder":"Mac"}), "")
            .unwrap();
        assert_eq!(data["count"], 1);
        c.request(json!({"op":"folder","old":"Mac","name":"Work"}), "")
            .unwrap();
        let result = c.request(json!({"op":"list"}), "").unwrap();
        assert_eq!(result["items"][0]["folder"], "Work");
        assert_eq!(
            result["items"][0]["audio"],
            json!({"playback":false,"microphone":false,"live":false})
        );
        let id = &result["items"][0]["id"];
        c.request(json!({"op":"delete","profile":id}), "").unwrap();
        assert!(c.store.book.items.is_empty());
        std::fs::remove_dir_all(path).unwrap();
    }
}

#[no_mangle]
pub unsafe extern "C" fn vc_clipboard_status(core: *const Core, id: u64) -> i32 {
    (*core).live.get(&id).map_or(0, |l| l.s.clipboard_status())
}
#[no_mangle]
pub unsafe extern "C" fn vc_clipboard_begin_copy(core: *const Core, id: u64) {
    if let Some(live) = (*core).live.get(&id) {
        live.s.begin_copy();
    }
}
#[no_mangle]
pub unsafe extern "C" fn vc_clipboard(
    core: *const Core,
    id: u64,
    active: i32,
    target: *mut c_void,
    copy: session::Receive,
) -> i32 {
    (*core)
        .live
        .get(&id)
        .map_or(0, |l| l.s.clipboard(active, target, copy))
}
#[no_mangle]
pub unsafe extern "C" fn vc_publish(
    core: *const Core,
    id: u64,
    format: u32,
    ptr: *const u8,
    len: u32,
) {
    if let Some(l) = (*core).live.get(&id) {
        let data = if ptr.is_null() || (format != session::FILES && len > 32 * 1024 * 1024) {
            &[]
        } else {
            std::slice::from_raw_parts(ptr, len as usize)
        };
        l.s.publish(format, data)
    }
}

#[no_mangle]
pub unsafe extern "C" fn vc_file_status(
    core: *const Core,
    id: u64,
    progress: &mut session::Progress,
) -> i32 {
    (*core)
        .live
        .get(&id)
        .map_or(0, |l| l.s.file_status(progress))
}
