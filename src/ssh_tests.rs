//! Optional integration suite started by scripts/test-ssh.sh. The regular
//! offline tests do not need a Python SSH server or any credentials.
use super::*;
use std::{
    env, fs,
    path::Path,
    thread,
    time::{Duration, Instant},
};

fn fixture_core(dir: &Path) -> Core {
    Core {
        store: Library::open(dir.into()),
        gui: Context::default(),
        live: BTreeMap::new(),
        closing: Vec::new(),
        next: 0,
    }
}

fn connect(c: &mut Core, profile: &Value, password: &str) -> u64 {
    c.request(json!({"op":"connect","pc":profile}), password)
        .unwrap()["id"]
        .as_u64()
        .unwrap()
}

fn until<T>(description: &str, mut next: impl FnMut() -> Option<T>) -> T {
    let deadline = Instant::now() + Duration::from_secs(12);
    loop {
        if let Some(result) = next() {
            return result;
        }
        assert!(
            Instant::now() < deadline,
            "timeout waiting for {description}"
        );
        thread::sleep(Duration::from_millis(5));
    }
}

fn state(c: &mut Core, id: u64, expected: &str) -> Value {
    until(expected, || {
        let rows = c.request(json!({"op":"poll"}), "").unwrap();
        let row = rows["sessions"]
            .as_array()
            .unwrap()
            .iter()
            .find(|r| r["id"] == id)
            .unwrap();
        if row["state"] == "waiting" {
            return None;
        }
        assert_eq!(row["state"], expected, "unexpected session state {row}");
        Some(row.clone())
    })
}

fn accept(c: &mut Core, id: u64, fp: &str, remember: bool) {
    c.request(
        json!({"op":"answer","id":id,"fp":fp,"allow":true,"remember":remember}),
        "",
    )
    .unwrap();
    state(c, id, "active");
}

fn terminal(s: &Session, expected: &[u8]) {
    let mut output = Vec::new();
    until("terminal output", || {
        output.extend(s.ssh_output()?);
        assert!(output.len() < 1024 * 1024);
        output
            .windows(expected.len())
            .any(|part| part == expected)
            .then_some(())
    })
}

fn event(c: &Core, id: u64) -> Value {
    until("SFTP event", || {
        Some(serde_json::from_slice(&c.live[&id].s.ssh_output()?).unwrap())
    })
}

fn request(c: &mut Core, id: u64, mut op: Value) -> Value {
    op["op"] = json!("sftp");
    op["id"] = json!(id);
    c.request(op, "").unwrap();
    let mut completed = 0;
    let mut total = None;
    loop {
        let next = event(c, id);
        if next["event"] == "scanning" {
            continue;
        }
        if next["event"] == "done" {
            assert_eq!(total, Some(completed));
        }
        if next["event"] != "progress" {
            return next;
        }
        let done = next["done"].as_u64().unwrap();
        let bytes = next["total"].as_u64().unwrap();
        assert_eq!(*total.get_or_insert(bytes), bytes);
        assert!(completed <= done && done <= bytes);
        completed = done;
    }
}

fn cancel_transfer(c: &mut Core, id: u64, mut op: Value, bytes: u64, files: u64) {
    op["op"] = json!("sftp");
    op["id"] = json!(id);
    let batch = op["items"].is_array();
    c.request(op, "").unwrap();
    if batch {
        assert_eq!(event(c, id)["event"], "scanning");
    }
    let first = event(c, id);
    assert_eq!(first["event"], "progress", "{first}");
    assert_eq!(first["done"], 0);
    assert_eq!(first["total"], bytes);
    assert_eq!(first["count"], files);
    c.request(json!({"op":"sftp","id":id,"action":"cancel"}), "")
        .unwrap();
    let result = until("cancel", || {
        let next = event(c, id);
        (next["event"] != "progress").then_some(next)
    });
    assert_eq!(result["message"], "error.canceled");
}

fn assert_quarantined(path: &Path) {
    use std::os::fd::AsRawFd;
    let file = fs::File::open(path).unwrap();
    let n = unsafe {
        libc::fgetxattr(
            file.as_raw_fd(),
            c"com.apple.quarantine".as_ptr(),
            std::ptr::null_mut(),
            0,
            0,
            0,
        )
    };
    assert!(n > 0, "missing download quarantine");
}

fn check_transfers(c: &mut Core, id: u64, sandbox: &Path, remote: &Path) {
    let listing = request(c, id, json!({"action":"list","path":"."}));
    assert_eq!(listing["event"], "list", "{listing}");
    assert_eq!(listing["path"], "/");
    let rows = listing["items"].as_array().unwrap();
    assert!(rows
        .iter()
        .any(|r| r["name"] == "folder" && r["dir"] == true));
    assert!(rows
        .iter()
        .any(|r| r["name"] == "hello.txt" && r["file"] == true));
    let folder = request(c, id, json!({"action":"list","path":"/folder"}));
    assert_eq!(folder["items"], json!([]));
    let upload = sandbox.join("upload");
    let download = sandbox.join("download");
    fs::create_dir(&upload).unwrap();
    fs::create_dir(&download).unwrap();
    for (name, size) in [("Документ 你好.txt", 2 * 1024 * 1024 + 37), ("empty", 0)] {
        let data: Vec<_> = (0..size).map(|n| (n % 251) as u8).collect();
        let src = upload.join(name);
        let dest = download.join(name);
        let path = format!("/folder/{name}");
        let on_server = remote.join("folder").join(name);
        fs::write(&src, &data).unwrap();
        let put = json!({"action":"upload","remote":path,"local":src});
        let get = json!({"action":"download","remote":path,"local":dest});
        assert_eq!(request(c, id, put.clone()), json!({"event":"done"}));
        assert_eq!(fs::read(&on_server).unwrap(), data);
        fs::write(&src, b"must not overwrite").unwrap();
        assert_eq!(request(c, id, put)["message"], "error.exists");
        assert_eq!(fs::read(&on_server).unwrap(), data);
        assert_eq!(request(c, id, get.clone()), json!({"event":"done"}));
        assert_eq!(fs::read(&dest).unwrap(), data);
        assert_quarantined(&dest);
        fs::write(&dest, b"already here").unwrap();
        assert_eq!(request(c, id, get)["message"], "error.exists");
        assert_eq!(fs::read(&dest).unwrap(), b"already here");
    }
    // Test both cancellations immediately after the first progress event, once
    // the destination staging file has already been created by the worker.
    for (action, source, dest, path) in [
        (
            "download",
            remote.join("cancel.bin"),
            download.join("cancel.bin"),
            "/cancel.bin",
        ),
        (
            "upload",
            upload.join("cancel.bin"),
            remote.join("folder/cancel.bin"),
            "/folder/cancel.bin",
        ),
    ] {
        fs::File::create(&source)
            .unwrap()
            .set_len(2 * 1024 * 1024)
            .unwrap();
        let local = if action == "download" { &dest } else { &source };
        let op = json!({"action":action,"remote":path,"local":local});
        cancel_transfer(c, id, op, 2 * 1024 * 1024, 1);
        assert!(!dest.exists());
    }
    for dir in [&download, &remote.join("folder")] {
        assert_eq!(
            fs::read_dir(dir).unwrap().count(),
            2,
            "unexpected partial file"
        );
    }
    let top = request(c, id, json!({"action":"list","path":"/folder/.."}));
    assert_eq!(top["path"], "/");
}

fn check_batches(c: &mut Core, id: u64, sandbox: &Path, remote: &Path) {
    use std::os::unix::fs::symlink;
    let from = sandbox.join("outgoing");
    let server = remote.join("batch");
    let to = sandbox.join("incoming");
    for dir in [&from, &server, &to] {
        fs::create_dir(dir).unwrap();
    }
    fs::create_dir_all(from.join("Каталог/深い/empty")).unwrap();
    let contents = [
        ("Каталог/深い/notes.txt", "Привет!"),
        ("Каталог/.hidden", "hidden"),
        ("one.txt", "first"),
        ("two.txt", "second"),
    ];
    for (name, data) in contents {
        fs::write(from.join(name), data).unwrap();
    }
    let batch = |action: &str, local: &Path, names: &[&str]| {
        let items: Vec<_> = names
            .iter()
            .map(|name| json!({"local":local.join(name),"remote":format!("/batch/{name}")}))
            .collect();
        json!({"action":action, "items":items})
    };
    for (action, src, dest, local) in [
        ("upload", &from, &server, &from),
        ("download", &server, &to, &to),
    ] {
        let op = batch(action, local, &["Каталог", "one.txt", "two.txt"]);
        let duplicate = batch(action, local, &["one.txt", "one.txt"]);
        assert_eq!(request(c, id, duplicate)["message"], "error.exists");
        // Discover a late conflict before committing any other top-level item.
        let blocker = dest.join("two.txt");
        fs::write(&blocker, "protected").unwrap();
        assert_eq!(request(c, id, op.clone())["message"], "error.exists");
        assert_eq!(fs::read_to_string(&blocker).unwrap(), "protected");
        fs::remove_file(blocker).unwrap();
        assert_eq!(fs::read_dir(dest).unwrap().count(), 0);

        // An otherwise valid tree must not cause a nested link to be followed.
        let link = src.join("Каталог/深い/link");
        symlink("../../one.txt", &link).unwrap();
        assert_eq!(request(c, id, op.clone())["message"], "error.sftpLink");
        fs::remove_file(link).unwrap();
        assert_eq!(fs::read_dir(dest).unwrap().count(), 0);

        assert_eq!(request(c, id, op), json!({"event":"done"}));
        assert!(dest.join("Каталог/深い/empty").is_dir());
        for (name, data) in contents {
            let file = dest.join(name);
            assert_eq!(fs::read_to_string(&file).unwrap(), data);
            if action == "download" {
                assert_quarantined(&file);
            }
        }

        // Cancel a recursive transfer with a second selection still pending.
        fs::create_dir_all(src.join("large/sub")).unwrap();
        fs::File::create(src.join("large/sub/cancel.bin"))
            .unwrap()
            .set_len(2 * 1024 * 1024)
            .unwrap();
        fs::write(src.join("later"), b"abc").unwrap();
        let op = batch(action, local, &["large", "later"]);
        cancel_transfer(c, id, op, 2 * 1024 * 1024 + 3, 2);
        assert_eq!(
            fs::read_dir(dest).unwrap().count(),
            3,
            "incomplete batch left behind"
        );
        // Empty selections of files can still carry an entire directory tree.
        fs::create_dir_all(src.join("folders/empty")).unwrap();
        let folders = batch(action, local, &["folders"]);
        assert_eq!(request(c, id, folders), json!({"event":"done"}));
        assert!(dest.join("folders/empty").is_dir());
    }
}

fn route_fixture(c:&mut Core,draft:&mut Pc){
    if let Ok(path)=env::var("WINVELA_TEST_VPN_PATH"){
        let check=c.request(json!({"op":"vpnInspect","path":path}),"").unwrap();
        assert_eq!(check["vpnLogin"], false);
        assert!(c.request(json!({"op":"vpnAdd","path":path,"name":"Test","vpnStamp":"changed"}),"").is_err());
        let response=c.request(json!({"op":"vpnAdd","path":path,"name":"Test","vpnStamp":check["vpnStamp"]}),"").unwrap();
        let id=response["vpnID"].as_str().unwrap();
        let protocol=if path.ends_with(".ovpn"){"openvpn"}else{"awg"};
        assert_eq!(response["vpns"][0][protocol],true);
        assert!(!response.to_string().contains("PRIVATE KEY"));
        assert!(!response.to_string().contains("PrivateKey"));
        assert!(crate::library::vpn::load(id).unwrap().as_bytes()==crate::library::vpn::fixture(&path).as_bytes());
        draft.vpn=Some(id.into());
        draft.host="10.98.0.1".into();
    }else{draft.host="127.0.0.1".into();}
}
fn check_key_auth(sandbox: &Path, port: &str, fp: &str) {
    let dir = sandbox.join("key-profiles");
    fs::create_dir(&dir).unwrap();
    let mut c = fixture_core(&dir);
    let mut draft = pc(&Record::default());
    draft.id.clear();
    route_fixture(&mut c,&mut draft);
    draft.port = port.into();
    draft.user = "unit".into();
    let mut save = |kind: Protocol, key: &str, phrase: &str| {
        draft.kind = kind;
        let mut profile = json!(draft);
        profile["privateKey"] = json!(env::var(key).unwrap());
        let saved = c
            .request(json!({"op":"save","pc":profile}), phrase)
            .unwrap();
        assert_eq!(saved["pc"]["remember"], false);
        assert_eq!(saved["pc"]["privateKey"], profile["privateKey"]);
        saved["pc"].clone()
    };
    let ssh = save(
        Protocol::Ssh,
        "WINVELA_TEST_SSH_LOCKED_KEY",
        "fixture phrase",
    );
    let sftp = save(Protocol::Sftp, "WINVELA_TEST_SSH_KEY", "");
    drop(c);
    let mut c = fixture_core(&dir);
    let profiles = c.request(json!({"op":"list"}), "").unwrap();
    for entry in [&ssh, &sftp] {
        assert!(profiles["items"].as_array().unwrap().contains(entry));
    }
    let auth_count = || fs::metadata(sandbox.join("auth")).unwrap().len();
    let before = auth_count();
    let rejected = connect(&mut c, &ssh, "fixture phrase");
    assert_eq!(state(&mut c, rejected, "verify")["fp"], fp);
    c.request(
        json!({"op":"answer","id":rejected,"fp":fp,"allow":false}),
        "",
    )
    .unwrap();
    assert_eq!(state(&mut c, rejected, "ended")["message"], "error.sshKey");
    assert_eq!(before, auth_count());

    let files = connect(&mut c, &sftp, "");
    assert_eq!(state(&mut c, files, "verify")["fp"], fp);
    accept(&mut c, files, fp, true);
    assert_eq!(
        request(&mut c, files, json!({"action":"list","path":"."}))["event"],
        "list"
    );
    // A valid server password is a wrong passphrase. No fallback is allowed.
    let wrong = connect(&mut c, &ssh, "sample");
    assert_eq!(state(&mut c, wrong, "ended")["message"], "error.sshKeyAuth");
    let blank = connect(&mut c, &ssh, "");
    assert_eq!(state(&mut c, blank, "ended")["message"], "error.sshKeyAuth");
    for name in ["client-rsa", "client-ecdsa"] {
        let mut other = ssh.clone();
        other["privateKey"] = json!(sandbox.join(name));
        let id = connect(&mut c, &other, "");
        state(&mut c, id, "active");
        terminal(&c.live[&id].s, b"Winvela SSH ready\r\n");
        c.request(json!({"op":"disconnect","id":id}), "").unwrap();
    }
    let mut missing = ssh.clone();
    missing["privateKey"] = json!(sandbox.join("missing"));
    let missing = connect(&mut c, &missing, "");
    assert_eq!(
        state(&mut c, missing, "ended")["message"],
        "error.sshPrivateKey"
    );
    let shell = connect(&mut c, &ssh, "fixture phrase");
    state(&mut c, shell, "active");
    terminal(&c.live[&shell].s, b"Winvela SSH ready\r\n");
    c.shutdown();
    for entry in fs::read_dir(dir).unwrap() {
        let path = entry.unwrap().path();
        if path.is_file() {
            let data = fs::read_to_string(path).unwrap();
            assert!(!data.contains("fixture phrase") && !data.contains("OPENSSH PRIVATE KEY"));
        }
    }
}

#[test]
fn ssh_and_sftp_loopback() {
    let Ok(port) = env::var("WINVELA_TEST_SSH_PORT") else {
        return;
    };
    let fp = env::var("WINVELA_TEST_SSH_FP").unwrap();
    let remote = PathBuf::from(env::var_os("WINVELA_TEST_SSH_ROOT").unwrap());
    let sandbox = remote.parent().unwrap();
    let dir = sandbox.join("profiles");
    let auth_count = || fs::metadata(sandbox.join("auth")).unwrap().len();
    fs::create_dir(&dir).unwrap();
    let mut c = fixture_core(&dir);
    let mut draft = pc(&Record::default());
    draft.id.clear();
    draft.kind = Protocol::Ssh;
    route_fixture(&mut c,&mut draft);
    draft.port = port;
    draft.user = "unit".into();
    let shell = c.request(json!({"op":"save","pc":draft}), "").unwrap()["pc"].clone();
    draft.kind = Protocol::Sftp;
    let browser = c.request(json!({"op":"save","pc":draft}), "").unwrap()["pc"].clone();
    assert_ne!(shell["id"], browser["id"]);
    assert_eq!(shell["udp"], false);
    assert_eq!(browser["fit"], false);

    let rejected = connect(&mut c, &shell, "sample");
    let first = state(&mut c, rejected, "verify");
    assert_eq!(first["fp"], fp);
    assert_eq!(first["changed"], false);
    c.request(
        json!({"op":"answer","id":rejected,"fp":fp,"allow":false}),
        "",
    )
    .unwrap();
    assert_eq!(state(&mut c, rejected, "ended")["message"], "error.sshKey");
    assert_eq!(auth_count(), 0, "login attempted before host key approval");
    check_key_auth(sandbox, shell["port"].as_str().unwrap(), &fp);

    let once = connect(&mut c, &shell, "wrong");
    state(&mut c, once, "verify");
    c.request(
        json!({"op":"answer","id":once,"fp":fp,"allow":true,"remember":false}),
        "",
    )
    .unwrap();
    assert_eq!(state(&mut c, once, "ended")["message"], "error.sshAuth");
    assert!(c.store.host_keys().unwrap().is_empty());

    let ssh = connect(&mut c, &shell, "sample");
    assert_eq!(state(&mut c, ssh, "verify")["fp"], fp);
    accept(&mut c, ssh, &fp, true);
    terminal(&c.live[&ssh].s, b"Winvela SSH ready\r\n");
    let bytes = "Русский текст 🌐\0\r".as_bytes();
    unsafe {
        assert!(vc_ssh_input(&c, ssh, bytes.as_ptr(), bytes.len()));
    }
    terminal(&c.live[&ssh].s, bytes);
    unsafe {
        vc_ssh_resize(&c, ssh, 112, 39);
    }
    terminal(&c.live[&ssh].s, b"112x39\r\n");

    let mut other = fixture_core(&dir);
    let pins = other.request(json!({"op":"list"}), "").unwrap()["pins"].clone();
    assert_eq!(pins[shell["id"].as_str().unwrap()], fp);
    assert_eq!(pins[browser["id"].as_str().unwrap()], fp);
    let files = connect(&mut c, &browser, "sample");
    state(&mut c, files, "active");
    assert!(c
        .request(json!({"op":"sftp","id":ssh,"action":"list","path":"."}), "")
        .is_err());
    unsafe {
        assert!(!vc_ssh_input(&c, files, bytes.as_ptr(), bytes.len()));
    }
    check_transfers(&mut c, files, sandbox, &remote);
    check_batches(&mut c, files, sandbox, &remote);
    c.request(json!({"op":"disconnect","id":files}), "")
        .unwrap();
    assert!(c.live[&ssh].s.ssh_input(b"still online"));
    terminal(&c.live[&ssh].s, b"still online");
    c.request(json!({"op":"disconnect","id":ssh}), "").unwrap();

    // Simulate the old key in an isolated trust store, then reconnect to the
    // original server on the same port and require an explicit replacement.
    let previous = format!("SHA256:{}", "A".repeat(43));
    let target = c.store.book.find(shell["id"].as_str().unwrap()).unwrap();
    c.store
        .update_certificate(target, Some(&fp), Some(&previous))
        .unwrap();
    let before = auth_count();
    let mut with_key = shell.clone();
    with_key["privateKey"] = json!(env::var("WINVELA_TEST_SSH_KEY").unwrap());
    c.request(json!({"op":"save","pc":with_key}), "").unwrap();
    let mut tunneled = pc(&Record::default());
    tunneled.id.clear();
    tunneled.kind = Protocol::Vnc;
    tunneled.host = draft.host.clone();
    tunneled.port = "5900".into();
    tunneled.ssh_tunnel = Some(shell["id"].as_str().unwrap().into());
    let vnc = json!(tunneled);
    let blocked = connect(&mut c, &vnc, "sample");
    assert_eq!(state(&mut c, blocked, "ended")["message"], "error.vncTunnelKey");
    assert_eq!(auth_count(), before);
    let changed = connect(&mut c, &shell, "sample");
    let prompt = state(&mut c, changed, "verify");
    assert_eq!(prompt["previous"], previous);
    assert_eq!(prompt["changed"], true);
    assert_eq!(prompt["fp"], fp);
    assert_eq!(before, auth_count());
    accept(&mut c, changed, &fp, true);
    c.request(
        json!({"op":"forgetCertificate","profile":browser["id"],"fp":fp}),
        "",
    )
    .unwrap();
    assert!(c.store.host_keys().unwrap().is_empty());
    assert_eq!(c.request(json!({"op":"connect","pc":vnc}), "sample").unwrap_err(), "error.vncTunnelKey");
    c.shutdown();
    assert!(c.live.is_empty() && c.closing.is_empty());
}

#[test]
fn ssh_profile_compatibility_and_trust_boundaries() {
    let dir = env::temp_dir().join(Record::default().id);
    let mut c = fixture_core(&dir);
    let save = |c: &mut Core, kind: Protocol| {
        let mut entry = pc(&Record::default());
        entry.id.clear();
        entry.kind = kind;
        entry.host = "server.example".into();
        entry.port = "2222".into();
        entry.user = "unit".into();
        entry.separate = true;
        c.request(json!({"op":"save","pc":entry}), "").unwrap()["pc"].clone()
    };
    let rdp = save(&mut c, Protocol::Rdp);
    save(&mut c, Protocol::Vnc);
    let legacy = || ["connections-v1.json", "vnc-v1.json"].map(|f| fs::read(dir.join(f)).unwrap());
    let before = legacy();
    let shell = save(&mut c, Protocol::Ssh);
    let files = save(&mut c, Protocol::Sftp);
    assert_eq!(legacy(), before);
    let book = Library::open(dir.clone());
    assert_eq!(book.book.items.len(), 4);
    let saved = |entry: &Value| book.book.find(entry["id"].as_str().unwrap()).unwrap();
    let (ssh, sftp, rdp) = (saved(&shell), saved(&files), saved(&rdp));
    assert_eq!(ssh.user, "unit");
    assert!(ssh.separate && sftp.separate && !ssh.target_eq(sftp));
    let host_key = format!("SHA256:{}", "A".repeat(43));
    let cert = ["01"; 32].join(":");
    book.update_certificate(rdp, None, Some(&cert)).unwrap();
    assert!(book.certificate(ssh).unwrap().is_none());
    assert!(book.update_certificate(ssh, None, Some(&cert)).is_err());
    book.update_certificate(ssh, None, Some(&host_key)).unwrap();
    assert_eq!(book.certificate(sftp).unwrap(), Some(host_key));
    let mut different = sftp.clone();
    different.port += 1;
    assert!(book.certificate(&different).unwrap().is_none());
    let mut vnc = pc(&Record::default());
    vnc.kind = Protocol::Vnc;
    vnc.id.clear();
    vnc.port = "5900".into();
    vnc.host = ssh.host.clone();
    for bad in [&sftp.id, &rdp.id, &ssh.id] {
        vnc.ssh_tunnel = Some(bad.clone());
        // Even the SSH profile is ineligible until it has a saved login.
        assert_eq!(c.request(json!({"op":"save","pc":vnc}), "").unwrap_err(), "error.vncTunnelProfile");
    }
    let mut identity = shell.clone();
    identity["privateKey"] = json!(dir.join("test-identity"));
    c.request(json!({"op":"save","pc":identity}), "").unwrap();
    let tunnel = c.request(json!({"op":"save","pc":vnc}), "").unwrap()["pc"].clone();
    let mut reopened = fixture_core(&dir);
    let via = reopened.store.book.find(tunnel["id"].as_str().unwrap()).unwrap();
    assert_eq!(via.ssh_tunnel.as_deref(), Some(ssh.id.as_str()));
    let mut plain = via.clone();
    plain.ssh_tunnel = None;
    assert!(!via.target_eq(&plain));
    assert_eq!(legacy(), before);
    vnc.host = "other.example".into();
    assert_eq!(reopened.request(json!({"op":"connect","pc":vnc}), "example").unwrap_err(), "error.vncTunnelProfile");
    reopened.request(json!({"op":"delete","profile":ssh.id}), "").unwrap();
    assert_eq!(reopened.request(json!({"op":"connect","pc":tunnel}), "example").unwrap_err(), "error.vncTunnelProfile");
    fs::write(dir.join("ssh-host-keys-v1.json"), b"corrupt").unwrap();
    assert_eq!(book.certificate(ssh).unwrap_err(), "error.sshStore");
    assert_eq!(book.certificate(rdp).unwrap(), Some(cert));
    fs::remove_dir_all(dir).unwrap();
}
