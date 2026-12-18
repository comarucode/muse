//! Muse's look: a black background, white text, one accent (white by
//! default, as on the phone), the Onest font and Phosphor icons.

use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::Arc;

use egui::{Color32, CornerRadius, FontData, FontDefinitions, FontFamily, FontId, Stroke, TextStyle, Ui, Visuals};

pub const BG: Color32 = Color32::from_rgb(0, 0, 0);
pub const SIDE: Color32 = Color32::from_rgb(10, 10, 12);
pub const CARD: Color32 = Color32::from_rgb(22, 22, 26);
pub const HOVER: Color32 = Color32::from_rgb(24, 24, 28);
pub const HOVER2: Color32 = Color32::from_rgb(36, 36, 42);
pub const LINE: Color32 = Color32::from_rgb(34, 34, 40);
pub const TEXT: Color32 = Color32::from_rgb(245, 245, 247);
pub const DIM: Color32 = Color32::from_rgb(150, 150, 158);
pub const FAINT: Color32 = Color32::from_rgb(92, 92, 100);
pub const BAD: Color32 = Color32::from_rgb(255, 120, 110);

/// The phone's themes, by their accent.
pub const ACCENTS: [(&str, u32); 6] = [
    ("Muse", 0xFFFFFF),
    ("Полночь", 0x6EA8FF),
    ("Неон", 0xFF2BD6),
    ("Матрица", 0x3DFF6E),
    ("Сепия", 0xE0A85C),
    ("Закат", 0xFF6A3D),
];

static ACCENT: AtomicU32 = AtomicU32::new(0xFFFFFF);

pub fn set_accent(rgb: u32) {
    ACCENT.store(rgb, Ordering::Relaxed);
}

pub fn accent(_ui: &Ui) -> Color32 {
    accent_color()
}

pub fn accent_color() -> Color32 {
    let v = ACCENT.load(Ordering::Relaxed);
    Color32::from_rgb((v >> 16) as u8, (v >> 8) as u8, v as u8)
}

/// Black or white, whichever reads on [c].
pub fn on_accent(c: Color32) -> Color32 {
    let l = 0.299 * c.r() as f32 + 0.587 * c.g() as f32 + 0.114 * c.b() as f32;
    if l > 150.0 {
        Color32::BLACK
    } else {
        Color32::WHITE
    }
}

pub fn install(ctx: &egui::Context) {
    let mut fonts = FontDefinitions::default();
    fonts.font_data.insert("onest".into(), Arc::new(FontData::from_static(include_bytes!("../../assets/fonts/Onest.ttf"))));
    fonts.font_data.insert("ph".into(), Arc::new(FontData::from_static(include_bytes!("../../assets/fonts/Phosphor.ttf"))));
    fonts.font_data.insert("ph-fill".into(), Arc::new(FontData::from_static(include_bytes!("../../assets/fonts/Phosphor-Fill.ttf"))));
    fonts.families.entry(FontFamily::Proportional).or_default().insert(0, "onest".into());
    fonts.families.entry(FontFamily::Proportional).or_default().push("ph".into());
    // Titles come in every script and with odd symbols: the system's own fonts
    // fill in what Onest has no glyph for, read at start, never shipped.
    for (i, path) in system_fallbacks().into_iter().enumerate() {
        if let Ok(bytes) = std::fs::read(&path) {
            let name = format!("sys{i}");
            fonts.font_data.insert(name.clone(), Arc::new(FontData::from_owned(bytes)));
            fonts.families.entry(FontFamily::Proportional).or_default().push(name);
        }
    }
    fonts.families.insert(FontFamily::Name("ph".into()), vec!["ph".into()]);
    fonts.families.insert(FontFamily::Name("ph-fill".into()), vec!["ph-fill".into()]);
    ctx.set_fonts(fonts);

    ctx.global_style_mut(|style| {
        style.text_styles = [
            (TextStyle::Small, FontId::proportional(12.0)),
            (TextStyle::Body, FontId::proportional(14.0)),
            (TextStyle::Button, FontId::proportional(14.0)),
            (TextStyle::Heading, FontId::proportional(26.0)),
            (TextStyle::Monospace, FontId::monospace(13.0)),
        ]
        .into();
        style.spacing.item_spacing = egui::vec2(8.0, 6.0);
        style.spacing.button_padding = egui::vec2(12.0, 6.0);
        style.spacing.menu_margin = egui::Margin::same(8);
        style.spacing.interact_size.y = 30.0;
        style.spacing.scroll.bar_width = 8.0;
        style.spacing.scroll.floating = true;
        let mut v = Visuals::dark();
        v.panel_fill = BG;
        v.window_fill = Color32::from_rgb(18, 18, 21);
        v.window_stroke = Stroke::new(1.0, LINE);
        v.window_corner_radius = CornerRadius::same(14);
        v.menu_corner_radius = CornerRadius::same(12);
        v.extreme_bg_color = Color32::from_rgb(20, 20, 24);
        v.faint_bg_color = CARD;
        v.override_text_color = Some(TEXT);
        v.hyperlink_color = TEXT;
        v.selection.bg_fill = Color32::from_rgb(60, 60, 70);
        v.selection.stroke = Stroke::new(1.0, TEXT);
        for (w, fill) in [
            (&mut v.widgets.noninteractive, Color32::TRANSPARENT),
            (&mut v.widgets.inactive, CARD),
            (&mut v.widgets.hovered, HOVER2),
            (&mut v.widgets.active, Color32::from_rgb(48, 48, 56)),
            (&mut v.widgets.open, HOVER2),
        ] {
            w.bg_fill = fill;
            w.weak_bg_fill = fill;
            w.corner_radius = CornerRadius::same(8);
            w.bg_stroke = Stroke::NONE;
            w.fg_stroke = Stroke::new(1.0, TEXT);
        }
        v.widgets.noninteractive.bg_stroke = Stroke::new(1.0, LINE);
        v.widgets.noninteractive.fg_stroke = Stroke::new(1.0, DIM);
        v.handle_shape = egui::style::HandleShape::Circle;
        v.slider_trailing_fill = true;
        style.visuals = v;
        style.spacing.slider_rail_height = 4.0;
    });
}

fn system_fallbacks() -> Vec<std::path::PathBuf> {
    let names: &[&str] = if cfg!(windows) {
        &["seguisym.ttf", "seguiemj.ttf", "malgun.ttf", "YuGothM.ttc", "msyh.ttc", "Nirmala.ttf", "seguihis.ttf", "segoeui.ttf"]
    } else {
        &[
            "noto/NotoSansSymbols-Regular.ttf",
            "noto/NotoSansSymbols2-Regular.ttf",
            "opentype/noto/NotoSansCJK-Regular.ttc",
            "truetype/dejavu/DejaVuSans.ttf",
        ]
    };
    let base = if cfg!(windows) {
        std::path::PathBuf::from(std::env::var("WINDIR").unwrap_or_else(|_| "C:\\Windows".into())).join("Fonts")
    } else {
        std::path::PathBuf::from("/usr/share/fonts")
    };
    names.iter().map(|n| base.join(n)).filter(|p| p.exists()).collect()
}
