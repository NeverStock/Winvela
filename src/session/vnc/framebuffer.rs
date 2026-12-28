use super::{read, word, Ret, Shared, CLOSED, INVALID};
use std::io::{Read, Write};

#[derive(Clone, Copy)]
struct Rect {
    x: usize,
    y: usize,
    w: usize,
    h: usize,
}
impl Rect {
    fn check(self, w: usize, h: usize) -> Ret<()> {
        if self.w == 0 || self.h == 0 || self.x + self.w > w || self.y + self.h > h {
            return Err(INVALID.into());
        }
        Ok(())
    }
}

pub(super) struct Desktop {
    w: usize,
    h: usize,
    pixels: Vec<u8>,
}
impl Desktop {
    pub(super) fn new(w: usize, h: usize) -> Ret<Self> {
        if !(1..=8192).contains(&w) || !(1..=8192).contains(&h) || w * h > 16_777_216 {
            return Err(INVALID.into());
        }
        Ok(Self {
            w,
            h,
            pixels: vec![0; w * h * 4],
        })
    }
    pub(super) fn request(&self, stream: &mut impl Write, incremental: bool) -> Ret<()> {
        let [wh, wl] = (self.w as u16).to_be_bytes();
        let [hh, hl] = (self.h as u16).to_be_bytes();
        stream
            .write_all(&[3, incremental.into(), 0, 0, 0, 0, wh, wl, hh, hl])
            .map_err(|_| CLOSED.into())
    }
    fn raw(&mut self, r: &mut impl Read, rect: Rect) -> Ret<()> {
        for y in rect.y..rect.y + rect.h {
            let start = (y * self.w + rect.x) * 4;
            r.read_exact(&mut self.pixels[start..start + 4 * rect.w])
                .map_err(|_| CLOSED)?;
        }
        Ok(())
    }
    fn copy(&mut self, rect: Rect, x: usize, y: usize) -> Ret<()> {
        Rect { x, y, ..rect }.check(self.w, self.h)?;
        // Overlapping vertical copies must run away from the source.
        for i in 0..rect.h {
            let row = if y < rect.y { rect.h - i - 1 } else { i };
            let from = ((y + row) * self.w + x) * 4;
            let to = ((rect.y + row) * self.w + rect.x) * 4;
            self.pixels.copy_within(from..from + 4 * rect.w, to);
        }
        Ok(())
    }
    fn fill(&mut self, rect: Rect, color: [u8; 4]) {
        for row in rect.y..rect.y + rect.h {
            let start = (row * self.w + rect.x) * 4;
            for pixel in self.pixels[start..start + 4 * rect.w].chunks_exact_mut(4) {
                pixel.copy_from_slice(&color);
            }
        }
    }
    fn hextile(&mut self, r: &mut impl Read, rect: Rect) -> Ret<()> {
        let (mut bg, mut fg) = (None, None);
        for y in (rect.y..rect.y + rect.h).step_by(16) {
            for x in (rect.x..rect.x + rect.w).step_by(16) {
                let tile = Rect {
                    x,
                    y,
                    w: (rect.x + rect.w - x).min(16),
                    h: (rect.y + rect.h - y).min(16),
                };
                let [flags] = read(r)?;
                if flags & 1 != 0 {
                    self.raw(r, tile)?;
                    bg = None;
                    fg = None;
                    continue;
                }
                if flags & 2 != 0 {
                    bg = Some(read(r)?);
                }
                if flags & 4 != 0 {
                    fg = Some(read(r)?);
                }
                self.fill(tile, bg.ok_or(INVALID)?);
                if flags & 8 == 0 {
                    continue;
                }
                let [count] = read(r)?;
                let colored = flags & 16 != 0;
                if colored {
                    fg = None;
                }
                for _ in 0..count {
                    let color = if colored {
                        read(r)?
                    } else {
                        fg.ok_or(INVALID)?
                    };
                    let [xy, wh] = read(r)?;
                    let mut part = Rect {
                        x: (xy >> 4) as usize,
                        y: (xy & 15) as usize,
                        w: (wh >> 4) as usize + 1,
                        h: (wh & 15) as usize + 1,
                    };
                    part.check(tile.w, tile.h)?;
                    part.x += x;
                    part.y += y;
                    self.fill(part, color);
                }
            }
        }
        Ok(())
    }
    pub(super) fn update(&mut self, r: &mut impl Read, shared: &Shared) -> Ret<bool> {
        read::<1>(r)?;
        let count = word(r)?;
        let mut dirty = [self.w, self.h, 0, 0];
        let mut resized = false;
        for _ in 0..count {
            if shared.stop.load(std::sync::atomic::Ordering::Acquire) {
                return Err(CLOSED.into());
            }
            let rect = Rect {
                x: word(r)?,
                y: word(r)?,
                w: word(r)?,
                h: word(r)?,
            };
            let encoding = i32::from_be_bytes(read(r)?);
            if encoding == -224 {
                break;
            }
            if encoding == -223 {
                *self = Self::new(rect.w, rect.h)?;
                dirty = [self.w, self.h, 0, 0];
                resized = true;
                continue;
            }
            rect.check(self.w, self.h)?;
            match encoding {
                0 => self.raw(r, rect)?,
                1 => self.copy(rect, word(r)?, word(r)?)?,
                5 => self.hextile(r, rect)?,
                _ => return Err(INVALID.into()),
            }
            dirty = [
                dirty[0].min(rect.x),
                dirty[1].min(rect.y),
                dirty[2].max(rect.x + rect.w),
                dirty[3].max(rect.y + rect.h),
            ];
        }
        // Lock the Metal staging buffer only for the final copy. No network I/O under lock.
        if dirty[2] > 0 && !shared.publish(&self.pixels, [self.w, self.h], self.w * 4, dirty) {
            return Err(CLOSED.into());
        }
        Ok(resized)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn bounds_and_overlap() {
        assert!(Desktop::new(8192, 8192).is_err());
        assert!(Desktop::new(0, 1).is_err());
        let mut d = Desktop::new(1, 3).unwrap();
        let rect = Rect {
            x: 0,
            y: 1,
            w: 1,
            h: 2,
        };
        d.pixels
            .copy_from_slice(&[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]);
        assert!(d.copy(rect, 1, 0).is_err());
        d.copy(rect, 0, 0).unwrap();
        assert_eq!(&d.pixels[4..], &[1, 2, 3, 4, 5, 6, 7, 8]);
        assert!(d
            .hextile(&mut &[26, 1, 2, 3, 0, 1, 1, 2, 3, 0, 0, 0x10][..], rect)
            .is_err());
    }
}
