mod files;
pub(super) use files::quarantine;
mod progress;
use super::{Handle, Session, Shared};
use files::Transfer;
pub(crate) use files::FILES;
pub(crate) use progress::Progress;
use std::ffi::c_void;
use zeroize::Zeroizing;

const MAX_BYTES: usize = 32 * 1024 * 1024;
type Payload = (u32, Zeroizing<Vec<u8>>);
pub type Receive = unsafe extern "C" fn(*mut c_void, u32, *const u8, u32);

extern "C" {
    fn vk_clip_send(s: Handle, format: u32, request: i32) -> i32;
    fn vk_clip_reply(c: Handle, data: *const u8, len: u32) -> u32;
}

#[derive(Default)]
pub(super) struct Clipboard {
    active: bool,
    ready: bool,
    files: Transfer,
    can_files: bool,
    huge: bool,
    file_format: u32,
    expect_files: bool,
    serial: u32,
    revision: u64,
    local: Option<Payload>,
    incoming: Option<Payload>,
    remote_changed: bool,
    // Neither format-list ACKs nor data responses have IDs. Serialize each
    // stream and keep obsolete requests until their replies have drained.
    outgoing: Option<u32>,
    offer_in_flight: Option<u64>,
    request: Option<u32>,
    read_in_flight: Option<(u64, u32)>,
    accepted: Option<bool>,
}
impl Clipboard {
    fn invalidate(&mut self) {
        self.revision = self.revision.wrapping_add(1);
        self.files = Transfer::default();
        self.file_format = 0;
        self.expect_files = false;
        self.local = None;
        self.incoming = None;
        self.request = None;
        self.outgoing = None;
        self.accepted = None;
        self.remote_changed = false;
    }
    pub(super) fn select(&mut self, active: bool) {
        if self.active != active {
            let withdraw = self.local.is_some() || self.outgoing == Some(0);
            self.invalidate();
            self.active = active;
            if withdraw {
                self.outgoing = Some(0)
            }
        }
    }
    fn publish(&mut self, format: u32, data: &[u8]) {
        let withdraw = self.local.is_some() || self.outgoing == Some(0);
        self.invalidate();
        if self.active && valid(format, data.len()) {
            self.local = Some((format, Zeroizing::new(data.to_vec())));
            self.outgoing = Some(format);
        } else if withdraw {
            self.outgoing = Some(0);
        }
    }
    fn begin_copy(&mut self) {
        // Do not authorize an earlier offer waiting for the next UI tick.
        if self.remote_changed {
            self.file_format = 0;
        }
        self.expect_files = self.active && self.ready;
    }
    fn remote(&mut self, format: u32, files: u32) {
        if !self.active {
            return;
        }
        let requested = self.expect_files;
        self.invalidate();
        self.remote_changed = true;
        if files != 0 {
            if !requested {
                return;
            }
            if self.can_files {
                self.file_format = files;
            } else {
                self.files.status = -2;
            }
        } else if matches!(format, 8 | 13) {
            self.request = Some(format)
        } else {
            // A peer can clear the clipboard before publishing its new formats.
            self.expect_files = requested;
        }
    }
    // Capture the user's Copy gesture at announcement time. The descriptor
    // list of a large tree may arrive much later or after switching to Finder.
    // Any subsequent clipboard revision invalidates this authorization.
    fn begin_files(&mut self) -> bool {
        if !self.active || self.file_format == 0 {
            return false;
        }
        self.files.status = 1;
        self.request = Some(FILES);
        true
    }
    fn next(&mut self) -> Option<(u32, bool)> {
        if !self.ready {
            return None;
        }
        if self.offer_in_flight.is_none() {
            if let Some(f) = self.outgoing.take() {
                self.offer_in_flight = Some(self.revision);
                return Some((f, false));
            }
        }
        if self.read_in_flight.is_none() {
            if let Some(f) = self.request.take() {
                self.read_in_flight = Some((self.revision, f));
                return Some((if f == FILES { self.file_format } else { f }, true));
            }
        }
        None
    }
    fn ack(&mut self, ok: bool) {
        if self.offer_in_flight.take() == Some(self.revision) && self.local.is_some() {
            self.accepted = Some(ok);
            if !ok {
                if self.files.offer.take().is_some() {
                    self.files.status = -2;
                }
                self.local = None
            }
        }
    }
    fn receive(&mut self, data: &[u8]) {
        if let Some((rev, f)) = self.read_in_flight.take() {
            if rev == self.revision && self.active && (valid(f, data.len()) || f == FILES) {
                let mut bytes = Vec::new();
                if bytes.try_reserve_exact(data.len()).is_ok() {
                    bytes.extend_from_slice(data);
                }
                self.incoming = Some((f, Zeroizing::new(bytes)));
            }
        }
    }
    fn status(&self) -> i32 {
        if !self.ready {
            return 0;
        }
        if self.files.status == 102 {
            return 2;
        }
        match self.accepted {
            Some(false) => -1,
            Some(true) => 3,
            None if self.local.is_some() => 2,
            None => 1,
        }
    }
}
fn valid(format: u32, len: usize) -> bool {
    len <= MAX_BYTES
        && match format {
            13 => len >= 2 && len % 2 == 0,
            8 => len >= 40,
            _ => false,
        }
}

impl Shared {
    pub(super) unsafe fn pump_clip(&self, s: Handle) {
        self.pump_files(s);
        let next = self.clip.lock().unwrap().next();
        if let Some((f, read)) = next {
            if vk_clip_send(s, f, read.into()) == 0 {
                let mut clip = self.clip.lock().unwrap();
                if read {
                    clip.receive(&[])
                } else {
                    clip.ack(false)
                }
                drop(clip);
                self.gui.request_repaint();
            }
        }
    }
    fn clipboard_changed(&self) {
        self.wake(false);
        self.gui.request_repaint();
    }
}
impl Session {
    pub fn begin_copy(&self) {
        self.shared.clip.lock().unwrap().begin_copy();
    }
    pub fn publish(&self, format: u32, data: &[u8]) {
        if format == FILES {
            self.offer_files(data);
            return;
        }
        self.shared.clip.lock().unwrap().publish(format, data);
        self.shared.wake(false);
    }
    // Reading status in Settings must never select a remote desktop or drain a paste.
    pub fn clipboard_status(&self) -> i32 {
        self.shared.clip.lock().unwrap().status()
    }
    pub unsafe fn clipboard(&self, mode: i32, target: Handle, copy: Receive) -> i32 {
        let mut clip = self.shared.clip.lock().unwrap();
        // Background mode may finish the current file transfer only.
        let active = match mode {
            3 => clip.files.in_progress() || clip.files.status < 0,
            1 | 2 => true,
            _ => false,
        };
        if mode != 2 {
            clip.expect_files = false;
        }
        let changed = clip.active != active;
        clip.select(active);
        let status = if active { clip.status() } else { 0 };
        let updated = std::mem::take(&mut clip.remote_changed);
        let request_files = updated && mode == 2 && clip.begin_files();
        let mut incoming = clip.incoming.take();
        let mut download = None;
        if matches!(incoming, Some((FILES, _))) {
            let (_, data) = incoming.take().unwrap();
            if clip.files.status == 1 {
                download = Some((clip.revision, data));
            }
        }
        if let Some(paths) = clip.files.take_paths() {
            incoming = Some((FILES, Zeroizing::new(paths)));
        }
        drop(clip);
        if let Some((rev, data)) = download {
            self.download_files(rev, data)
        }
        if changed || request_files {
            self.shared.wake(false)
        }
        if let Some((f, bytes)) = incoming {
            copy(target, f, bytes.as_ptr(), bytes.len() as u32);
        } else if updated {
            copy(target, 0, std::ptr::null(), 0);
        }
        status
    }
}

#[no_mangle]
unsafe extern "C" fn vk_clip_ready(s: &Shared, ready: i32) {
    let mut clip = s.clip.lock().unwrap();
    let active = clip.active;
    *clip = Clipboard {
        active,
        ready: ready != 0,
        can_files: ready != 0 && clip.can_files,
        huge: ready != 0 && clip.huge,
        serial: clip.serial,
        revision: clip.revision.wrapping_add(1),
        outgoing: Some(0),
        ..Default::default()
    };
    drop(clip);
    s.clipboard_changed();
}
#[no_mangle]
unsafe extern "C" fn vk_clip_ack(s: &Shared, success: i32) {
    s.clip.lock().unwrap().ack(success != 0);
    s.clipboard_changed();
}
#[no_mangle]
unsafe extern "C" fn vk_clip_remote(s: &Shared, format: u32, files: u32) {
    s.clip.lock().unwrap().remote(format, files);
    s.clipboard_changed();
}
#[no_mangle]
unsafe extern "C" fn vk_clip_received(s: &Shared, ptr: *const u8, len: u32) {
    let mut clip = s.clip.lock().unwrap();
    let list = matches!(clip.read_in_flight, Some((rev,FILES)) if rev==clip.revision);
    let data = if ptr.is_null() || (!list && len as usize > MAX_BYTES) {
        &[]
    } else {
        std::slice::from_raw_parts(ptr, len as usize)
    };
    clip.receive(data);
    drop(clip);
    s.clipboard_changed();
}
#[no_mangle]
unsafe extern "C" fn vk_clip_serve(s: &Shared, c: Handle, format: u32) -> u32 {
    let clip = s.clip.lock().unwrap();
    if let Some((id, data)) = &clip.local {
        if clip.active && *id == format && clip.outgoing.is_none() {
            return vk_clip_reply(c, data.as_ptr(), data.len() as u32);
        }
    }
    vk_clip_reply(c, std::ptr::null(), 0)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn active() -> Clipboard {
        Clipboard {
            ready: true,
            active: true,
            ..Default::default()
        }
    }

    #[test]
    fn ignore_superseded_reply_and_skip_background() {
        let mut c = active();
        c.remote(13, 0);
        assert_eq!(c.next(), Some((13, true)));
        c.remote(8, 0);
        assert_eq!(c.next(), None);
        c.receive(&[65, 0, 0, 0]);
        assert!(c.incoming.is_none());
        assert_eq!(c.next(), Some((8, true)));
        c.select(false);
        c.remote(13, 0);
        c.select(true);
        c.receive(&[0; 40]);
        assert!(c.incoming.is_none());
        assert_eq!(c.next(), None);
    }

    #[test]
    fn ack_belongs_to_exact_offer_and_disabled_session_withdraws() {
        let mut c = active();
        c.outgoing = Some(0);
        c.select(false);
        c.select(true);
        assert_eq!(c.next(), Some((0, false)));
        c.publish(13, &[65, 0, 0, 0]);
        c.ack(true);
        assert_eq!(c.status(), 2);
        assert_eq!(c.next(), Some((13, false)));
        c.publish(13, &[66, 0, 0, 0]);
        c.ack(true);
        assert_eq!(c.status(), 2);
        assert_eq!(c.next(), Some((13, false)));
        c.ack(false);
        assert_eq!(c.status(), -1);
        assert!(c.local.is_none());
        c.publish(13, &[67, 0, 0, 0]);
        assert_eq!(c.next(), Some((13, false)));
        c.ack(true);
        assert_eq!(c.status(), 3);
        c.select(false);
        assert!(c.local.is_none());
        assert_eq!(c.next(), Some((0, false)));
    }

    #[test]
    fn file_copy_needs_a_fresh_offer_in_the_same_session() {
        let mut c = active();
        c.can_files = true;
        c.remote(13, 0xdc11);
        c.begin_copy();
        assert!(!c.begin_files());
        assert!(c.next().is_none());
        c.remote(0, 0);
        c.remote(13, 0xdc12);
        assert!(c.begin_files());
        assert_eq!(c.next(), Some((0xdc12, true)));

        // A second announcement, a focus change or a Mac-side copy
        // cannot inherit the earlier gesture.
        c.remote(13, 0xdc13);
        assert!(!c.begin_files());
        c.begin_copy();
        c.select(false);
        c.select(true);
        c.remote(13, 0xdc14);
        assert!(!c.begin_files());
        c.begin_copy();
        c.publish(13, &[65, 0, 0, 0]);
        c.remote(13, 0xdc15);
        assert!(!c.begin_files());
        c.begin_copy();
        c.remote(13, 0xdc16);
        c.begin_copy();
        assert!(!c.begin_files());
    }

    #[test]
    fn reject_invalid_clipboard_formats_and_sizes() {
        assert!(!valid(13, 3));
        assert!(!valid(8, 39));
        assert!(!valid(13, MAX_BYTES + 2));
        assert!(!valid(15, 500));
        let mut c = active();
        c.remote(13, 0);
        c.next();
        c.publish(0, &[]);
        c.receive(&[65, 0, 0, 0]);
        assert!(c.incoming.is_none());
    }
}
