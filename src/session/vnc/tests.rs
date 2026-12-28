use super::super::{Action, Context, Session};
use super::*;
use crate::library::Protocol;
use std::net::TcpListener;
use std::thread;

fn pair() -> (Session, TcpStream) {
    pair_via(None)
}
fn pair_via(tunnel: Option<super::super::Tunnel>) -> (Session, TcpStream) {
    let listener = TcpListener::bind(("127.0.0.1", 0)).unwrap();
    if tunnel.is_some() {
        let dir = std::path::PathBuf::from(std::env::var_os("WINVELA_TEST_SSH_ROOT").unwrap());
        std::fs::write(dir.parent().unwrap().join("vnc-port"), listener.local_addr().unwrap().port().to_string()).unwrap();
    }
    let vpn=tunnel.as_ref().and_then(|_|std::env::var_os("WINVELA_TEST_VPN_PATH"))
        .map(|path|crate::library::vpn::fixture(path));
    let mut session = Session::start_routed(
        Context::default(),
        Profile {
            kind: Protocol::Vnc,
            host: if vpn.is_some(){"10.98.0.1".into()}else{"127.0.0.1".into()},
            port: listener.local_addr().unwrap().port(),
            private_key: None,
            password: Zeroizing::new("sample".into()),
            user: String::new(),
            pin: None,
            size: [1280, 800],
            fit_window: false,
            scale: 100,
            udp: false,
            playback: false,
            microphone: false,
            live_audio: false,
        },
        tunnel, vpn,
    );
    listener.set_nonblocking(true).unwrap();
    let limit = Instant::now() + Duration::from_secs(6);
    let s = loop {
        if let Ok((s, _)) = listener.accept() { break s; }
        session.poll();
        if let State::Ended(msg) = &session.state { panic!("VNC stopped before accept: {msg}"); }
        assert!(Instant::now() < limit);
        thread::sleep(Duration::from_millis(5));
    };
    s.set_nonblocking(false).unwrap();
    s.set_read_timeout(Some(Duration::from_secs(3))).unwrap();
    s.set_nodelay(true).unwrap();
    (session, s)
}

#[test]
fn ssh_tests_vnc_channel() {
    let Ok(port) = std::env::var("WINVELA_TEST_SSH_PORT") else { return };
    let dir = std::path::PathBuf::from(std::env::var_os("WINVELA_TEST_SSH_ROOT").unwrap());
    let login = super::super::Tunnel {
        port: port.parse().unwrap(), pin: std::env::var("WINVELA_TEST_SSH_FP").unwrap(),
        user: "vnc-unit".into(), private_key: None, password: Zeroizing::new("sample".into()),
    };
    let (mut session, mut peer) = pair_via(Some(login));
    assert!(dir.parent().unwrap().join("vnc-forwarded").is_file());
    ready(&mut peer, 8);
    session.state = session.rx.recv_timeout(Duration::from_secs(3)).unwrap();
    assert!(matches!(session.state, State::Active));
    peer.write_all(&[0, 0, 0, 1, 0, 0, 0, 0, 0, 2, 0, 1, 0, 0, 0, 0, 1, 2, 3, 0]).unwrap();
    session.send(&[Action::Mouse(0x800, 1, 0)]);
    expect(&mut peer, &[5, 0, 0, 1, 0, 0]);
    peer.write_all(&[4, 5, 6, 0]).unwrap();
    expect(&mut peer, &[3, 1, 0, 0, 0, 0, 0, 2, 0, 1]);
    assert_eq!(session.take().unwrap().1.pixels, [[1,2,3,255],[4,5,6,255]]);
    session.stop();
    ended(&mut session, "");
}
fn expect(s: &mut TcpStream, expected: &[u8]) {
    let mut got = vec![0; expected.len()];
    s.read_exact(&mut got).unwrap();
    assert_eq!(got, expected);
}
fn auth(s: &mut TcpStream, minor: u8) {
    let banner = format!("RFB 003.{minor:03}\n");
    s.write_all(banner.as_bytes()).unwrap();
    expect(s, banner.as_bytes());
    if minor == 3 {
        s.write_all(&2u32.to_be_bytes()).unwrap();
    } else {
        s.write_all(&[3, 1, 2, 19]).unwrap();
        expect(s, &[2]);
    }
    s.write_all(&(0u8..16).collect::<Vec<_>>()).unwrap();
    // Known response for the fixture, independently generated with LibreSSL.
    expect(
        s,
        &[
            243, 90, 247, 208, 132, 57, 93, 45, 98, 139, 80, 209, 169, 75, 85, 247,
        ],
    );
}
fn ready(s: &mut TcpStream, minor: u8) {
    auth(s, minor);
    s.write_all(&[0; 4]).unwrap();
    expect(s, &[1]);
    s.write_all(&[0, 2, 0, 1]).unwrap();
    s.write_all(&[0; 16]).unwrap();
    s.write_all(&[0, 0, 0, 2, b'P', b'C']).unwrap();
    expect(
        s,
        &[
            0, 0, 0, 0, 32, 24, 0, 1, 0, 255, 0, 255, 0, 255, 0, 8, 16, 0, 0, 0,
        ],
    );
    expect(
        s,
        &[
            2, 0, 0, 5, 0, 0, 0, 1, 0, 0, 0, 5, 0, 0, 0, 0, 255, 255, 255, 33, 255, 255, 255, 32,
        ],
    );
    expect(s, &[3, 0, 0, 0, 0, 0, 0, 2, 0, 1]);
}
fn ended(s: &mut Session, expected: &str) {
    for _ in 0..200 {
        s.poll();
        if let State::Ended(msg) = &s.state {
            assert_eq!(msg, expected);
            assert!(s
                .shared
                .io_wake
                .as_ref()
                .unwrap()
                .0
                .lock()
                .unwrap()
                .is_none());
            return;
        }
        thread::sleep(Duration::from_millis(10));
    }
    panic!("VNC worker did not exit");
}

#[test]
fn versions_frame_input_resize_and_cancel() {
    for minor in [3, 7, 8] {
        let (mut session, mut s) = pair();
        ready(&mut s, minor);
        // Request bytes may reach the peer just before the worker signals Active.
        session.state = session.rx.recv_timeout(Duration::from_secs(3)).unwrap();
        assert!(matches!(session.state, State::Active));
        // Bell and clipboard data are consumed without publishing to macOS.
        s.write_all(&[2, 3, 0, 0, 0, 0, 0, 0, 2, b'h', b'i'])
            .unwrap();
        // Deliver only half the Raw rectangle. Input must still be sent.
        s.write_all(&[0, 0, 0, 1, 0, 0, 0, 0, 0, 2, 0, 1, 0, 0, 0, 0, 1, 2, 3, 0])
            .unwrap();
        session.send(&[
            Action::Mouse(0x9000, 0, 0),
            Action::Mouse(0x800, 1, 0),
            Action::Mouse(0x1000, 1, 0),
            Action::Mouse(0x278, 1, 0),
            Action::Key(29, true, false),
            Action::Key(29, false, false),
            Action::Char(0x416),
            Action::Char(0xd83d),
            Action::Char(0xde00),
        ]);
        expect(
            &mut s,
            &[
                5, 1, 0, 0, 0, 0, 5, 1, 0, 1, 0, 0, 5, 0, 0, 1, 0, 0, 5, 8, 0, 1, 0, 0, 5, 0, 0, 1,
                0, 0,
            ],
        );
        expect(
            &mut s,
            &[4, 1, 0, 0, 0, 0, 255, 227, 4, 0, 0, 0, 0, 0, 255, 227],
        );
        expect(&mut s, &[4, 1, 0, 0, 1, 0, 4, 22, 4, 0, 0, 0, 1, 0, 4, 22]);
        expect(
            &mut s,
            &[4, 1, 0, 0, 1, 1, 246, 0, 4, 0, 0, 0, 1, 1, 246, 0],
        );
        s.write_all(&[4, 5, 6, 0]).unwrap();
        expect(&mut s, &[3, 1, 0, 0, 0, 0, 0, 2, 0, 1]);
        let (_, frame, size) = session.take().unwrap();
        assert_eq!(size, [2, 1]);
        assert_eq!(frame.pixels, [[1, 2, 3, 255], [4, 5, 6, 255]]);
        // DesktopSize requires a new full request.
        s.write_all(&[0, 0, 0, 1, 0, 0, 0, 0, 0, 3, 0, 1, 255, 255, 255, 33])
            .unwrap();
        expect(&mut s, &[3, 0, 0, 0, 0, 0, 0, 3, 0, 1]);
        // Hextile with colored subrectangle followed by CopyRect.
        s.write_all(&[
            0, 0, 0, 2, 0, 0, 0, 0, 0, 2, 0, 1, 0, 0, 0, 5, 26, 9, 8, 7, 0, 1, 6, 5, 4, 0, 16, 0,
            0, 2, 0, 0, 0, 1, 0, 1, 0, 0, 0, 1, 0, 1, 0, 0,
        ])
        .unwrap();
        expect(&mut s, &[3, 1, 0, 0, 0, 0, 0, 3, 0, 1]);
        let (_, frame, size) = session.take().unwrap();
        assert_eq!(size, [3, 1]);
        assert_eq!(
            frame.pixels,
            [[9, 8, 7, 255], [6, 5, 4, 255], [6, 5, 4, 255]]
        );
        session.stop();
        ended(&mut session, "");
    }
}
#[test]
fn no_anonymous_fallback_and_bad_auth() {
    assert!(validate_vnc_password("123456789").is_err());
    assert!(validate_vnc_password("пароль").is_err());
    let (mut session, mut s) = pair();
    s.write_all(b"RFB 003.008\n\x01\x01").unwrap();
    expect(&mut s, b"RFB 003.008\n");
    ended(&mut session, AUTH);
    assert_eq!(s.read(&mut [0]).unwrap(), 0);
    let (mut session, mut s) = pair();
    auth(&mut s, 8);
    s.write_all(&1u32.to_be_bytes()).unwrap();
    ended(&mut session, AUTH);
}
#[test]
fn cancel_during_handshake_and_reject_invalid_frames() {
    let (mut session, _s) = pair();
    session.stop();
    ended(&mut session, "");
    let (mut session, mut s) = pair();
    ready(&mut s, 8);
    s.write_all(&[0, 0, 0, 1, 0, 0, 0, 0, 255, 255, 255, 255, 0, 0, 0, 0])
        .unwrap();
    ended(&mut session, INVALID);
    assert!(session.take().is_none());
}
