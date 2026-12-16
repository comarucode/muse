#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;     // backdrop size, set by the engine
uniform vec4 uRect;     // glass x, y, w, h in physical px
uniform float uRadius;
uniform float uBand;    // width of the curved edge
uniform float uStrength;
uniform float uBlur;    // frost radius in px
uniform sampler2D uTexture;

out vec4 fragColor;

vec2 toUv(vec2 p) {
  return clamp(p / uSize, vec2(0.0005), vec2(0.9995));
}

float hash(vec2 p) {
  return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

// Soft disc blur: golden-angle taps, rotated per pixel so the grain is fine.
vec4 frost(vec2 p) {
  float a0 = hash(p) * 6.2831853;
  vec4 acc = texture(uTexture, toUv(p));
  float total = 1.0;
  for (int i = 0; i < 12; i++) {
    float f = (float(i) + 0.5) / 12.0;
    float a = a0 + float(i) * 2.3999632;
    float w = exp(-2.2 * f);
    acc += texture(uTexture, toUv(p + sqrt(f) * uBlur * vec2(cos(a), sin(a)))) * w;
    total += w;
  }
  return acc / total;
}

float box(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + r;
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void main() {
  vec2 pos = FlutterFragCoord().xy;
  vec2 hs = uRect.zw * 0.5;
  vec2 p = pos - (uRect.xy + hs);
  float d = box(p, hs, uRadius);
  float t = clamp(1.0 + d / uBand, 0.0, 1.0);
  vec2 n = vec2(
      box(p + vec2(1.0, 0.0), hs, uRadius) - box(p - vec2(1.0, 0.0), hs, uRadius),
      box(p + vec2(0.0, 1.0), hs, uRadius) - box(p - vec2(0.0, 1.0), hs, uRadius));
  n /= max(length(n), 0.0001);

  // Lens: pixels near the rim sample from further inside.
  float bend = t * t * t;
  vec4 c = frost(pos - n * bend * uStrength);

  // Light catching the curved rim: strong from the top left, faint from the opposite side.
  // Kept to a thin line at the very edge: a wide glow reads as grey haze.
  float rim = smoothstep(0.8, 1.0, t);
  rim *= rim;
  float key = max(dot(n, normalize(vec2(-0.55, -0.83))), 0.0);
  float fill = max(dot(n, normalize(vec2(0.55, 0.83))), 0.0) * 0.4;
  c.rgb += (key + fill) * rim * 0.45;
  fragColor = c;
}
