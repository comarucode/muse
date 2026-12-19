//! The engraved planet of the phone app, ray traced by the same fragment
//! shader on the graphics card. It turns on its own, faster while Muse Wave
//! plays; a drag turns and tilts it, a click sends a ring out, and the dust
//! leans towards the mouse.

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};

use eframe::egui_glow;
use eframe::glow::{self, HasContext};
use egui::{Rect, Sense, Ui, Vec2};

pub const MODELS: [&str; 7] = ["Сатурн", "Луна", "Глобус", "Юпитер", "Атом", "Чёрная дыра", "Пыль"];

const FRAG: &str = include_str!("orb.frag");

/// Matches the 0.94 the shader scales p by.
const ZOOM: f32 = 0.94;

struct Gpu {
    program: glow::Program,
    vbo: glow::Buffer,
    vao: Option<glow::VertexArray>,
    u: Vec<(&'static str, Option<glow::UniformLocation>)>,
}

const UNIFORMS: [&str; 15] =
    ["uSize", "uOrigin", "uShift", "uScale", "uEdge", "uTint", "uAlpha", "uTime", "uScroll", "uYaw", "uPitch", "uTouch", "uPulse", "uPress", "uModel"];

/// The shader program, made the first time a planet is drawn.
#[derive(Clone, Default)]
pub struct Shared {
    gpu: Arc<Mutex<Option<Gpu>>>,
    failed: Arc<AtomicBool>,
}

impl Shared {
    pub fn failed(&self) -> bool {
        self.failed.load(Ordering::Relaxed)
    }
}

unsafe fn build(gl: &glow::Context) -> Result<Gpu, String> {
    let v = egui_glow::ShaderVersion::get(gl);
    let new = v.is_new_shader_interface();
    let decl = v.version_declaration();
    let prec = "#ifdef GL_ES\nprecision highp float;\nprecision highp int;\n#endif\n";
    let vs = format!("{decl}{prec}{} vec2 a_pos;\nvoid main() {{ gl_Position = vec4(a_pos, 0.0, 1.0); }}\n", if new { "in" } else { "attribute" });
    let fs = format!("{decl}{prec}{}{FRAG}", if new { "out vec4 fragColor;\n" } else { "#define fragColor gl_FragColor\n" });
    unsafe {
        let program = gl.create_program()?;
        let mut shaders = vec![];
        for (kind, text) in [(glow::VERTEX_SHADER, vs), (glow::FRAGMENT_SHADER, fs)] {
            let s = gl.create_shader(kind)?;
            gl.shader_source(s, &text);
            gl.compile_shader(s);
            if !gl.get_shader_compile_status(s) {
                return Err(gl.get_shader_info_log(s));
            }
            gl.attach_shader(program, s);
            shaders.push(s);
        }
        gl.bind_attrib_location(program, 0, "a_pos");
        gl.link_program(program);
        if !gl.get_program_link_status(program) {
            return Err(gl.get_program_info_log(program));
        }
        for s in shaders {
            gl.detach_shader(program, s);
            gl.delete_shader(s);
        }
        let vbo = gl.create_buffer()?;
        gl.bind_buffer(glow::ARRAY_BUFFER, Some(vbo));
        let quad: [f32; 8] = [-1.0, -1.0, 1.0, -1.0, -1.0, 1.0, 1.0, 1.0];
        let bytes: Vec<u8> = quad.iter().flat_map(|f| f.to_ne_bytes()).collect();
        gl.buffer_data_u8_slice(glow::ARRAY_BUFFER, &bytes, glow::STATIC_DRAW);
        let vao = gl.create_vertex_array().ok();
        if let Some(vao) = vao {
            gl.bind_vertex_array(Some(vao));
            gl.enable_vertex_attrib_array(0);
            gl.vertex_attrib_pointer_f32(0, 2, glow::FLOAT, false, 8, 0);
            gl.bind_vertex_array(None);
        }
        gl.bind_buffer(glow::ARRAY_BUFFER, None);
        let u = UNIFORMS.iter().map(|n| (*n, gl.get_uniform_location(program, n))).collect();
        Ok(Gpu { program, vbo, vao, u })
    }
}

/// What the mouse has done to a planet, and its own clock whose pace eases
/// instead of jumping.
#[derive(Clone)]
pub struct Motion {
    value: f64,
    speed: f64,
    last: Option<f64>,
    pub yaw: f32,
    pub pitch: f32,
    velocity: f32,
    press: f32,
    touch: Vec2,
    tapped: Option<f64>,
    tick: f32,
}

impl Default for Motion {
    fn default() -> Self {
        Motion { value: 0.0, speed: 1.0, last: None, yaw: 0.0, pitch: 0.0, velocity: 0.0, press: 0.0, touch: Vec2::ZERO, tapped: None, tick: 0.0 }
    }
}

pub struct Look {
    pub model: usize,
    /// Faster while the wave plays.
    pub lively: bool,
    pub tint: egui::Color32,
    pub alpha: f32,
    /// The size the scene is scaled by, in points; the canvas width when None.
    pub scale: Option<f32>,
    /// The planet's centre off the canvas centre, in points.
    pub shift: Vec2,
    /// The share of each side that fades out.
    pub edge: f32,
    pub interactive: bool,
    pub scroll: f32,
}

impl Default for Look {
    fn default() -> Self {
        Look { model: 0, lively: false, tint: egui::Color32::WHITE, alpha: 1.0, scale: None, shift: Vec2::ZERO, edge: 0.0, interactive: true, scroll: 0.0 }
    }
}

/// Draws a planet over [rect] and lets the mouse play with it.
pub fn show(ui: &mut Ui, shared: &Shared, m: &mut Motion, rect: Rect, look: Look) -> egui::Response {
    let resp = ui.interact(rect, ui.id().with(("planet", rect.min.x as i32, rect.min.y as i32)), if look.interactive { Sense::click_and_drag() } else { Sense::hover() });
    let now = ui.input(|i| i.time);
    let dt = m.last.map(|l| (now - l).clamp(0.0, 0.1)).unwrap_or(0.0);
    m.last = Some(now);
    let scale = look.scale.unwrap_or(rect.width()).max(1.0);
    let centre = rect.center() + look.shift;
    let point = |pos: egui::Pos2| (pos - centre) / (0.5 * scale) * ZOOM;
    let mut pressing = false;
    if look.interactive {
        if let Some(pos) = resp.hover_pos().or(resp.interact_pointer_pos()) {
            m.touch = point(pos);
        }
        if resp.dragged() {
            pressing = true;
            let d = resp.drag_delta();
            m.yaw -= d.x / 110.0;
            m.pitch = (m.pitch + d.y / 160.0).clamp(-1.1, 1.1);
            m.velocity = 0.0;
            m.tick += d.x.abs();
        }
        if resp.drag_stopped() {
            let v = ui.input(|i| i.pointer.velocity().x);
            m.velocity = -v / 110.0;
        }
        if resp.is_pointer_button_down_on() {
            pressing = true;
        }
        if resp.clicked() {
            if let Some(pos) = resp.interact_pointer_pos() {
                m.touch = point(pos);
            }
            m.tapped = Some(now);
        }
    }
    let hover = if resp.hovered() && look.interactive { 0.3 } else { 0.0 };
    let want = if pressing { 1.0 } else { hover };
    let target = if look.lively { 2.4 } else { 1.0 };
    m.speed += (target - m.speed) * (dt * 2.0).min(1.0);
    m.yaw += m.velocity * dt as f32;
    m.velocity *= (-dt as f32 * 1.5).exp();
    m.press += (want - m.press) * (dt as f32 * 9.0).min(1.0);
    if !pressing {
        m.pitch *= (-dt as f32 * 2.2).exp();
    }
    m.value += dt * m.speed;
    let pulse = m.tapped.map(|t| (now - t) as f32).unwrap_or(-1.0);
    if resp.hovered() && look.interactive {
        ui.ctx().set_cursor_icon(if pressing { egui::CursorIcon::Grabbing } else { egui::CursorIcon::Grab });
    }

    let ppp = ui.ctx().pixels_per_point();
    let tint = egui::Rgba::from(look.tint);
    let vals = Values {
        shift: [look.shift.x * ppp, look.shift.y * ppp],
        scale: scale * ppp,
        edge: look.edge,
        tint: [tint.r(), tint.g(), tint.b()],
        alpha: look.alpha,
        time: m.value as f32,
        scroll: look.scroll,
        yaw: m.yaw,
        pitch: m.pitch,
        touch: [m.touch.x, m.touch.y],
        pulse,
        press: m.press,
        model: look.model.min(MODELS.len() - 1) as f32,
    };
    let shared = shared.clone();
    let cb = egui_glow::CallbackFn::new(move |info, painter| {
        let gl = painter.gl();
        let mut g = shared.gpu.lock().unwrap();
        if g.is_none() && !shared.failed.load(Ordering::Relaxed) {
            match unsafe { build(gl) } {
                Ok(p) => *g = Some(p),
                Err(e) => {
                    eprintln!("planet shader: {e}");
                    shared.failed.store(true, Ordering::Relaxed);
                }
            }
        }
        let Some(gpu) = g.as_ref() else { return };
        let vp = info.viewport_in_pixels();
        let clip = info.clip_rect_in_pixels();
        unsafe { draw(gl, gpu, &vals, [vp.left_px as f32, vp.from_bottom_px as f32, vp.width_px as f32, vp.height_px as f32], [clip.left_px, clip.from_bottom_px, clip.width_px, clip.height_px]) };
    });
    ui.painter().add(egui::PaintCallback { rect, callback: Arc::new(cb) });
    ui.ctx().request_repaint();
    resp
}

#[derive(Clone, Copy)]
struct Values {
    shift: [f32; 2],
    scale: f32,
    edge: f32,
    tint: [f32; 3],
    alpha: f32,
    time: f32,
    scroll: f32,
    yaw: f32,
    pitch: f32,
    touch: [f32; 2],
    pulse: f32,
    press: f32,
    model: f32,
}

unsafe fn draw(gl: &glow::Context, gpu: &Gpu, v: &Values, vp: [f32; 4], clip: [i32; 4]) {
    let loc = |n: &str| gpu.u.iter().find(|(k, _)| *k == n).and_then(|(_, l)| l.as_ref());
    unsafe {
        gl.use_program(Some(gpu.program));
        gl.enable(glow::SCISSOR_TEST);
        gl.scissor(clip[0], clip[1], clip[2], clip[3]);
        gl.uniform_2_f32(loc("uSize"), vp[2], vp[3]);
        gl.uniform_2_f32(loc("uOrigin"), vp[0], vp[1]);
        gl.uniform_2_f32(loc("uShift"), v.shift[0], v.shift[1]);
        gl.uniform_1_f32(loc("uScale"), v.scale);
        gl.uniform_1_f32(loc("uEdge"), v.edge.max(0.0001));
        gl.uniform_3_f32(loc("uTint"), v.tint[0], v.tint[1], v.tint[2]);
        gl.uniform_1_f32(loc("uAlpha"), v.alpha);
        gl.uniform_1_f32(loc("uTime"), v.time);
        gl.uniform_1_f32(loc("uScroll"), v.scroll);
        gl.uniform_1_f32(loc("uYaw"), v.yaw);
        gl.uniform_1_f32(loc("uPitch"), v.pitch);
        gl.uniform_2_f32(loc("uTouch"), v.touch[0], v.touch[1]);
        gl.uniform_1_f32(loc("uPulse"), v.pulse);
        gl.uniform_1_f32(loc("uPress"), v.press);
        gl.uniform_1_f32(loc("uModel"), v.model);
        match gpu.vao {
            Some(vao) => gl.bind_vertex_array(Some(vao)),
            None => {
                gl.bind_buffer(glow::ARRAY_BUFFER, Some(gpu.vbo));
                gl.enable_vertex_attrib_array(0);
                gl.vertex_attrib_pointer_f32(0, 2, glow::FLOAT, false, 8, 0);
            }
        }
        gl.draw_arrays(glow::TRIANGLE_STRIP, 0, 4);
        if gpu.vao.is_some() {
            gl.bind_vertex_array(None);
        }
        gl.bind_buffer(glow::ARRAY_BUFFER, None);
    }
}
