// Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
// Draws an app's icon again in one color: its own shape stays, only the colors change.
const Paint = (() => {
  const rgb = hex => [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16)), hex = c => `#${c.map(v => Math.round(Math.max(0, Math.min(255, v))).toString(16).padStart(2, '0')).join('')}`;
  const mix = (a, b, t) => a.map((v, i) => v + (b[i] - v) * t), light = c => (.2126 * c[0] + .7152 * c[1] + .0722 * c[2]) / 255, WHITE = [255, 255, 255], BLACK = [0, 0, 0];
  // Every color can be picked, so it is brought to where a shape on it, or in it, can still be seen.
  function colors(color, tone) {
    let c = rgb(color), n = 0;
    if (tone === 'light') { while (light(c) > .46 && n++ < 20) c = mix(c, BLACK, .08); while (light(c) < .16 && n++ < 40) c = mix(c, WHITE, .06); return { top: mix(c, WHITE, .1), base: mix(c, BLACK, .1), shape: mix(c, WHITE, .93) }; }
    while (light(c) < .5 && n++ < 30) c = mix(c, WHITE, .07); return { top: mix(c, BLACK, .78), base: mix(c, BLACK, .88), shape: mix(c, WHITE, .12) };
  }
  // The rounded square macOS uses, with its margins.
  function tile(g, size) {
    const r = size * 412 / 1024, m = size / 2; g.beginPath();
    for (let i = 0; i <= 180; i++) { const a = i / 90 * Math.PI, x = Math.cos(a), y = Math.sin(a), e = 2 / 5; g.lineTo(m + Math.sign(x) * Math.abs(x) ** e * r, m + Math.sign(y) * Math.abs(y) ** e * r); }
    g.closePath();
  }
  function bounds(d, w) {
    let l = w, r = -1, t = w, b = -1, solid = 0;
    for (let y = 0; y < w; y++) for (let x = 0; x < w; x++) if (d[(y * w + x) * 4 + 3] > 200) { solid++; if (x < l) l = x; if (x > r) r = x; if (y < t) t = y; if (y > b) b = y; }
    return r < 0 ? null : { l, t, w: r - l + 1, h: b - t + 1, full: solid / ((r - l + 1) * (b - t + 1)) };
  }
  /// `image` is the app's own icon. Returns a canvas.
  function app(image, color, tone = 'dark', size = 512) {
    const c = colors(color, tone), W = 320, from = document.createElement('canvas'); from.width = from.height = W;
    const f = from.getContext('2d', { willReadFrequently: true }); f.drawImage(image, 0, 0, W, W);
    let box = bounds(f.getImageData(0, 0, W, W).data, W) || { l: 0, t: 0, w: W, h: W, full: 0 };
    // An icon that is a tile already gives up its background. Any other shape is set on a tile.
    const isTile = box.full > .9 && Math.abs(box.w - box.h) < W * .06; f.clearRect(0, 0, W, W);
    if (isTile) f.drawImage(image, box.l / W * image.width, box.t / W * image.height, box.w / W * image.width, box.h / W * image.height, 0, 0, W, W);
    else { const s = .68 * W / Math.max(box.w, box.h); f.drawImage(image, box.l / W * image.width, box.t / W * image.height, box.w / W * image.width, box.h / W * image.height, (W - box.w * s) / 2, (W - box.h * s) / 2, box.w * s, box.h * s); }
    const shot = f.getImageData(0, 0, W, W), d = shot.data, far = new Float32Array(W * W);
    if (isTile) {
      // The background may run from one color to another, so each row is compared with its own edges.
      const edge = y => { const at = x => { const i = (y * W + Math.round(x * W)) * 4; return [d[i], d[i + 1], d[i + 2]]; }; return [at(.045), at(.955)]; };
      const rows = Array.from({ length: W }, (_, y) => edge(Math.max(Math.round(W * .24), Math.min(Math.round(W * .76), y)))), top = []; for (const x of [.3, .5, .7]) { const i = (Math.round(W * .04) * W + Math.round(x * W)) * 4; top.push([d[i], d[i + 1], d[i + 2]]); }
      const gap = (i, c) => Math.hypot(d[i] - c[0], d[i + 1] - c[1], d[i + 2] - c[2]);
      for (let y = 0; y < W; y++) for (let x = 0; x < W; x++) { const i = (y * W + x) * 4, [l, r] = rows[y], t = x / W; far[y * W + x] = d[i + 3] < 40 ? 0 : Math.min(gap(i, mix(l, r, t)), y < W * .2 ? gap(i, top[1]) : 999); }
      const order = Float32Array.from(far).sort(), most = Math.max(60, order[Math.floor(order.length * .97)]);
      for (let i = 0; i < far.length; i++) { const t = Math.max(0, far[i] / most - .1) / .68; far[i] = Math.min(1, t); }
    } else {
      let lo = 1, hi = 0; for (let i = 0; i < far.length; i++) if (d[i * 4 + 3] > 200) { const v = light([d[i * 4], d[i * 4 + 1], d[i * 4 + 2]]); lo = Math.min(lo, v); hi = Math.max(hi, v); }
      for (let i = 0; i < far.length; i++) { const v = light([d[i * 4], d[i * 4 + 1], d[i * 4 + 2]]); far[i] = (hi - lo < .12 ? 1 : .36 + .64 * (v - lo) / (hi - lo)) * d[i * 4 + 3] / 255; }
    }
    for (let i = 0; i < far.length; i++) { d[i * 4] = c.shape[0]; d[i * 4 + 1] = c.shape[1]; d[i * 4 + 2] = c.shape[2]; d[i * 4 + 3] = far[i] * 255; }
    f.putImageData(shot, 0, 0);
    const out = document.createElement('canvas'); out.width = out.height = size; const g = out.getContext('2d'), m = size * 100 / 1024, s = size - 2 * m;
    g.save(); tile(g, size); g.clip(); const fade = g.createLinearGradient(0, m, 0, size - m); fade.addColorStop(0, hex(c.top)); fade.addColorStop(1, hex(c.base)); g.fillStyle = fade; g.fillRect(0, 0, size, size);
    g.imageSmoothingQuality = 'high'; g.drawImage(from, m, m, s, s); g.restore();
    tile(g, size); g.lineWidth = size / 256; g.strokeStyle = 'rgba(255,255,255,.13)'; g.stroke(); return out;
  }
  /// How macOS's own tint looks, near enough for a preview.
  const clear = (image, tone, size) => app(image, tone === 'light' ? '#9a9aa0' : '#f2f2f4', tone, size);
  /// The color an icon is mostly made of, for putting a Dock in order.
  function hue(image) {
    const c = document.createElement('canvas'); c.width = c.height = 40; const g = c.getContext('2d', { willReadFrequently: true }); g.drawImage(image, 0, 0, 40, 40); const d = g.getImageData(0, 0, 40, 40).data, bins = new Float32Array(24); let gray = 0, all = 0, sum = 0;
    for (let i = 0; i < d.length; i += 4) { if (d[i + 3] < 200) continue; const [r, gr, b] = [d[i], d[i + 1], d[i + 2]], hi = Math.max(r, gr, b), lo = Math.min(r, gr, b), s = hi ? (hi - lo) / hi : 0; all++; sum += (r + gr + b) / 765; if (s < .25 || hi < 60) { gray++; continue; } const h = hi === r ? ((gr - b) / (hi - lo) + 6) % 6 : hi === gr ? (b - r) / (hi - lo) + 2 : (r - gr) / (hi - lo) + 4; bins[Math.floor(h * 4) % 24] += s; }
    // Colors in the order of a rainbow, then the grays from light to dark.
    if (!all || gray / all > .86) return 100 + (1 - sum / Math.max(1, all)); return (bins.indexOf(Math.max(...bins)) + 1) % 24;
  }
  return { app, clear, hue };
})();
