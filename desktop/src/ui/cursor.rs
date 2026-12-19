//! Muse's own pointer: a dot that is exactly where the mouse is and a ring
//! that follows it softly. The ring grows over anything clickable, turns into
//! an orbit with a moon over the planet, a beam over text and arrows over the
//! edges. The system pointer is hidden while it is over the window.

use egui::{Color32, CursorIcon, Id, LayerId, Order, Pos2, Stroke, Vec2};

#[derive(Clone, Copy, PartialEq)]
enum Kind {
    Normal,
    Hand,
    Text,
    Planet,
    Grabbing,
    Vertical,
    Horizontal,
    Diagonal,
    AntiDiagonal,
}

pub struct Cursor {
    ring: Option<Pos2>,
    r: f32,
    fill: f32,
    beam: f32,
    orbit: f32,
    spin: f32,
    last: f64,
    down: f32,
}

impl Default for Cursor {
    fn default() -> Self {
        Cursor { ring: None, r: 14.0, fill: 0.0, beam: 0.0, orbit: 0.0, spin: 0.0, last: 0.0, down: 0.0 }
    }
}

fn kind_of(icon: CursorIcon) -> Kind {
    use CursorIcon as C;
    match icon {
        C::PointingHand | C::ContextMenu | C::Alias | C::Copy => Kind::Hand,
        C::Text | C::VerticalText => Kind::Text,
        C::Grab | C::Move | C::AllScroll => Kind::Planet,
        C::Grabbing => Kind::Grabbing,
        C::ResizeVertical | C::ResizeNorth | C::ResizeSouth | C::ResizeRow => Kind::Vertical,
        C::ResizeHorizontal | C::ResizeEast | C::ResizeWest | C::ResizeColumn => Kind::Horizontal,
        C::ResizeNwSe | C::ResizeNorthWest | C::ResizeSouthEast => Kind::Diagonal,
        C::ResizeNeSw | C::ResizeNorthEast | C::ResizeSouthWest => Kind::AntiDiagonal,
        _ => Kind::Normal,
    }
}

impl Cursor {
    /// Called last in the frame: reads the pointer the widgets asked for,
    /// hides the system one and draws ours on top of everything.
    pub fn draw(&mut self, ctx: &egui::Context) {
        let icon = ctx.output(|o| o.cursor_icon);
        let Some(p) = ctx.pointer_latest_pos().filter(|_| ctx.input(|i| i.pointer.has_pointer())) else {
            self.ring = None;
            return;
        };
        ctx.set_cursor_icon(CursorIcon::None);
        let kind = kind_of(icon);
        let now = ctx.input(|i| i.time);
        let dt = ((now - self.last) as f32).clamp(0.0, 0.05);
        self.last = now;
        let ease = |k: f32| 1.0 - (-dt * k).exp();
        let pressed = ctx.input(|i| i.pointer.any_down());
        self.down += ((if pressed { 1.0 } else { 0.0 }) - self.down) * ease(26.0);
        let want_r = match kind {
            Kind::Hand => 22.0,
            Kind::Planet => 26.0,
            Kind::Grabbing => 18.0,
            Kind::Text => 6.0,
            Kind::Normal => 13.0,
            _ => 15.0,
        } * (1.0 - 0.22 * self.down);
        self.r += (want_r - self.r) * ease(16.0);
        let want_fill = if kind == Kind::Hand { 1.0 } else { 0.0 };
        self.fill += (want_fill - self.fill) * ease(14.0);
        let want_beam = if kind == Kind::Text { 1.0 } else { 0.0 };
        self.beam += (want_beam - self.beam) * ease(20.0);
        let want_orbit = if matches!(kind, Kind::Planet | Kind::Grabbing) { 1.0 } else { 0.0 };
        self.orbit += (want_orbit - self.orbit) * ease(10.0);
        self.spin += dt * if kind == Kind::Grabbing { 7.0 } else { 2.2 };
        let ring = match self.ring {
            None => p,
            Some(r) => r + (p - r) * ease(24.0),
        };
        self.ring = Some(ring);

        let painter = ctx.layer_painter(LayerId::new(Order::Debug, Id::new("muse-cursor")));
        let shade = Color32::from_black_alpha(90);
        let white = Color32::WHITE;
        // The ring: a dashed orbit over the planet, a soft disc over buttons.
        let ring_alpha = 1.0 - self.beam;
        if ring_alpha > 0.02 {
            if self.fill > 0.01 {
                painter.circle_filled(ring, self.r, Color32::from_white_alpha((26.0 * self.fill * ring_alpha) as u8));
            }
            let solid = 1.0 - self.orbit;
            if solid > 0.01 {
                painter.circle_stroke(ring, self.r + 1.0, Stroke::new(1.0, shade.gamma_multiply(solid * ring_alpha)));
                painter.circle_stroke(ring, self.r, Stroke::new(1.4, white.gamma_multiply((0.75 + 0.25 * self.fill) * solid * ring_alpha)));
            }
            if self.orbit > 0.01 {
                let n = 14;
                for k in 0..n {
                    let a0 = self.spin * 0.5 + k as f32 / n as f32 * std::f32::consts::TAU;
                    let pts: Vec<Pos2> = (0..=4).map(|j| ring + Vec2::angled(a0 + j as f32 * 0.06) * self.r).collect();
                    painter.add(egui::Shape::line(pts, Stroke::new(1.5, white.gamma_multiply(self.orbit * ring_alpha))));
                }
                // A moon on the orbit.
                let m = ring + Vec2::angled(self.spin) * self.r;
                painter.circle_filled(m, 3.4, shade.gamma_multiply(self.orbit));
                painter.circle_filled(m, 2.6, white.gamma_multiply(self.orbit));
            }
        }
        // Arrows for resizing.
        let arrows = |dir: Vec2| {
            for s in [-1.0, 1.0] {
                let tip = p + dir * 11.0 * s;
                let side = Vec2::new(-dir.y, dir.x) * 4.0;
                let back = tip - dir * 5.0 * s;
                for (col, w) in [(shade, 3.2), (white, 1.6)] {
                    painter.line_segment([back + side, tip], Stroke::new(w, col));
                    painter.line_segment([back - side, tip], Stroke::new(w, col));
                }
            }
            painter.line_segment([p - dir * 10.0, p + dir * 10.0], Stroke::new(3.2, shade));
            painter.line_segment([p - dir * 10.0, p + dir * 10.0], Stroke::new(1.6, white));
        };
        match kind {
            Kind::Vertical => arrows(Vec2::Y),
            Kind::Horizontal => arrows(Vec2::X),
            Kind::Diagonal => arrows(Vec2::new(1.0, 1.0).normalized()),
            Kind::AntiDiagonal => arrows(Vec2::new(1.0, -1.0).normalized()),
            _ => {}
        }
        // The beam for text.
        if self.beam > 0.01 {
            let h = 9.0 * self.beam;
            for (col, w) in [(shade, 3.4), (white.gamma_multiply(self.beam), 1.6)] {
                painter.line_segment([p - Vec2::new(0.0, h), p + Vec2::new(0.0, h)], Stroke::new(w, col));
                painter.line_segment([p + Vec2::new(-3.5, -h), p + Vec2::new(3.5, -h)], Stroke::new(w, col));
                painter.line_segment([p + Vec2::new(-3.5, h), p + Vec2::new(3.5, h)], Stroke::new(w, col));
            }
        }
        // The dot, exactly at the pointer.
        let dot = (3.2 - 1.2 * self.fill - 3.2 * self.beam).max(0.0) * (1.0 + 0.4 * self.down);
        if dot > 0.1 && !matches!(kind, Kind::Vertical | Kind::Horizontal | Kind::Diagonal | Kind::AntiDiagonal) {
            painter.circle_filled(p, dot + 1.0, shade);
            painter.circle_filled(p, dot, white);
        }
        let moving = (ring - p).length() > 0.3 || (self.r - want_r).abs() > 0.2 || self.orbit > 0.01 || (self.beam - want_beam).abs() > 0.01 || (self.fill - want_fill).abs() > 0.01;
        if moving {
            ctx.request_repaint();
        }
    }
}
