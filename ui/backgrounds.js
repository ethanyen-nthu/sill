// Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
// Chooses, renders and finishes a background. Scenes are in scenes.js; Contours is drawn here.
// All lengths use `u`, a thousandth of the height, so the small preview matches the real thing.
const Backgrounds = (() => {
  const random = seed => () => {
    seed = (seed + 0x6d2b79f5) | 0;
    let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
  const rgb = hex => [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16));
  const mix = (a, b, t) => {
    const x = rgb(a), y = rgb(b);
    return '#' + x.map((v, i) => Math.round(v + (y[i] - v) * t).toString(16).padStart(2, '0')).join('');
  };
  const light = hex => { const [r, g, b] = rgb(hex); return (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255; };
  const alpha = (hex, a) => { const [r, g, b] = rgb(hex); return `rgba(${r},${g},${b},${a})`; };
  const smooth = t => t * t * (3 - 2 * t);

  function noise2(rand) {
    const size = 64, grid = Float32Array.from({ length: size * size }, rand);
    const at = (x, y) => grid[((y % size + size) % size) * size + (x % size + size) % size];
    return (x, y) => {
      const i = Math.floor(x), j = Math.floor(y), u = smooth(x - i), v = smooth(y - j);
      return (at(i, j) * (1 - u) + at(i + 1, j) * u) * (1 - v) + (at(i, j + 1) * (1 - u) + at(i + 1, j + 1) * u) * v;
    };
  }

  const draw = {
    // Colors: deep, line, strong line, shallow, unused accent
    tide(c, w, h, k, rand) {
      const u = h / 1000, n = noise2(rand), ox = rand() * 40, oy = rand() * 40;
      const field = (x, y) => {
        const a = x / h * 1.9 + ox, b = y / h * 1.9 + oy, warp = n(a * 0.8 + 7, b * 0.8) * 1.5;
        return n(a + warp, b + warp * 0.6) * 0.72 + n(a * 2.3, b * 2.3 + 11) * 0.28;
      };
      const small = document.createElement('canvas'), sw = 160, sh = Math.max(2, Math.round(160 * h / w));
      small.width = sw; small.height = sh;
      const s = small.getContext('2d'), pixels = s.createImageData(sw, sh), a = rgb(k[0]), b = rgb(k[3]);
      for (let i = 0; i < sw * sh; i++) {
        const v = smooth(Math.min(1, Math.max(0, field((i % sw) / (sw - 1) * w, Math.floor(i / sw) / (sh - 1) * h) * 1.5 - 0.25)));
        for (let q = 0; q < 3; q++) pixels.data[i * 4 + q] = a[q] + (b[q] - a[q]) * v;
        pixels.data[i * 4 + 3] = 255;
      }
      s.putImageData(pixels, 0, 0);
      c.imageSmoothingEnabled = true; c.imageSmoothingQuality = 'high';
      c.drawImage(small, 0, 0, w, h);
      const rows = 170, cell = h / rows, cols = Math.ceil(w / cell), values = [];
      for (let y = 0; y <= rows; y++) { values.push([]); for (let x = 0; x <= cols; x++) values[y].push(field(x * cell, y * cell)); }
      c.lineCap = 'round';
      const count = 30;
      for (let q = 1; q < count; q++) {
        const level = q / count, strong = q % 5 === 0;
        c.beginPath();
        for (let y = 0; y < rows; y++) for (let x = 0; x < cols; x++) {
          const v = [values[y][x], values[y][x + 1], values[y + 1][x + 1], values[y + 1][x]];
          const cross = [];
          const corners = [[x, y], [x + 1, y], [x + 1, y + 1], [x, y + 1]];
          for (let e = 0; e < 4; e++) {
            const f = (e + 1) % 4;
            if ((v[e] < level) !== (v[f] < level)) {
              const t = (level - v[e]) / (v[f] - v[e]);
              cross.push([(corners[e][0] + (corners[f][0] - corners[e][0]) * t) * cell, (corners[e][1] + (corners[f][1] - corners[e][1]) * t) * cell]);
            }
          }
          for (let e = 0; e + 1 < cross.length; e += 2) { c.moveTo(...cross[e]); c.lineTo(...cross[e + 1]); }
        }
        c.strokeStyle = strong ? alpha(k[2], 0.85) : alpha(k[1], 0.5);
        c.lineWidth = (strong ? 2 : 1) * u;
        c.stroke();
      }
    },
  };

  const kinds = {
    dunes: { seed: 8, name: 'Dunes', palettes: [['#8fb0c4', '#ecd3b4', '#d08a52', '#5a3a3c', '#fff0cf'], ['#243a5e', '#c98a86', '#a8606a', '#2b2340', '#ffd9a8'], ['#9fb4c0', '#dfe0da', '#c9bfae', '#575a63', '#fffaf0'], ['#0e1626', '#3a4a66', '#5a6a86', '#0c1220', '#cfdcf5']] },
    sea: { seed: 7, name: 'Open Sea', palettes: [['#1a2340', '#9c6a86', '#3b5a7a', '#0a1222', '#ffc9a0'], ['#46698c', '#f0b98a', '#3f7f88', '#0b2a38', '#ffe2ae'], ['#5b7f96', '#c9d6d8', '#4f8b8c', '#123640', '#fff6e2'], ['#070d1a', '#2a3b57', '#2b4a63', '#040a14', '#dfe9ff']] },
    silk: { seed: 9, name: 'Silk', palettes: [['#3a1210', '#a33b22', '#e07b45', '#ffe0b8', '#f3b27a'], ['#0d1f2b', '#1f5a63', '#3f8f8b', '#d9efe2', '#8fc7b0'], ['#101013', '#3d3b42', '#77737a', '#ffffff', '#cfc6be'], ['#2a1a24', '#a86a78', '#e8b9b0', '#fff2ea', '#f7d9cc']] },
    strata: { seed: 3, name: 'Canyon', palettes: [['#2a1030', '#7c2b52', '#e2654a', '#f6c178', '#fff4e0'], ['#0c2a2e', '#1d5c5c', '#7fb3a0', '#e8dcc0', '#ffffff'], ['#121826', '#2a3f66', '#6f8fbf', '#dfe3ea', '#ffffff'], ['#141416', '#2c2c31', '#55545c', '#b8b2ac', '#ffffff']] },
    clouds: { seed: 5, name: 'Clouds', palettes: [['#2b4a7c', '#f0b79a', '#c98f9a', '#4a4f7a', '#ffe0b8'], ['#5f93c4', '#dfe8ee', '#cfd8e2', '#7c95b5', '#fff8ec'], ['#0b1430', '#2f3f6e', '#4a5a8c', '#0d1530', '#dfe6ff'], ['#3b2a4a', '#b0708a', '#8a5a80', '#2a2040', '#ffc0a0']] },
    rain: { seed: 8, name: 'Rain', palettes: [['#070b16', '#1c2744', '#3f8fc4', '#d2486a', '#ffb062'], ['#120a14', '#3a1e3c', '#e0569a', '#4fb0c8', '#ffd08a'], ['#0a1210', '#1f3a34', '#4fae8c', '#e8a24a', '#ffe2b0'], ['#0b0b0d', '#26262b', '#8a8a92', '#5a5a62', '#f2e6d4']] },
    peaks: { seed: 9, name: 'Peaks', palettes: [['#5d86ad', '#f3cdb2', '#7d8fb0', '#26344f', '#ffe9c9'], ['#1b2350', '#d98a8e', '#6a5a8c', '#1a1838', '#ffd2a0'], ['#9db8c6', '#e9ece8', '#8fa3ad', '#33464f', '#ffffff'], ['#070d22', '#33508a', '#3c4f80', '#070b1c', '#e6eeff']] },
    tide: { seed: 7, name: 'Contours', palettes: [['#0b2f35', '#5fa39b', '#d9e6c8', '#1c5a5c', '#f0b35a'], ['#101114', '#5a5b63', '#d8d3c8', '#1d1e23', '#e08a5a'], ['#ece6da', '#b3a58d', '#6d4c36', '#ddd2bd', '#b4472e'], ['#2b1c2e', '#a2688a', '#f1c6b0', '#5a2f50', '#f1c6b0']] },
    photo: { seed: 1, name: 'Your Picture', palettes: [['#e8e6e1', '#a9a59d', '#6d6a64', '#2a2927', '#c98a4b']] },
  };

  let grainTile;
  function grain(c, w, h, amount) {
    if (!grainTile) {
      const size = 256, rand = random(5);
      grainTile = document.createElement('canvas'); grainTile.width = grainTile.height = size;
      const g = grainTile.getContext('2d'), image = g.createImageData(size, size);
      for (let i = 0; i < size * size; i++) { const v = rand() < 0.5 ? 0 : 255; image.data.set([v, v, v, rand() * 255], i * 4); }
      g.putImageData(image, 0, 0);
    }
    c.save(); c.globalAlpha = amount * 0.22; c.fillStyle = c.createPattern(grainTile, 'repeat'); c.fillRect(0, 0, w, h); c.restore();
  }
  // Repeated shrinking and enlarging. The canvas blur filter is missing from the Mac's web view.
  function blur(canvas, amount) {
    const c = canvas.getContext('2d'), w = canvas.width, h = canvas.height;
    const target = Math.max(24, h / (1 + amount * 38)), steps = [canvas];
    while (steps.at(-1).height / 2 > target) {
      const from = steps.at(-1), to = document.createElement('canvas');
      to.width = Math.max(2, Math.round(from.width / 2)); to.height = Math.max(2, Math.round(from.height / 2));
      to.getContext('2d').drawImage(from, 0, 0, to.width, to.height); steps.push(to);
    }
    const last = document.createElement('canvas'), ratio = target / h;
    last.width = Math.max(2, Math.round(w * ratio)); last.height = Math.max(2, Math.round(target));
    last.getContext('2d').drawImage(steps.at(-1), 0, 0, last.width, last.height); steps.push(last);
    for (let i = steps.length - 1; i > 0; i--) {
      const to = steps[i - 1].getContext('2d'); to.imageSmoothingQuality = 'high';
      to.drawImage(steps[i], 0, 0, steps[i - 1].width, steps[i - 1].height);
    }
    c.imageSmoothingEnabled = true;
  }

  // Paints the strip behind the menu bar black, with rounded corners below it. On a MacBook this hides the notch.
  function blackBar(c, w, bar) {
    const r = bar * 0.42;
    c.fillStyle = '#000'; c.beginPath(); c.moveTo(0, 0); c.lineTo(w, 0); c.lineTo(w, bar + r); c.arcTo(w, bar, w - r, bar, r); c.lineTo(r, bar); c.arcTo(0, bar, 0, bar + r, r); c.closePath(); c.fill();
  }

  // Every picture someone chose has a name of its own. Lists use a small copy until the whole one is needed.
  const photos = new Map(), small = new Map(); let desktop = null, count = 0;
  function paint(canvas, bg, samples = 1, bar = 0) {
    const w = canvas.width, h = canvas.height, c = canvas.getContext('2d');
    c.save(); c.setTransform(1, 0, 0, 1, 0, 0); c.clearRect(0, 0, w, h);
    const picture = bg.kind === 'desktop' ? desktop : photos.get(bg.photo || '') || small.get(bg.photo || '');
    if (bg.kind === 'photo' || bg.kind === 'desktop') {
      c.fillStyle = bg.colors[1]; c.fillRect(0, 0, w, h);
      if (picture) {
        const s = Math.max(w / picture.naturalWidth, h / picture.naturalHeight), pw = picture.naturalWidth * s, ph = picture.naturalHeight * s;
        c.imageSmoothingQuality = 'high'; c.drawImage(picture, (w - pw) / 2, (h - ph) / 2, pw, ph);
      }
    } else if (Scenes.ids.includes(bg.kind)) Scenes.render(c, w, h, bg.kind, bg.colors, bg.seed || 1, samples);
    else draw.tide(c, w, h, bg.colors, random(bg.seed || 1));
    c.restore();
    if (bg.blur > 0) blur(canvas, bg.blur);
    if (bg.dim > 0) { c.fillStyle = `rgba(0,0,0,${bg.dim * 0.7})`; c.fillRect(0, 0, w, h); }
    if (bg.grain > 0) grain(c, w, h, bg.grain);
    if (bg.bar && bar > 0) blackBar(c, w, bar);
  }
  function setPhoto(data, isDesktop = false, id = '', isSmall = false) {
    return new Promise(done => {
      if (!data) return done(false);
      const image = new Image();
      image.onload = () => { if (isDesktop) desktop = image; else (isSmall ? small : photos).set(id || '', image); count++; done(true); };
      image.onerror = () => done(false);
      image.src = data;
    });
  }
  // Average colors of a picture, dark to light, so gadgets can match it.
  function photoColors(isDesktop = false, id = '') {
    const s = document.createElement('canvas'); s.width = 24; s.height = 15;
    const c = s.getContext('2d'); c.drawImage(isDesktop ? desktop : photos.get(id || '') || small.get(id || ''), 0, 0, 24, 15);
    const d = c.getImageData(0, 0, 24, 15).data, all = [];
    for (let i = 0; i < d.length; i += 4) all.push('#' + [d[i], d[i + 1], d[i + 2]].map(v => v.toString(16).padStart(2, '0')).join(''));
    all.sort((a, b) => light(b) - light(a));
    const vivid = [...all].sort((a, b) => { const s = x => { const v = rgb(x); return Math.max(...v) - Math.min(...v); }; return s(b) - s(a); })[0];
    return [0.03, 0.3, 0.6, 0.97].map(q => all[Math.floor(q * (all.length - 1))]).concat(vivid);
  }
  // Five colors from any picture, put in the order a background expects: its darkest goes where that one is darkest.
  async function borrow(data, kind) {
    const image = new Image(); image.src = data; await image.decode();
    const s = document.createElement('canvas'); s.width = 48; s.height = 32;
    const c = s.getContext('2d'); c.drawImage(image, 0, 0, 48, 32);
    const d = c.getImageData(0, 0, 48, 32).data, dots = [];
    for (let i = 0; i < d.length; i += 4) dots.push([d[i], d[i + 1], d[i + 2]]);
    const away = (a, b) => (a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2 + (a[2] - b[2]) ** 2;
    // Start from colors far apart, so a small bright patch is not lost, then settle each on the middle of its group.
    let centers = [dots.reduce((a, b) => b[0] + b[1] + b[2] < a[0] + a[1] + a[2] ? b : a)];
    while (centers.length < 5) centers.push(dots.reduce((a, b) => Math.min(...centers.map(q => away(b, q))) > Math.min(...centers.map(q => away(a, q))) ? b : a));
    for (let turn = 0; turn < 8; turn++) {
      const sums = centers.map(() => [0, 0, 0, 0]);
      for (const p of dots) { let near = 0; for (let i = 1; i < 5; i++) if (away(p, centers[i]) < away(p, centers[near])) near = i; for (let q = 0; q < 3; q++) sums[near][q] += p[q]; sums[near][3]++; }
      centers = sums.map((v, i) => v[3] ? [v[0] / v[3], v[1] / v[3], v[2] / v[3]] : centers[i]);
    }
    const found = centers.map(p => '#' + p.map(v => Math.round(v).toString(16).padStart(2, '0')).join('')).sort((a, b) => light(a) - light(b));
    const places = kinds[kind].palettes[0].map((hex, i) => [light(hex), i]).sort((a, b) => a[0] - b[0]), out = [];
    places.forEach(([, i], rank) => { out[i] = found[rank]; });
    return out;
  }
  return { kinds, paint, setPhoto, photoColors, borrow, hasPhoto: id => photos.has(id || ''), hasAny: id => photos.has(id || '') || small.has(id || ''), loaded: () => count, mix, light };
})();
