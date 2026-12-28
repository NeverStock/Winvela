use super::super::Action;
use std::io::{self, Write};

// The Mac front end uses PC scan codes for shortcuts and physical-key mode.
// RFB KeyEvent takes X11 keysyms. Normal typing arrives as UTF-16 instead.
fn keysym(scan: u16) -> Option<u32> {
    Some(match scan {
        1 => 0xff1b,
        2..=13 => b"1234567890-="[(scan - 2) as usize] as u32,
        14 => 0xff08,
        15 => 0xff09,
        16..=27 => b"qwertyuiop[]"[(scan - 16) as usize] as u32,
        28 => 0xff0d,
        29 => 0xffe3,
        30..=41 => b"asdfghjkl;'\x60"[(scan - 30) as usize] as u32,
        42 => 0xffe1,
        43 | 86 => 92,
        44..=53 => b"zxcvbnm,./"[(scan - 44) as usize] as u32,
        54 => 0xffe2,
        55 => 0xffaa,
        56 => 0xffe9,
        57 => 32,
        58 => 0xffe5,
        59..=68 => 0xffbe + (scan - 59) as u32,
        69 => 0xff7f,
        71..=73 => 0xffb7 + (scan - 71) as u32,
        74 => 0xffad,
        75..=77 => 0xffb4 + (scan - 75) as u32,
        78 => 0xffab,
        79..=81 => 0xffb1 + (scan - 79) as u32,
        82 => 0xffb0,
        83 => 0xffae,
        87 => 0xffc8,
        88 => 0xffc9,
        284 => 0xff8d,
        309 => 0xffaf,
        327 => 0xff50,
        328 => 0xff52,
        329 => 0xff55,
        331 => 0xff51,
        333 => 0xff53,
        335 => 0xff57,
        336 => 0xff54,
        337 => 0xff56,
        338 => 0xff63,
        339 => 0xffff,
        347 => 0xffeb,
        _ => return None,
    })
}

#[derive(Default)]
pub(super) struct Input {
    buttons: u8,
    high: Option<u16>,
}
fn key(buf: &mut Vec<u8>, sym: u32, down: bool) {
    buf.extend([4, down.into(), 0, 0]);
    buf.extend(sym.to_be_bytes());
}
impl Input {
    pub(super) fn send(&mut self, writer: &mut impl Write, events: Vec<Action>) -> io::Result<()> {
        let mut buf = Vec::new();
        for event in events {
            match event {
                Action::Focus => {}
                Action::Key(scan, down, _) => {
                    self.high = None;
                    if let Some(sym) = keysym(scan) {
                        key(&mut buf, sym, down);
                    }
                }
                Action::Char(unit) => {
                    let high = self.high.take();
                    let code = match unit {
                        0xd800..=0xdbff => {
                            self.high = Some(unit);
                            continue;
                        }
                        0xdc00..=0xdfff => {
                            let Some(h) = high else { continue };
                            0x10000 + ((h as u32 - 0xd800) << 10) + unit as u32 - 0xdc00
                        }
                        _ => unit as u32,
                    };
                    let sym = if code <= 255 { code } else { 0x01000000 | code };
                    key(&mut buf, sym, true);
                    key(&mut buf, sym, false);
                }
                Action::Mouse(flags, x, y) => {
                    let mut pointer = |mask| {
                        buf.extend([5, mask]);
                        buf.extend(x.to_be_bytes());
                        buf.extend(y.to_be_bytes());
                    };
                    let button = match flags & 0x7000 {
                        0x1000 => 1,
                        0x2000 => 4,
                        0x4000 => 2,
                        _ => 0,
                    };
                    if flags & 0x8000 != 0 {
                        self.buttons |= button;
                    } else {
                        self.buttons &= !button;
                    }
                    let wheel = match flags & 0x700 {
                        0x200 => 8,
                        0x300 => 16,
                        0x400 => 64,
                        0x500 => 32,
                        _ => 0,
                    };
                    if wheel != 0 {
                        pointer(self.buttons | wheel);
                    }
                    pointer(self.buttons);
                }
            }
        }
        writer.write_all(&buf)
    }
}
