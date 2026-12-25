// Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
// The backgrounds are rendered scenes: real light, shadow and haze, worked out per pixel on the graphics chip.
const SCENE_SHADER = `#version 300 es
precision highp float;
uniform vec2 size, offset; uniform vec3 k[5]; uniform float seed; uniform int scene, samples;
out vec4 result;
// Whole-number arithmetic, so every graphics chip draws the same picture from the same seed.
float hash(vec2 p) { uvec2 q = uvec2(ivec2(floor(p))) * uvec2(1597334673u, 3812015801u); uint n = (q.x ^ q.y ^ (uint(seed) * 2654435769u)) * 1597334673u; n ^= n >> 15; n *= 2246822519u; n ^= n >> 13; return float(n >> 8) / 16777216.; }
float noise(vec2 p) { vec2 i = floor(p), f = fract(p); f = f*f*f*(f*(f*6.-15.)+10.);
  return mix(mix(hash(i), hash(i+vec2(1,0)), f.x), mix(hash(i+vec2(0,1)), hash(i+vec2(1,1)), f.x), f.y); }
mat2 turn(float a) { return mat2(cos(a), sin(a), -sin(a), cos(a)); }
float fbm(vec2 p, int n) { float s = 0., a = .5; for (int i = 0; i < n; i++) { s += a * noise(p); p = turn(.6) * p * 2.03 + 7.1; a *= .5; } return s; }
float r1(float n) { return hash(vec2(n * 31., 977.)); }
vec3 lum(vec3 c) { return vec3(dot(c, vec3(.2126, .7152, .0722))); }

// ---- Silk: a cloth surface with deep folds
float cloth(vec2 p) {
  p = turn(-.62 + r1(1.) * .4) * p + r1(2.) * 20.; float s = 0., a = 1.;
  for (int i = 0; i < 4; i++) {
    float f = float(i); p.x += .5 * sin(p.y * .85 + f * 2.1 + r1(3.) * 6.); p.y += .22 * sin(p.x * .7 + f * 1.3);
    float w = sin(p.x * 1.7 + .5 * sin(p.y * .6 + f)); s += a * (1. - sqrt(w * w + .012 * float(i + 1))) * (.55 + .45 * sin(p.y * .5 + f * 2.7));
    p = turn(.16) * p * 1.62 + 1.7; a *= .46;
  }
  return s;
}
vec3 silk(vec2 uv) {
  vec2 p = uv * 1.05; float e = .004, h = cloth(p);
  vec3 n = normalize(vec3(-(cloth(p + vec2(e, 0)) - h) / e, -(cloth(p + vec2(0, e)) - h) / e, 1.25));
  vec3 l = normalize(vec3(-.6, .55, .6)), hv = normalize(l + vec3(0, 0, 1));
  float d = max(dot(n, l), 0.), rim = pow(1. - max(n.z, 0.), 3.), spec = pow(max(dot(n, hv), 0.), 38.), soft = pow(max(dot(n, hv), 0.), 7.);
  float open = smoothstep(-.1, 1.05, h), tone = smoothstep(-.1, 1., uv.x * .3 + uv.y * .35 + .45);
  vec3 base = mix(k[1], k[2], tone), c = mix(k[0] * .55, base, smoothstep(0., .8, d) * (.3 + .7 * open));
  c += base * soft * .5 + k[3] * spec * .42 + k[4] * rim * d * .5;
  float weave = sin((p.x * .8 + p.y) * 1100.) * sin((p.x - p.y * .8) * 1100.);
  return c * (1. + weave * .012);
}

// ---- Shared landscape helpers
vec3 sky(vec3 rd, vec3 sun, float glow) {
  float y = max(rd.y, 0.), s = max(dot(rd, sun), 0.);
  vec3 c = mix(k[1], k[0], pow(smoothstep(0., .5, y), .62));
  return c + k[4] * (pow(s, 6.) * .16 + pow(s, 60.) * .2) * glow;
}

// ---- Dunes
float sandShape(vec2 p) {
  p += vec2(r1(4.) * 60., r1(5.) * 60.);
  vec2 q = p + 1.6 * vec2(noise(p * .22), noise(p * .22 + 9.));
  float a = q.x * .42 + q.y * .24 + noise(p * .13) * 3.2, f = fract(a), i = floor(a);
  float s = f < .72 ? smoothstep(0., 1., f / .72) : 1. - smoothstep(0., 1., (f - .72) / .28);
  s = mix(s, pow(s, 1.4), .6);
  return s * (.55 + .8 * noise(p * .17 + 3.)) + noise(p * .11 + 21.) * 1.5;
}
float sandFine(vec2 p) {
  vec2 q = p + .35 * vec2(noise(p * 1.7), noise(p * 1.7 + 5.));
  return .0035 * sin(q.x * 58. + q.y * 21. + noise(p * 2.6) * 7.) + .002 * noise(p * 60.);
}
vec3 dunes(vec2 uv) {
  vec3 ro = vec3(0, 3.35, 0), rd = normalize(vec3(uv.x, uv.y * .98 - .2, 1.55)), sun = normalize(vec3(-.86, .27, .42));
  float t = .5, low = .5; bool hit = false;
  for (int i = 0; i < 190; i++) { vec3 p = ro + rd * t; float d = p.y - sandShape(p.xz); if (d < .0012 * t) { hit = true; break; } t += d * .36; if (t > 70.) break; }
  vec3 air = sky(rd, sun, 1.);
  float disc = smoothstep(.99925, .9995, dot(rd, normalize(vec3(-.36, .235, 1.)))); air = mix(air, k[4], disc);
  if (!hit) return air;
  vec3 p = ro + rd * t; float e = .004 + .0012 * t;
  float detail = exp(-t * .11);
  #define SAND(q) (sandShape(q) + sandFine(q) * detail)
  float h = SAND(p.xz); vec3 n = normalize(vec3(h - SAND(p.xz + vec2(e, 0)), e, h - SAND(p.xz + vec2(0, e))));
  float shade = 1., s = .06; for (int i = 0; i < 42; i++) { vec3 q = p + sun * s; float d = q.y - sandShape(q.xz); shade = min(shade, 9. * d / s); if (shade < .01) break; s += clamp(d * .7, .03, .5); }
  shade = smoothstep(0., 1., clamp(shade, 0., 1.));
  float d = max(dot(n, sun), 0.), up = .5 + .5 * n.y, graze = pow(1. - max(dot(n, -rd), 0.), 4.);
  vec3 c = k[3] * (.5 + .55 * up) + (k[2] * 1.35 * smoothstep(0., .72, d) + k[4] * .14 * pow(d, 3.)) * shade + k[1] * graze * .16;
  c *= .97 + .06 * hash(floor(p.xz * 420.));
  return mix(c, air, 1. - exp(-pow(t * .031, 1.55)));
}

// ---- Sea: open water under a low sun
float wave(vec2 p, int n) {
  float s = 0., a = .5, f = .42; mat2 m = turn(1.17);
  vec2 q = p + r1(8.) * 50.;
  for (int i = 0; i < n; i++) { vec2 w = q * f + float(i) * 1.7; w += noise(w) * 1.3; vec2 v = 1. - abs(sin(w)); s += a * pow(1. - pow(v.x * v.y, .62), 3.2); q = m * q; a *= .36; f *= 1.92; }
  return s;
}
vec3 sea(vec2 uv) {
  vec3 ro = vec3(0, 1.7, 0), rd = normalize(vec3(uv.x, uv.y * .98 - .03, 1.6)), sun = normalize(vec3(.16, .115, 1.));
  vec3 air = sky(rd, sun, 1.5) ; float cloud = fbm(rd.xz / (rd.y + .13) * vec2(.55, 1.3) + 3., 6);
  air = mix(air, mix(k[1], k[4], .45), smoothstep(.5, .85, cloud) * smoothstep(0., .1, rd.y) * .45);
  air = mix(air, k[4] * 1.04, smoothstep(.99935, .99955, dot(rd, sun)));
  if (rd.y > -.002) return air;
  float t = (ro.y - .3) / -rd.y; for (int i = 0; i < 24; i++) { vec3 p = ro + rd * t; t += (p.y - wave(p.xz, 4) * .42) * .7; }
  vec3 p = ro + rd * t; float e = .0022 * t + .002; float h = wave(p.xz, 7) * .42;
  vec3 n = normalize(vec3(h - wave(p.xz + vec2(e, 0), 7) * .42, e, h - wave(p.xz + vec2(0, e), 7) * .42));
  n = normalize(mix(n, vec3(0, 1, 0), smoothstep(3., 60., t) * .75));
  float fresnel = .03 + .97 * pow(1. - max(dot(n, -rd), 0.), 5.); fresnel = min(fresnel, .78);
  vec3 r = reflect(rd, n); r.y = abs(r.y); vec3 deep = mix(k[3], k[2], smoothstep(.05, .5, h) * .55);
  vec3 c = mix(deep, sky(r, sun, 1.5), fresnel); c += k[4] * pow(max(dot(r, sun), 0.), 190.) * 1.15;
  return mix(c, sky(vec3(rd.x, .0, rd.z), sun, 1.5), 1. - exp(-pow(t * .012, 1.6)));
}

// ---- Strata: thick curved sheets stacked in soft light
vec3 strata(vec2 uv) {
  vec3 c = mix(k[0], k[1], smoothstep(-.8, .9, uv.y)); float tilt = -.42 + r1(9.) * .3; vec2 p = turn(tilt) * uv;
  for (int i = 0; i < 9; i++) {
    float f = float(i), x = p.x + r1(f + 12.) * .8;
    float edge = .78 - f * .215 + .17 * sin(x * (1.25 + .1 * f) + f * .75 + r1(10.) * 6.) + .06 * sin(x * 2.7 + f * 1.4);
    float slope = .17 * (1.25 + .1 * f) * cos(x * (1.25 + .1 * f) + f * .75 + r1(10.) * 6.), d = (edge - p.y) / sqrt(1. + slope * slope);
    c *= 1. - .62 * exp(-max(-d, 0.) * 9.) * step(d, 0.) - .2 * exp(-max(-d, 0.) * 34.) * step(d, 0.);
    float t = f / 8.; vec3 m = t < .33 ? mix(k[1], k[2], t * 3.) : t < .7 ? mix(k[2], k[3], (t - .33) * 2.7) : mix(k[3], mix(k[3], k[2], .55), (t - .7) * 3.3);
    float curve = exp(-max(d, 0.) * 5.5), light = .5 + .5 * dot(normalize(vec2(-slope, 1.)), normalize(vec2(-.5, .85)));
    m = mix(m * .8, m * 1.05 + k[4] * .17, curve * light); m += k[4] * exp(-pow((d - .006) * 230., 2.)) * .42 * light;
    m *= .985 + .03 * noise(gl_FragCoord.xy * .7);
    c = mix(c, m, smoothstep(-.0012, .0012, d));
  }
  return c;
}

// ---- Clouds: a lit sea of cloud seen from above
float puff(vec3 p) {
  float z = floor(p.z), f = fract(p.z); f = f*f*(3.-2.*f);
  return mix(noise(p.xy + z * vec2(37., 17.)), noise(p.xy + (z + 1.) * vec2(37., 17.)), f);
}
float vapor(vec3 p, int n) {
  float top = 1.05 + 1.5 * pow(noise(p.xz * .21 + 5.), 1.7) + .5 * noise(p.xz * .6 + 9.);
  float s = 0., a = .5; vec3 q = p * 1.05;
  for (int i = 0; i < n; i++) { s += a * puff(q); q = q * 2.17 + vec3(3.1, 1.7, 5.3); a *= .5; }
  return clamp((s - .47) * 3.1 + (top - p.y) * 1.5, 0., 1.) * smoothstep(3.6, 2.6, p.y);
}
vec3 clouds(vec2 uv) {
  vec3 ro = vec3(0, 3.75, 0), rd = normalize(vec3(uv.x, uv.y * .98 - .1, 1.45)), sun = normalize(vec3(-.3, .19, 1.));
  vec3 air = sky(rd, sun, .8); air = mix(air, k[4] * 1.05, smoothstep(.9991, .9994, dot(rd, sun)));
  float t = rd.y < 0. ? max((3.4 - ro.y) / rd.y, 0.) : 60.; vec3 c = vec3(0); float clear = 1.;
  if (rd.y < 0.) {
    t += hash(gl_FragCoord.xy + offset) * .07;
    for (int i = 0; i < 110; i++) {
      vec3 p = ro + rd * t; if (clear < .02 || t > 46. || p.y < -.4) break;
      float d = vapor(p, 5), hop = .045 + .019 * t;
      if (d > .01) {
        float shade = 0.; for (int j = 1; j <= 4; j++) shade += vapor(p + sun * float(j * j) * .11, 3) * float(j) * .11;
        float lit = exp(-shade * 5.2), rim = pow(max(dot(rd, sun), 0.), 5.);
        vec3 m = mix(mix(k[3], k[2], smoothstep(.2, 2.4, p.y)), k[4], lit * .66) + k[4] * lit * rim * .35;
        m = mix(m, sky(normalize(vec3(rd.x, .02, rd.z)), sun, .8), 1. - exp(-pow(t * .042, 1.8)));
        float a = 1. - exp(-d * hop * 9.); c += m * a * clear; clear *= 1. - a;
      }
      t += hop * (d > .01 ? 1. : 1.5) * (.55 + .9 * hash(gl_FragCoord.xy + offset + float(i) * 13.));
    }
  }
  return c + sky(normalize(vec3(rd.x, max(rd.y, .0), rd.z)), sun, .8) * clear * step(rd.y, 0.) + air * step(0., rd.y) * clear;
}

// ---- Rain: city lights through a wet window
vec3 street(vec2 p, float soft) {
  vec3 c = mix(k[1] * .5, k[0], smoothstep(-.6, .7, p.y));
  for (int i = 0; i < 46; i++) {
    float f = float(i), big = .045 + .085 * r1(f + 41.); vec2 at = vec2((r1(f + 101.) - .5) * 2.6, -.42 + .62 * pow(r1(f + 161.), 1.5));
    float d = length(p - at), disc = smoothstep(big + soft * .05, big - .012 - soft * .05, d), edge = .72 + .28 * smoothstep(big * .55, big, d);
    vec3 tint = r1(f + 221.) < .5 ? k[4] : r1(f + 281.) < .55 ? k[2] : k[3];
    c += tint * disc * edge * (.12 + .5 * pow(r1(f + 341.), 2.));
  }
  return c;
}
// Returns the slope of the water surface in xy and how much water there is in z.
vec3 drops(vec2 uv, float cells, float chance, float salt) {
  vec2 g = uv * cells, id = floor(g), f = fract(g) - .5; vec2 h = vec2(hash(id + salt), hash(id + salt + 51.));
  if (hash(id + salt + 97.) > chance) return vec3(0);
  float r = .14 + .24 * hash(id + salt + 133.); vec2 d = f - (h - .5) * .45; d.x += .05 * sin(d.y * 9. + h.x * 20.); d.y *= .86 + .2 * h.y;
  float l = length(d) / r; return l < 1. ? vec3(d / r * (.35 + l), smoothstep(1., .82, l)) : vec3(0);
}
vec3 trails(vec2 uv, float cells) {
  vec2 g = vec2(uv.x * cells, uv.y * 1.35), id = floor(g); float gone = hash(vec2(id.x, 7.)); g.y += gone * 5.; float row = floor(g.y);
  if (hash(vec2(id.x, row + 19.)) > .3) return vec3(0);
  vec2 f = vec2(fract(g.x) - .5, fract(g.y)); float x = f.x - .2 * sin(uv.y * 8. + gone * 30.) - .07 * sin(uv.y * 23.), head = .16 + .1 * gone;
  float wide = .1 * smoothstep(1., .15, f.y) + .02; vec2 d = vec2(x / wide, 0.);
  float path = smoothstep(1., .6, abs(d.x)) * smoothstep(head, head + .05, f.y) * smoothstep(1., .8, f.y);
  vec2 q = vec2(x / .2, (f.y - head) * cells / 1.35 / .24); float l = length(q);
  return l < 1. ? vec3(q * (.35 + l), smoothstep(1., .85, l)) : vec3(d.x * .5, 0., 1.) * path * .55;
}
vec3 rain(vec2 uv) {
  vec3 a = trails(uv + 3., 9.), b = drops(uv + 5., 15., .5, 3.), c = drops(uv + 9., 34., .55, 11.), d = drops(uv + 2., 72., .5, 23.);
  vec3 w = a.z > .01 ? a : b.z > .01 ? b : c.z > .01 ? c : d;
  vec3 far = street(uv, 1.), fog = mix(far, vec3(dot(far, vec3(.33))) * .8 + k[1] * .1, .3);
  vec3 near = street(vec2(uv.x, uv.y + .06) - w.xy * vec2(.5, .62), .2) * 1.15;
  near += k[4] * pow(max(0., 1. - length(w.xy - vec2(-.4, .55)) * 2.6), 2.) * .7; near *= 1. - .4 * smoothstep(.55, 1.3, length(w.xy));
  return mix(fog, near, w.z);
}

// ---- Peaks: snowy ranges fading into the morning haze
float rock(vec2 p) {
  p += vec2(r1(14.) * 80., r1(15.) * 80.); float s = 0., a = .5, w = 1.;
  for (int i = 0; i < 8; i++) { float n = 1. - abs(noise(p) * 2. - 1.); n *= n; s += a * n * w; w = clamp(n * 1.5, 0., 1.); p = turn(.7) * p * 2.02 + 11.3; a *= .5; }
  return s;
}
vec3 peaks(vec2 uv) {
  vec2 sun = vec2(-.42 + .84 * r1(16.), .23); float d = length(uv - sun);
  vec3 c = mix(k[1], k[0], pow(smoothstep(-.1, .62, uv.y), .7));
  float streak = fbm(vec2(uv.x * 1.6, uv.y * 9.) + 4., 5); c = mix(c, mix(k[1], k[4], .5), smoothstep(.45, .75, streak) * .38 * smoothstep(-.05, .2, uv.y));
  c += k[4] * exp(-d * 4.5) * .3; c = mix(c, k[4] * 1.05, smoothstep(.0475, .0462, d));
  for (int i = 0; i < 5; i++) {
    float f = float(i), far = 1. - f / 4., zoom = mix(1.05, 2.7, far);
    float x = uv.x * zoom + r1(f + 30.) * 40., base = mix(-.64, -.04, pow(far, .85)), tall = mix(.44, .3, far);
    float top = base + tall * rock(vec2(x, f * 7.3)) * (.62 + .55 * noise(vec2(x * .6, f * 3.1 + 40.)));
    float down = top - uv.y; if (down < -.004) continue;
    // Below the skyline the same rock is read as a slope, so ridges run down the face and catch the sun.
    vec2 q = vec2(x, f * 7.3) + vec2(down * .55, down * zoom * 1.25); float e = .006, h = rock(q);
    float side = (rock(q + vec2(e, 0)) - h) / e, lit = clamp(.5 + side * .42 * (sun.x < 0. ? -1. : 1.), 0., 1.);
    float high = smoothstep(mix(.2, .1, far), 0., down + (h - .5) * .16) * smoothstep(.25, .75, h + .22), snow = smoothstep(.4, .7, high) * mix(.55, 1., far);
    vec3 m = mix(k[3], k[2], mix(.02, .3, far) + mix(.42, .6, far) * lit); m = mix(m, mix(k[2] * 1.05, mix(k[1], vec3(1), .45), .25 + .75 * lit), snow * .85) + k[4] * lit * lit * .14;
    float haze = clamp(far * .74 + smoothstep(.0, .42, down) * mix(.42, .8, far), 0., .97);
    vec3 mist = mix(k[1], k[4], .16 * exp(-abs(uv.x - sun.x) * 1.6)); m = mix(m, mist, haze);
    c = mix(c, m, smoothstep(-.0011, .0011, down));
  }
  return c;
}

vec3 look(vec2 px) {
  vec2 uv = (px - .5 * size) / size.y;
  return scene == 0 ? silk(uv * 2.) : scene == 1 ? dunes(uv) : scene == 2 ? sea(uv) : scene == 3 ? strata(uv * 1.25) : scene == 4 ? clouds(uv) : scene == 5 ? rain(uv) : peaks(uv);
}
void main() {
  vec2 px = gl_FragCoord.xy + offset; vec3 c = vec3(0); int n = samples;
  for (int y = 0; y < n; y++) for (int x = 0; x < n; x++) c += min(look(px + (vec2(x, y) + .5) / float(n) - .5), 1.6);
  c /= float(n * n);
  c = c * (1. + c * .12) / (1. + c * .19); // Rolls off the brightest light softly
  c = pow(clamp(c, 0., 1.), vec3(1. / 2.2)) + (hash(px) - .5) / 200.; // The dither stops bands in smooth skies
  result = vec4(c, 1);
}`;

const Scenes = (() => {
  const ids = ['silk', 'dunes', 'sea', 'strata', 'clouds', 'rain', 'peaks'];
  let gl, at, broken = false;
  function start() {
    const canvas = document.createElement('canvas');
    gl = canvas.getContext('webgl2', { preserveDrawingBuffer: true, antialias: false, alpha: false, powerPreference: 'high-performance' });
    if (!gl) { broken = true; return; }
    const part = (type, source) => { const s = gl.createShader(type); gl.shaderSource(s, source); gl.compileShader(s); if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(s)); return s; };
    const program = gl.createProgram();
    gl.attachShader(program, part(gl.VERTEX_SHADER, '#version 300 es\nvoid main(){vec2 p=vec2((gl_VertexID<<1)&2,gl_VertexID&2);gl_Position=vec4(p*2.-1.,0,1);}'));
    gl.attachShader(program, part(gl.FRAGMENT_SHADER, SCENE_SHADER));
    gl.linkProgram(program); if (!gl.getProgramParameter(program, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(program));
    gl.useProgram(program); gl.bindVertexArray(gl.createVertexArray());
    at = Object.fromEntries(['size', 'offset', 'k', 'seed', 'scene', 'samples'].map(n => [n, gl.getUniformLocation(program, n)]));
    canvas.addEventListener('webglcontextlost', () => { gl = null; });
  }
  // Drawn in squares, so even a 5K display never holds up the graphics chip for long.
  function render(context, w, h, id, colors, seed, samples) {
    if (!gl && !broken) start();
    if (broken) throw new Error('This Mac cannot draw the backgrounds');
    const side = Math.min(id === 'clouds' ? 192 : 512, Math.max(w, h)), canvas = gl.canvas;
    if (canvas.width !== side) canvas.width = canvas.height = side;
    gl.viewport(0, 0, side, side);
    const linear = colors.flatMap(c => [1, 3, 5].map(i => Math.pow(parseInt(c.slice(i, i + 2), 16) / 255, 2.2)));
    gl.uniform2f(at.size, w, h); gl.uniform3fv(at.k, linear); gl.uniform1f(at.seed, seed % 997); gl.uniform1i(at.scene, ids.indexOf(id)); gl.uniform1i(at.samples, samples);
    for (let y = 0; y < h; y += side) for (let x = 0; x < w; x += side) {
      gl.uniform2f(at.offset, x, h - y - side); gl.drawArrays(gl.TRIANGLES, 0, 3); context.drawImage(canvas, x, y);
    }
  }
  return { ids, render };
})();
