//! Muse's look: a black background, white text, one accent (white by
//! default, as on the phone), the Onest font and Phosphor icons.

use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::Arc;

use egui::{Color32, CornerRadius, FontData, FontDefinitions, FontFamily, FontId, Stroke, TextStyle, Ui, Visuals};

pub const BG: Color32 = Color32::from_rgb(0, 0, 0);
pub const SIDE: Color32 = Color32::from_rgb(0, 0, 0);
pub const CARD: Color32 = Color32::from_rgb(17, 17, 19);
pub const HOVER: Color32 = Color32::from_rgb(16, 16, 18);
pub const HOVER2: Color32 = Color32::from_rgb(28, 28, 32);
pub const LINE: Color32 = Color32::from_rgb(28, 28, 32);
pub const TEXT: Color32 = Color32::from_rgb(255, 255, 255);
pub const DIM: Color32 = Color32::from_rgb(142, 142, 147);
pub const FAINT: Color32 = Color32::from_rgb(84, 84, 90);
/// The frosted glass of floating things: almost black, a little see-through.
pub const GLASS: Color32 = Color32::from_rgba_premultiplied(14, 14, 16, 232);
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

/// Onest in the weights the phone uses. The variable font draws every weight
/// as regular in egui, so each weight is its own static file.
pub const WEIGHTS: [u16; 5] = [400, 500, 600, 700, 800];

fn family(w: u16) -> FontFamily {
    if w <= 400 {
        FontFamily::Proportional
    } else {
        FontFamily::Name(format!("w{w}").into())
    }
}

/// Onest at a size and a weight (400, 500, 600, 700 or 800).
pub fn font(size: f32, weight: u16) -> FontId {
    let w = WEIGHTS.iter().copied().min_by_key(|x| (*x as i32 - weight as i32).abs()).unwrap_or(400);
    FontId::new(size, family(w))
}

/// Text laid out with letter spacing, as the phone's big titles are.
pub fn job(text: &str, font: FontId, color: Color32, spacing: f32) -> egui::text::LayoutJob {
    let mut j = egui::text::LayoutJob::default();
    j.append(text, 0.0, egui::TextFormat { font_id: font, color, extra_letter_spacing: spacing, ..Default::default() });
    j
}

pub fn install(ctx: &egui::Context) {
    let mut fonts = FontDefinitions::default();
    let files: [(u16, &'static [u8]); 5] = [
        (400, include_bytes!("../../assets/fonts/Onest-400.ttf")),
        (500, include_bytes!("../../assets/fonts/Onest-500.ttf")),
        (600, include_bytes!("../../assets/fonts/Onest-600.ttf")),
        (700, include_bytes!("../../assets/fonts/Onest-700.ttf")),
        (800, include_bytes!("../../assets/fonts/Onest-800.ttf")),
    ];
    for (w, bytes) in files {
        fonts.font_data.insert(format!("onest{w}"), Arc::new(FontData::from_static(bytes)));
    }
    fonts.font_data.insert("ph".into(), Arc::new(FontData::from_static(include_bytes!("../../assets/fonts/Phosphor.ttf"))));
    fonts.font_data.insert("ph-fill".into(), Arc::new(FontData::from_static(include_bytes!("../../assets/fonts/Phosphor-Fill.ttf"))));
    // Titles come in every script and with odd symbols: the system's own fonts
    // fill in what Onest has no glyph for, read at start, never shipped.
    let mut extra = vec!["ph".to_string()];
    for (i, path) in system_fallbacks().into_iter().enumerate() {
        if let Ok(bytes) = std::fs::read(&path) {
            let name = format!("sys{i}");
            fonts.font_data.insert(name.clone(), Arc::new(FontData::from_owned(bytes)));
            extra.push(name);
        }
    }
    for w in WEIGHTS {
        let mut list = vec![format!("onest{w}")];
        if w != 400 {
            list.push("onest400".into());
        }
        list.extend(extra.iter().cloned());
        if w == 400 {
            let prop = fonts.families.entry(FontFamily::Proportional).or_default();
            let rest: Vec<String> = prop.drain(..).collect();
            prop.extend(list);
            prop.extend(rest);
        } else {
            fonts.families.insert(family(w), list);
        }
    }
    fonts.families.insert(FontFamily::Name("ph".into()), vec!["ph".into()]);
    fonts.families.insert(FontFamily::Name("ph-fill".into()), vec!["ph-fill".into()]);
    ctx.set_fonts(fonts);

    ctx.global_style_mut(|style| {
        style.text_styles = [
            (TextStyle::Small, FontId::proportional(12.0)),
            (TextStyle::Body, FontId::proportional(14.5)),
            (TextStyle::Button, font(14.0, 500)),
            (TextStyle::Heading, font(26.0, 800)),
            (TextStyle::Monospace, FontId::monospace(13.0)),
        ]
        .into();
        style.spacing.item_spacing = egui::vec2(8.0, 6.0);
        style.spacing.button_padding = egui::vec2(12.0, 6.0);
        style.spacing.menu_margin = egui::Margin::same(8);
        style.spacing.interact_size.y = 30.0;
        style.spacing.scroll.bar_width = 8.0;
        style.spacing.scroll.floating = true;
        style.spacing.scroll.floating_width = 3.0;
        style.spacing.scroll.foreground_color = false;
        style.spacing.scroll.dormant_handle_opacity = 0.0;
        style.spacing.scroll.dormant_background_opacity = 0.0;
        style.spacing.scroll.active_background_opacity = 0.0;
        style.spacing.scroll.interact_background_opacity = 0.0;
        style.spacing.scroll.active_handle_opacity = 0.35;
        style.spacing.scroll.interact_handle_opacity = 0.7;
        let mut v = Visuals::dark();
        v.panel_fill = BG;
        v.window_fill = Color32::from_rgb(14, 14, 16);
        v.window_stroke = Stroke::new(1.0, LINE);
        v.window_corner_radius = CornerRadius::same(18);
        v.menu_corner_radius = CornerRadius::same(14);
        v.popup_shadow = egui::Shadow { offset: [0, 10], blur: 34, spread: 0, color: Color32::from_black_alpha(200) };
        v.extreme_bg_color = Color32::from_rgb(17, 17, 19);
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
            w.corner_radius = CornerRadius::same(10);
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
