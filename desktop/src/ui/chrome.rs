//! The window without the system's frame: Muse draws its own buttons
//! (minimise, full screen or window, close), lets the top strip move the
//! window and the edges resize it. F11 or a double click on the strip
//! switches between full screen and a window.

use egui::{Color32, CursorIcon, Id, Rect, ResizeDirection, Sense, Stroke, Vec2, ViewportCommand};

use super::widgets;
use super::App;

pub const STRIP: f32 = 40.0;

fn fullscreen(ctx: &egui::Context) -> bool {
    ctx.input(|i| i.viewport().fullscreen.unwrap_or(false))
}

fn maximized(ctx: &egui::Context) -> bool {
    ctx.input(|i| i.viewport().maximized.unwrap_or(false))
}

pub fn toggle_fullscreen(app: &mut App, ctx: &egui::Context) {
    let on = !fullscreen(ctx);
    app.settings.fullscreen = on;
    ctx.send_viewport_cmd(ViewportCommand::Fullscreen(on));
}

/// Before the panels: the strip and the edges sit under everything, so any
/// button on top of them still gets its clicks.
pub fn under(app: &mut App, ui: &mut egui::Ui) {
    let ctx = ui.ctx().clone();
    if ctx.input_mut(|i| i.consume_key(egui::Modifiers::NONE, egui::Key::F11)) {
        toggle_fullscreen(app, &ctx);
    }
    let screen = ctx.content_rect();
    let strip = Rect::from_min_max(screen.min, egui::pos2(screen.right(), screen.top() + STRIP));
    let r = ui.interact(strip, Id::new("window-strip"), Sense::click_and_drag());
    if r.double_clicked() {
        toggle_fullscreen(app, &ctx);
    } else if r.drag_started() && !fullscreen(&ctx) {
        ctx.send_viewport_cmd(ViewportCommand::StartDrag);
    }
    if fullscreen(&ctx) || maximized(&ctx) {
        return;
    }
    let e = 6.0;
    let edges = [
        (Rect::from_min_max(screen.min, egui::pos2(screen.left() + e, screen.bottom())), ResizeDirection::West, CursorIcon::ResizeHorizontal),
        (Rect::from_min_max(egui::pos2(screen.right() - e, screen.top()), screen.max), ResizeDirection::East, CursorIcon::ResizeHorizontal),
        (Rect::from_min_max(screen.min, egui::pos2(screen.right(), screen.top() + e)), ResizeDirection::North, CursorIcon::ResizeVertical),
        (Rect::from_min_max(egui::pos2(screen.left(), screen.bottom() - e), screen.max), ResizeDirection::South, CursorIcon::ResizeVertical),
        (Rect::from_min_size(screen.min, Vec2::splat(e * 2.0)), ResizeDirection::NorthWest, CursorIcon::ResizeNwSe),
        (Rect::from_min_size(egui::pos2(screen.right() - e * 2.0, screen.bottom() - e * 2.0), Vec2::splat(e * 2.0)), ResizeDirection::SouthEast, CursorIcon::ResizeNwSe),
        (Rect::from_min_size(egui::pos2(screen.right() - e * 2.0, screen.top()), Vec2::splat(e * 2.0)), ResizeDirection::NorthEast, CursorIcon::ResizeNeSw),
        (Rect::from_min_size(egui::pos2(screen.left(), screen.bottom() - e * 2.0), Vec2::splat(e * 2.0)), ResizeDirection::SouthWest, CursorIcon::ResizeNeSw),
    ];
    for (k, (rect, dir, icon)) in edges.into_iter().enumerate() {
        let r = ui.interact(rect, Id::new(("window-edge", k)), Sense::drag()).on_hover_cursor(icon);
        if r.drag_started() {
            ctx.send_viewport_cmd(ViewportCommand::BeginResize(dir));
        }
    }
}

/// The three buttons in the top right corner, above everything.
pub fn buttons(app: &mut App, ctx: &egui::Context) {
    let screen = ctx.content_rect();
    let full = fullscreen(ctx);
    egui::Area::new(Id::new("window-buttons"))
        .order(egui::Order::Foreground)
        .fixed_pos(egui::pos2(screen.right() - 124.0, screen.top() + 8.0))
        .show(ctx, |ui| {
            ui.horizontal(|ui| {
                ui.spacing_mut().item_spacing.x = 6.0;
                for k in 0..3 {
                    let (rect, resp) = ui.allocate_exact_size(Vec2::splat(32.0), Sense::click());
                    let h = ui.ctx().animate_bool_with_time(resp.id.with("h"), resp.hovered(), 0.15);
                    let s = widgets::press_scale(ui, &resp, 1.06, 0.88);
                    let p = ui.painter();
                    let c = rect.center();
                    let bg = if k == 2 { widgets::lerp_color(Color32::from_rgba_premultiplied(14, 14, 16, 200), Color32::from_rgb(232, 60, 60), h) } else { widgets::lerp_color(Color32::from_rgba_premultiplied(14, 14, 16, 200), Color32::from_gray(44), h) };
                    p.circle_filled(c, 15.0 * s, bg);
                    p.circle_stroke(c, 15.0 * s, Stroke::new(1.0, Color32::from_white_alpha(16 + (20.0 * h) as u8)));
                    let col = widgets::lerp_color(Color32::from_gray(170), Color32::WHITE, h);
                    let st = Stroke::new(1.5, col);
                    match k {
                        0 => {
                            p.line_segment([c + Vec2::new(-5.0, 0.0), c + Vec2::new(5.0, 0.0)], st);
                        }
                        1 => {
                            // Arrows out (to full screen) or in (to a window).
                            let d = if full { -1.0 } else { 1.0 };
                            for (sx, sy) in [(1.0, -1.0), (-1.0, 1.0)] {
                                let corner = c + Vec2::new(sx * 5.0, sy * 5.0);
                                let tip = if full { c + Vec2::new(sx * 1.5, sy * 1.5) } else { corner };
                                let a = tip - Vec2::new(sx * 4.0, 0.0) * d;
                                let b = tip - Vec2::new(0.0, sy * 4.0) * d;
                                p.line_segment([tip, a], st);
                                p.line_segment([tip, b], st);
                            }
                        }
                        _ => {
                            p.line_segment([c + Vec2::splat(-4.5), c + Vec2::splat(4.5)], st);
                            p.line_segment([c + Vec2::new(-4.5, 4.5), c + Vec2::new(4.5, -4.5)], st);
                        }
                    }
                    let tip = ["Свернуть", if full { "В окно (F11)" } else { "На весь экран (F11)" }, "Закрыть"][k];
                    let resp = resp.on_hover_text(tip).on_hover_cursor(CursorIcon::PointingHand);
                    if resp.clicked() {
                        match k {
                            0 => ctx.send_viewport_cmd(ViewportCommand::Minimized(true)),
                            1 => toggle_fullscreen(app, ctx),
                            _ => ctx.send_viewport_cmd(ViewportCommand::Close),
                        }
                    }
                }
            });
        });
}
