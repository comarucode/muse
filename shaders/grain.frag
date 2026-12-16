#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uSeed;

out vec4 fragColor;

float hash(vec2 p) {
  p = fract(p * vec2(443.897, 441.423));
  p += dot(p, p.yx + 19.19);
  return fract((p.x + p.y) * p.x);
}

// Film grain plus a soft vignette, drawn over generated artwork.
void main() {
  vec2 p = FlutterFragCoord().xy;
  float g = hash(p + uSeed * 17.0) - 0.5;
  float ga = abs(g) * 0.13;
  float gc = g > 0.0 ? 1.0 : 0.0;
  float v = smoothstep(0.5, 1.1, length(p / uSize - 0.5) * 1.55) * 0.2;
  float a = ga + v * (1.0 - ga);
  fragColor = vec4(vec3(gc * ga * (1.0 - v)), a);
}
