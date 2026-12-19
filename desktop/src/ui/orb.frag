// Ported from shaders/orb.frag of the phone app: the same planets.
uniform vec2 uSize;     // the canvas in pixels
uniform vec2 uOrigin;   // its lower left corner in the window, pixels
uniform vec2 uShift;    // the planet's centre moved off the canvas centre
uniform float uScale;   // the length the scene is scaled by, pixels
uniform float uEdge;    // how much of each side fades out
uniform vec3 uTint;
uniform float uAlpha;
uniform float uTime;
uniform float uScroll;
uniform float uYaw;
uniform float uPitch;
uniform vec2 uTouch;
uniform float uPulse;
uniform float uPress;
uniform float uModel;

const float TAU = 6.2831853;

mat2 rot(float a) { float c = cos(a), s = sin(a); return mat2(c, -s, s, c); }

float hash(vec2 p) {
  p = fract(p * vec2(443.897, 441.423));
  p += dot(p, p.yx + 19.19);
  return fract((p.x + p.y) * p.x);
}

// Engraving: a family of lines along the value v. The lines grow thick in
// the light and vanish in shadow, so depth comes from weight, not grey.
float engrave(float v, float lambert, float aa) {
  float d = abs(fract(v) - 0.5);
  float hw = 0.5 * smoothstep(0.15, 0.95, lambert);
  float on = smoothstep(0.5 - hw - aa, 0.5 - hw + aa, d);
  return on * step(0.04, hw);
}

// A crisp line at distance d (same units as w and px).
float stroke(float d, float w, float px) {
  return 1.0 - smoothstep(w, w + px * 1.5, abs(d));
}

// Ray against a sphere of radius r at the origin; returns the distance or 1e9.
float sphereHit(vec3 ro, vec3 rd, float r) {
  float b = dot(ro, rd);
  float c = dot(ro, ro) - r * r;
  float disc = b * b - c;
  return disc > 0.0 ? -b - sqrt(disc) : 1e9;
}

// A ring plane: returns hit point (xyz) and ray distance (w), w < 0 when none.
vec4 planeHit(vec3 ro, vec3 rd, vec3 N) {
  float den = dot(rd, N);
  if (abs(den) < 1e-3) return vec4(0.0, 0.0, 0.0, -1.0);
  float t = -dot(ro, N) / den;
  return vec4(ro + rd * t, t);
}

// Angle of a point in a plane with normal N.
float planeAngle(vec3 hp, vec3 N) {
  vec3 T = normalize(cross(N, vec3(0.0, 0.0, 1.0)));
  vec3 B = cross(N, T);
  return atan(dot(hp, B), dot(hp, T));
}

void main() {
  vec2 frag = vec2(gl_FragCoord.x - uOrigin.x, uSize.y - (gl_FragCoord.y - uOrigin.y));
  // Scaled by the width: the rings span the whole screen.
  vec2 p = (frag - 0.5 * uSize - uShift) / (0.5 * uScale) * 0.94;
  float px = 3.0 / uScale;
  int model = int(uModel + 0.5);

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
  float star = h > 0.965 ? 1.0 - smoothstep(0.02, 0.05, length(f - (vec2(hash(id + 3.1), hash(id + 7.7)) - 0.5) * 0.6)) : 0.0;
  float col = star * 0.9;

  // The body.
  float R = model == 4 ? 0.52 : (model == 5 ? 0.62 : 1.0);
  float ts = sphereHit(ro, rd, R);
  bool body = ts < 1e8;
  float aa = 14.0 * px;
  vec3 light = normalize(vec3(-0.55, -0.6, -0.6));
  if (body) {
    vec3 n = normalize(ro + rd * ts);
    vec3 q = n;
    q.xz = rot(spin) * q.xz;
    q.yz = rot(0.42 + uPitch) * q.yz;
    float lambert = clamp(dot(n, light) * 0.5 + 0.5, 0.0, 1.0);
    float edge = smoothstep(0.955, 0.985, 1.0 - dot(n, -rd));
    float touch = near * 2.6 * sin(away * 22.0 - uTime * 6.0) + shock * 1.8;
    float s = 0.0;

    if (model == 0) {
      // Saturn: wavy latitude lines.
      float v = q.y * 8.5 + 1.25 * sin(q.x * 3.6 + uTime * 0.7) + 1.0 * sin(q.z * 3.0 - uTime * 0.45);
      s = engrave(v + touch, lambert, aa);
    } else if (model == 1) {
      // Moon: the same engraved lines, bent round craters like contours on
      // a relief map, and thinned over the dark seas.
      float h = 0.0;
      for (int i = 0; i < 22; i++) {
        float fi = float(i);
        float z = 1.0 - (fi + 0.5) / 11.0;
        float a = fi * 2.39996;
        float rr = sqrt(max(0.0, 1.0 - z * z));
        vec3 c = vec3(cos(a) * rr, z, sin(a) * rr);
        float r = 0.12 + 0.22 * hash(vec2(fi, 3.7));
        float ang = acos(clamp(dot(q, c), -1.0, 1.0));
        float x = ang / r;
        // A bowl with a raised rim, fading out past the rim.
        h += (x < 1.0 ? (x * x - 1.0) * 0.9 : 0.0) + exp(-pow((x - 1.0) * 5.0, 2.0)) * 1.1;
      }
      float sea = smoothstep(0.1, 0.5, sin(q.x * 2.3 + 1.0) * sin(q.y * 2.9 - 0.4) + 0.25 * sin(q.z * 5.0));
      float v = q.y * 15.0 + h * 1.6 + touch;
      s = engrave(v, lambert * (1.0 - 0.45 * sea), aa);
        } else if (model == 2) {
      // Globe: thin meridians and parallels, heavier in the light.
      float lat = q.y * 6.0 + touch * 0.3;
      float lon = atan(q.z, q.x) / TAU * 16.0 + touch * 0.3;
      float w = 0.03 + 0.08 * smoothstep(0.15, 1.0, lambert);
      float d1 = abs(fract(lat + 0.5) - 0.5);
      float d2 = abs(fract(lon + 0.5) - 0.5) * sqrt(max(0.05, 1.0 - q.y * q.y));
      float l1 = 1.0 - smoothstep(w * 0.5, w * 0.5 + aa * 0.6, d1);
      float l2 = 1.0 - smoothstep(w * 0.5, w * 0.5 + aa * 0.6, d2);
      s = max(l1, l2) * step(0.12, lambert);
        } else if (model == 3) {
      // Jupiter: turbulent bands and a great spot.
      float v = q.y * 12.0 + 0.55 * sin(q.x * 7.0 + q.y * 20.0 + uTime * 0.9)
              + 0.3 * sin(q.z * 11.0 - uTime * 0.6);
      vec3 spot = normalize(vec3(0.75, -0.35, 0.55));
      vec3 dq = q - spot;
      float sd = length(vec2(dq.x * 0.55 + dq.z * 0.55, dq.y * 1.4));
      float inSpot = 1.0 - smoothstep(0.18, 0.3, sd);
      v = mix(v, sd * 40.0 - uTime * 0.8, inSpot);
      s = engrave(v + touch, lambert, aa);
    } else if (model == 4) {
      // Atom core: concentric shells around the light.
      float v = acos(clamp(dot(n, light), -1.0, 1.0)) * 9.0 - uTime * 1.2;
      s = engrave(v + touch, lambert, aa);
    } else if (model == 5) {
      // Black hole: no surface at all, only the photon rim.
      s = 0.0;
      edge = smoothstep(0.93, 0.99, 1.0 - dot(n, -rd));
    } else {
      // Dust: a sphere built from points that grow in the light.
      float th = acos(clamp(q.y, -1.0, 1.0));
      float rows = 22.0;
      float row = floor(th / 3.14159 * rows);
      float rowC = (row + 0.5) / rows * 3.14159;
      float count = max(1.0, floor(sin(rowC) * rows * 2.0));
      float ph = atan(q.z, q.x) / TAU * count + row * 0.37;
      vec2 cell = vec2(fract(ph) - 0.5, th / 3.14159 * rows - row - 0.5);
      cell.x *= sin(rowC) * TAU * rows / (count * 3.14159);
      float r = 0.08 + 0.3 * smoothstep(0.1, 0.95, lambert) + near * 0.15 + shock * 0.2;
      s = 1.0 - smoothstep(r - 0.06, r + 0.02, length(cell));
      s *= step(0.12, lambert);
    }
    s = max(s, edge);
    col = model == 5 ? edge : s;
  }

  // Rings.
  float ring = 0.0;
  float ringT = 1e9;

  if (model == 0 || model == 3 || model == 6) {
    // A tilted plane with fine concentric lines and a dashed track.
    vec3 N = normalize(vec3(0.0, 1.0, 0.0));
    N.yz = rot(1.05 + uPitch) * N.yz;
    N.xz = rot(uTime * 0.18 + 0.6 + uYaw * 0.5) * N.xz;
    vec4 hp = planeHit(ro, rd, N);
    if (hp.w > 0.0) {
      float r = length(hp.xyz);
      float ang = planeAngle(hp.xyz, N) + uTime * 0.5;
      if (model == 0) {
        ring += stroke(r - 1.55, px * 0.6, px);
        ring += stroke(r - 1.86, px * 0.4, px);
        float dash = smoothstep(0.35, 0.45, abs(fract(ang * 9.0 / TAU) - 0.5));
        ring += stroke(r - 1.7, px * 0.5, px * 1.2) * dash;
        ring *= step(1.4, r) * step(r, 2.0);
      } else if (model == 3) {
        // A faint single ring, as Jupiter really has.
        float dash = smoothstep(0.2, 0.3, abs(fract(ang * 40.0 / TAU) - 0.5));
        ring += stroke(r - 1.45, px * 0.4, px) * dash;
      } else {
        // Dust ring: points on a few tracks.
        for (int k = 0; k < 4; k++) {
          float rr = 1.4 + float(k) * 0.14;
          float n = 60.0 + float(k) * 14.0;
          float a = (ang * (1.0 + float(k) * 0.12)) / TAU * n;
          vec2 cell = vec2((fract(a) - 0.5) * TAU * rr / n, r - rr);
          ring = max(ring, 1.0 - smoothstep(0.012, 0.02, length(cell)));
        }
      }
      ringT = hp.w;
    }
  }

  if (model == 1 || model == 2) {
    // One orbit with a small companion running along it.
    vec3 N = normalize(vec3(0.0, 1.0, 0.0));
    N.yz = rot(model == 1 ? 1.25 + uPitch : 0.9 + uPitch) * N.yz;
    N.xz = rot(0.4 + uYaw * 0.5) * N.xz;
    vec4 hp = planeHit(ro, rd, N);
    if (hp.w > 0.0) {
      float r = length(hp.xyz);
      float ang = planeAngle(hp.xyz, N);
      float rr = model == 1 ? 1.6 : 1.5;
      float dash = smoothstep(0.3, 0.42, abs(fract(ang * 30.0 / TAU) - 0.5));
      ring = stroke(r - rr, px * 0.4, px) * dash;
      float run = uTime * (model == 1 ? 0.35 : 0.6);
      vec2 at = vec2(cos(ang - run), sin(ang - run)) * r - vec2(rr, 0.0);
      ring = max(ring, 1.0 - smoothstep(0.05, 0.065, length(at)));
      ringT = hp.w;
    }
  }

  if (model == 4) {
    // Three orbits crossing, each with an electron.
    for (int k = 0; k < 3; k++) {
      float fk = float(k);
      vec3 N = normalize(vec3(0.0, 1.0, 0.0));
      N.yz = rot(1.2 + uPitch) * N.yz;
      N.xz = rot(fk * 2.0944 + uYaw * 0.5 + uTime * 0.1) * N.xz;
      vec4 hp = planeHit(ro, rd, N);
      if (hp.w > 0.0) {
        float r = length(hp.xyz);
        float ang = planeAngle(hp.xyz, N);
        float o = stroke(r - 1.3, px * 0.7, px * 1.2);
        float run = uTime * (1.1 + fk * 0.35) + fk * 2.0;
        vec2 at = vec2(cos(ang - run), sin(ang - run)) * r - vec2(1.3, 0.0);
        o = max(o, 1.0 - smoothstep(0.055, 0.07, length(at)));
        if (o > 0.0 && (hp.w < ts || !body)) {
          ring = max(ring, o);
          ringT = min(ringT, hp.w);
        }
      }
    }
  }

  if (model == 5) {
    // Accretion disk: many fine tracks spinning, bright near the hole.
    vec3 N = normalize(vec3(0.0, 1.0, 0.0));
    N.yz = rot(0.22 + uPitch * 0.5) * N.yz;
    N.xy = rot(0.12) * N.xy;
    N.xz = rot(uYaw * 0.5) * N.xz;
    vec4 hp = planeHit(ro, rd, N);
    if (hp.w > 0.0) {
      float r = length(hp.xyz);
      float ang = planeAngle(hp.xyz, N) + uTime * 1.4 / max(r, 0.5);
      float band = step(0.8, r) * step(r, 2.0);
      float tracks = abs(fract(r * 11.0) - 0.5);
      float w = mix(0.3, 0.46, smoothstep(0.8, 2.0, r));
      float dash = smoothstep(0.15, 0.3, abs(fract(ang * 7.0 / TAU + r * 3.0) - 0.5));
      ring = smoothstep(w, w + 0.04, tracks) * band * mix(1.0, dash, smoothstep(0.9, 1.6, r));
      ringT = hp.w;
    }
    // Light bent round the hole: thin rings hugging the shadow on screen.
    float pr = length(p);
    // The far side of the disk, lensed up and over the shadow: thin arcs
    // that crowd towards the photon ring.
    float halo = stroke(pr - 0.335, px * 0.7, px);
    float k = (pr - 0.345) / 0.26;
    float lens = 0.0;
    if (k > 0.0 && k < 1.0) {
      float u = sqrt(k) * 6.0;
      float d = abs(fract(u) - 0.5) / (3.0 / sqrt(k) / 0.26);
      lens = 1.0 - smoothstep(px * 0.35, px * 1.4, d);
      float up = smoothstep(0.15, -0.45, p.y / pr);
      lens *= up * (1.0 - k * 0.7);
    }
    col = max(col, clamp(halo + lens, 0.0, 1.0));
  }

  // In front of the body the ring covers it, behind it is hidden.
  if (ring > 0.0 && (ringT < ts || !body)) col = max(col, clamp(ring, 0.0, 1.0));

  // The tap ring inverts whatever it crosses.
  col = abs(col - ripple);

  // Fade out towards the top and bottom, so there is never a straight cut.
  float y = frag.y / uSize.y;
  float x = frag.x / uSize.x;
  float fade = smoothstep(0.0, 0.1, y) * smoothstep(1.0, 0.9, y) * smoothstep(0.0, uEdge, x) * smoothstep(1.0, 1.0 - uEdge, x);
  col *= fade;
  float a = body ? fade : col;
  fragColor = vec4(uTint * col, a) * uAlpha;
}
