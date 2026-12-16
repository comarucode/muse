#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uTime;
uniform float uScroll;
uniform float uYaw;    // turned by the finger
uniform float uPitch;
uniform vec2 uTouch;   // in the same coordinates as p
uniform float uPulse;  // seconds since a tap, negative when none
uniform float uPress;  // 0..1 while a finger rests

out vec4 fragColor;

mat2 rot(float a) { float c = cos(a), s = sin(a); return mat2(c, -s, s, c); }

float hash(vec2 p) {
  p = fract(p * vec2(443.897, 441.423));
  p += dot(p, p.yx + 19.19);
  return fract((p.x + p.y) * p.x);
}

// A white wire planet with two tilted rings, ray traced per pixel.
// Everything is pure white on black: depth comes from line weight, not grey.
void main() {
  vec2 frag = FlutterFragCoord().xy;
  // Scaled by the width: the rings span the whole screen.
  vec2 p = (frag - 0.5 * uSize) / (0.5 * uSize.x) * 0.94;
  float px = 3.0 / uSize.x;

  vec3 ro = vec3(0.0, 0.0, -4.0);
  vec3 rd = normalize(vec3(p * 0.5, 1.0));
  float spin = uTime * 0.32 + uScroll * 0.0035 + uYaw;

  // The finger: how near each pixel is to it, and the ring a tap sends out.
  float away = length(p - uTouch);
  float near = exp(-away * away * 9.0) * uPress;
  float shock = 0.0;
  float ripple = 0.0;
  if (uPulse >= 0.0 && uPulse < 1.3) {
    float life = 1.0 - uPulse / 1.3;
    float d = away - uPulse * 1.7;
    shock = exp(-d * d * 60.0) * life;
    // The ring thins as it dies instead of turning grey.
    ripple = 1.0 - smoothstep(0.004, 0.004 + px, abs(d) - 0.014 * life * life + 0.004);
    ripple *= step(0.02, life);
  }

  // Background dust drifting slowly: sparse white points.
  // Dust is drawn towards a resting finger.
  vec2 q0 = p + (p - uTouch) * near * 0.9;
  vec2 g = q0 * 14.0 + vec2(uTime * 0.15, uScroll * 0.002);
  vec2 id = floor(g);
  vec2 f = fract(g) - 0.5;
  float h = hash(id);
  float star = h > 0.965 ? 1.0 - smoothstep(0.02, 0.05 + 0.0, length(f - (vec2(hash(id + 3.1), hash(id + 7.7)) - 0.5) * 0.6)) : 0.0;
  float col = star * 0.9;

  // Sphere.
  float b = dot(ro, rd);
  float c = dot(ro, ro) - 1.0;
  float disc = b * b - c;
  float ts = 1e9;
  float sphere = 0.0;
  if (disc > 0.0) {
    ts = -b - sqrt(disc);
    vec3 n = normalize(ro + rd * ts);
    vec3 q = n;
    q.xz = rot(spin) * q.xz;
    q.yz = rot(0.42 + uPitch) * q.yz;
    float lambert = clamp(dot(n, normalize(vec3(-0.55, -0.6, -0.6))) * 0.5 + 0.5, 0.0, 1.0);
    float v = q.y * 8.5 + 1.25 * sin(q.x * 3.6 + uTime * 0.7) + 1.0 * sin(q.z * 3.0 - uTime * 0.45);
    // Lines swell under the finger and shudder as a ring passes.
    v += near * 2.6 * sin(away * 22.0 - uTime * 6.0) + shock * 1.8;
    float d = abs(fract(v) - 0.5);
    // Lines grow thick in the light and vanish in shadow.
    float hw = 0.5 * smoothstep(0.15, 0.95, lambert);
    float aa = 14.0 * px;
    float line = 1.0 - smoothstep(hw - aa, hw + aa, 0.5 - d);
    line = 1.0 - smoothstep(hw - aa, hw + aa, d) * 0.0;
    float on = smoothstep(0.5 - hw - aa, 0.5 - hw + aa, d);
    float edge = smoothstep(0.955, 0.985, 1.0 - dot(n, -rd));
    sphere = max(on * step(0.04, hw), edge);
    col = sphere;
  }

  // Rings: a tilted plane with fine concentric lines and a dashed track.
  vec3 N = normalize(vec3(0.0, 1.0, 0.0));
  N.yz = rot(1.05 + uPitch) * N.yz;
  N.xz = rot(uTime * 0.18 + 0.6 + uYaw * 0.5) * N.xz;
  float den = dot(rd, N);
  if (abs(den) > 1e-3) {
    float tr = -dot(ro, N) / den;
    if (tr > 0.0) {
      vec3 hp = ro + rd * tr;
      float r = length(hp);
      float ring = 0.0;
      float r1 = abs(r - 1.55);
      float r2 = abs(r - 1.7);
      float r3 = abs(r - 1.86);
      ring += 1.0 - smoothstep(px * 0.6, px * 1.8, r1);
      ring += 1.0 - smoothstep(px * 0.4, px * 1.4, r3);
      // Dashed middle track, orbiting.
      vec3 T = normalize(cross(N, vec3(0.0, 0.0, 1.0)));
      vec3 B = cross(N, T);
      float ang = atan(dot(hp, B), dot(hp, T)) + uTime * 0.5;
      float dash = smoothstep(0.35, 0.45, abs(fract(ang * 9.0 / 6.2832) - 0.5));
      ring += (1.0 - smoothstep(px * 0.5, px * 2.2, r2)) * dash;
      ring = clamp(ring, 0.0, 1.0);
      if (r > 1.4 && r < 2.0) {
        // In front of the planet the ring covers it, behind it is hidden.
        if (tr < ts) col = max(col * (1.0 - ring * 0.0), ring);
      }
    }
  }
  // The tap ring inverts whatever it crosses.
  col = abs(col - ripple);

  // Fade out towards the top and bottom, so there is never a straight cut.
  float y = frag.y / uSize.y;
  col *= smoothstep(0.0, 0.1, y) * smoothstep(1.0, 0.9, y);
  fragColor = vec4(vec3(col), disc > 0.0 ? 1.0 : col);
}
