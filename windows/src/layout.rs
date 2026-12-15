//! Where the windows of a group go. The same rules as `Layout.swift`, with y growing down as
//! it does on Windows.

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Rect {
    pub x: i32,
    pub y: i32,
    pub w: i32,
    pub h: i32,
}
impl Rect {
    pub fn new(x: i32, y: i32, w: i32, h: i32) -> Self {
        Self { x, y, w, h }
    }
    pub fn right(&self) -> i32 {
        self.x + self.w
    }
    pub fn bottom(&self) -> i32 {
        self.y + self.h
    }
}
pub type Size = (i32, i32);

/// A place in the layout: which column, and whether it is the top or bottom half of it.
#[derive(Clone, Copy, PartialEq)]
struct Zone {
    left: bool,
    half: Option<Half>,
}
#[derive(Clone, Copy, PartialEq)]
enum Half {
    Top,
    Bottom,
}

/// The main window first. Three windows get a half and two quarters, because thirds are
/// narrower than many apps allow.
fn zones(count: usize) -> Vec<Zone> {
    let z = |left, half| Zone { left, half };
    use Half::*;
    match count {
        2 => vec![z(true, None), z(false, None)],
        3 => vec![z(true, None), z(false, Some(Top)), z(false, Some(Bottom))],
        4 => vec![z(true, Some(Top)), z(false, Some(Top)), z(true, Some(Bottom)), z(false, Some(Bottom))],
        _ => vec![],
    }
}

/// Size of the first of two neighbours sharing `total`. `half` is the even split.
fn share(total: i32, half: i32, first: i32, second: i32) -> i32 {
    if first > half {
        first.min(total)
    } else if second > total - half {
        (total - second).max(first)
    } else {
        half
    }
}

/// Frames for a group of 2 to 4 windows when some refuse to get as small as their zone.
/// `needs` holds the smallest size each window is known to accept, or zero. A window that
/// needs more room gets it and its neighbours shrink. Without room for all, windows stay
/// against their own screen edge and overlap in the middle, never off screen.
pub fn fitted(needs: &[Size], area: Rect) -> Vec<Rect> {
    let zones = zones(needs.len());
    let need = |left: bool| zones.iter().zip(needs).filter(|(z, _)| z.left == left).map(|(_, n)| n.0).max().unwrap_or(0);
    let left_width = share(area.w, area.w / 2, need(true), need(false));
    zones
        .iter()
        .enumerate()
        .map(|(i, zone)| {
            let w = (if zone.left { left_width } else { area.w - left_width }).max(needs[i].0).min(area.w);
            let mut h = area.h;
            // A quarter shares its column with the other quarter on the same side.
            if let Some(j) = (0..zones.len()).find(|&j| j != i && zones[j].left == zone.left) {
                let bottom = share(area.h, area.h / 2, needs[i.max(j)].1, needs[i.min(j)].1);
                h = (if zone.half == Some(Half::Top) { area.h - bottom } else { bottom }).max(needs[i].1).min(area.h);
            }
            Rect {
                x: if zone.left { area.x } else { area.right() - w },
                y: if zone.half == Some(Half::Bottom) { area.bottom() - h } else { area.y },
                w,
                h,
            }
        })
        .collect()
}

/// Closes the gaps left by windows that came out smaller than asked. `targets` are the frames
/// asked for and `sizes` what each window took. The right column starts where the left one
/// ends and the lower window where the upper one ends.
pub fn snug(targets: &[Rect], sizes: &[Size], area: Rect) -> Vec<Rect> {
    let zones = zones(targets.len());
    let mut out = targets.to_vec();
    if zones.is_empty() || sizes.len() != targets.len() {
        return out;
    }
    let column = |left: bool| (0..zones.len()).filter(|&i| zones[i].left == left).collect::<Vec<_>>();
    let (left, right) = (column(true), column(false));
    let edge = left.iter().map(|&i| targets[i].x + targets[i].w.min(sizes[i].0)).max().unwrap_or(area.x + area.w / 2);
    // Real overlaps (no room for everyone) are left as they are.
    if !left.iter().any(|&l| right.iter().any(|&r| targets[l].right() > targets[r].x)) {
        for &i in &left {
            out[i].w = edge - out[i].x;
        }
        for &i in &right {
            (out[i].x, out[i].w) = (edge, area.right() - edge);
        }
    }
    for pair in [left, right] {
        let [top, bottom] = pair[..] else { continue };
        if targets[top].bottom() > targets[bottom].y {
            continue;
        }
        out[top].h = targets[top].h.min(sizes[top].1);
        let line = out[top].bottom();
        (out[bottom].y, out[bottom].h) = (line, targets[bottom].bottom() - line);
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    const LAP: Rect = Rect { x: 190, y: 0, w: 1322, h: 900 };
    const NONE: Size = (0, 0);

    #[test]
    fn even_layouts() {
        assert_eq!(fitted(&[NONE; 2], LAP), [Rect::new(190, 0, 661, 900), Rect::new(851, 0, 661, 900)]);
        assert_eq!(fitted(&[NONE; 3], LAP), [Rect::new(190, 0, 661, 900), Rect::new(851, 0, 661, 450), Rect::new(851, 450, 661, 450)]);
        let four = fitted(&[NONE; 4], LAP);
        assert_eq!(four[2], Rect::new(190, 450, 661, 450));
        assert_eq!(four[3], Rect::new(851, 450, 661, 450));
    }
    #[test]
    fn windows_that_need_more_room() {
        assert_eq!(fitted(&[(900, 0), NONE], LAP), [Rect::new(190, 0, 900, 900), Rect::new(1090, 0, 422, 900)]);
        assert_eq!(fitted(&[NONE, (900, 0)], LAP), [Rect::new(190, 0, 422, 900), Rect::new(612, 0, 900, 900)]);
        assert_eq!(fitted(&[(900, 0), (800, 0)], LAP), [Rect::new(190, 0, 900, 900), Rect::new(712, 0, 800, 900)]);
        let widths: Vec<i32> = fitted(&[NONE, (800, 0), NONE], LAP).iter().map(|r| r.w).collect();
        assert_eq!(widths, [522, 800, 800]);
        let heights: Vec<i32> = fitted(&[NONE, NONE, (0, 600), NONE], LAP).iter().map(|r| r.h).collect();
        assert_eq!(heights, [300, 450, 600, 450]);
    }
    #[test]
    fn never_off_screen() {
        for r in fitted(&[(5000, 5000), NONE], LAP) {
            assert!(r.x >= LAP.x && r.y >= LAP.y && r.right() <= LAP.right() && r.bottom() <= LAP.bottom());
        }
    }
    #[test]
    fn neighbours_touch() {
        let room = Rect::new(190, 30, 1322, 872);
        let pair = fitted(&[NONE; 2], room);
        assert_eq!(snug(&pair, &[(657, 872), (661, 872)], room), [Rect::new(190, 30, 657, 872), Rect::new(847, 30, 665, 872)]);
        assert_eq!(snug(&pair, &[(661, 872), (661, 872)], room), pair);
        let four = fitted(&[NONE; 4], room);
        let out = snug(&four, &[(657, 430), (661, 436), (661, 436), (661, 436)], room);
        assert_eq!(out[2], Rect::new(190, 460, 661, 442));
        // No room for both: they stay on their own edges.
        let tight = fitted(&[(800, 0), (700, 0)], room);
        assert_eq!(snug(&tight, &[(800, 872), (700, 872)], room)[1], tight[1]);
    }
}
