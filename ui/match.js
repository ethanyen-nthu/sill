// Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
// Icons and folders in the color of the background. Used by the main window, and by the hidden page when the background changes by itself.
const Match = (() => {
  const sources = new Map(), seen = new Map(); let base = null;
  /// The icon an app came with.
  const source = path => { if (!sources.has(path)) sources.set(path, Sill.call('iconPicture', { path }).then(async data => { const i = new Image(); i.src = data; await i.decode(); return i; }).catch(() => null)); return sources.get(path); };
  const sealed = path => path.startsWith('/System/');
  const rgb = hex => [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16)), apart = (a, b) => a && b ? Math.hypot(...rgb(a).map((v, i) => v - rgb(b)[i])) : 999;

  /// The color the background has as a whole, a little stronger, so that it does not turn to gray. A gray background stays gray.
  function backgroundColor(bg) {
    const key = JSON.stringify([bg.kind, bg.photo, bg.colors, bg.seed, Backgrounds.loaded()]); if (seen.has(key)) return seen.get(key);
    const c = document.createElement('canvas'); c.width = 64; c.height = 40; Backgrounds.paint(c, { ...bg, blur: 0, grain: 0 }); const d = c.getContext('2d').getImageData(0, 0, 64, 40).data, sum = [0, 0, 0]; let all = 0;
    for (let i = 0; i < d.length; i += 4) { const hi = Math.max(d[i], d[i + 1], d[i + 2]), w = .15 + (hi - Math.min(d[i], d[i + 1], d[i + 2])) / 255 + hi / 510; all += w; for (let k = 0; k < 3; k++) sum[k] += d[i + k] * w; }
    const v = sum.map(x => x / all), mean = (v[0] + v[1] + v[2]) / 3, out = `#${v.map(x => Math.round(Math.max(0, Math.min(255, mean + (x - mean) * 1.35))).toString(16).padStart(2, '0')).join('')}`;
    seen.set(key, out); return out;
  }
  const iconColor = bg => Sill.state.icons.color || backgroundColor(bg);
  /// A folder has to stay a folder on a dark and on a light desktop, so very dark and very pale colors move a little towards the middle.
  function folderColor(bg) {
    let c = Sill.state.tint.color; if (c) return c; c = backgroundColor(bg);
    for (let n = 0; Backgrounds.light(c) < .16 && n < 30; n++) c = Backgrounds.mix(c, '#ffffff', .05);
    for (let n = 0; Backgrounds.light(c) > .72 && n < 30; n++) c = Backgrounds.mix(c, '#000000', .05);
    return c;
  }
  const numbers = hex => rgb(hex).map(v => (v / 255).toFixed(4)).join(' ') + ' 1.0';

  /// `ticked` are the apps to color when it is not all of them. Returns how many were done, and whether macOS wants permission first.
  async function icons(bg, ticked = Sill.state.icons.painted, tell = () => {}) {
    const S = Sill.state, { scope, tone } = S.icons, color = iconColor(bg), mark = { last: [scope, tone, color].join() };
    if (scope === 'all') {
      if (S.icons.painted.length) { await Sill.call('clearIcons', { paths: S.icons.painted }); await Sill.call('showIcons'); }
      const style = { dark: 'TintedDark', light: 'TintedLight', clear: 'ClearDark', own: '' }[tone];
      await Sill.call('mac', { changes: { ...(style.startsWith('Tinted') ? { iconTintName: 'Other', iconTint: numbers(color) } : {}), iconStyle: style } });
      await Sill.patch({ icons: { ...Sill.state.icons, painted: [], ...mark } });
      return { done: 0, refused: false };
    }
    if (/^(Tinted|Clear)/.test(Sill.mac.iconStyle || '')) await Sill.call('mac', { changes: { iconStyle: '' } });
    const wanted = [...ticked].filter(p => !sealed(p)), gone = S.icons.painted.filter(p => !wanted.includes(p)); if (gone.length) await Sill.call('clearIcons', { paths: gone });
    const done = []; let refused = false;
    for (const path of wanted) {
      const image = await source(path); if (!image) continue;
      try { await Sill.call('paintIcon', { path, data: Paint.app(image, color, tone === 'light' ? 'light' : 'dark', 1024).toDataURL().split(',')[1] }); done.push(path); tell(done.length, wanted.length); }
      catch (e) { if (e.message === 'permission') { refused = true; break; } throw e; }
    }
    // What was colored before and could not be colored again still has its older color, so it is not forgotten.
    const kept = refused ? S.icons.painted.filter(p => wanted.includes(p) && !done.includes(p)) : [];
    await Sill.patch({ icons: { ...Sill.state.icons, painted: [...done, ...kept], ...(refused ? {} : mark) } }); if (done.length || gone.length) await Sill.call('showIcons');
    return { done: done.length, refused, gone: gone.length };
  }

  async function folderBase() { if (!base) { const image = new Image(); image.src = await Sill.call('folderIcon'); await image.decode(); base = image; } return base; }
  /// Keeps the shading of the Mac's own folder and swaps its color.
  function drawFolder(canvas, color, mark) {
    const c = canvas.getContext('2d', { willReadFrequently: true }), size = canvas.width; c.clearRect(0, 0, size, size); if (!base) return;
    c.drawImage(base, 0, 0, size, size);
    const image = c.getImageData(0, 0, size, size), d = image.data, to = rgb(color); let sum = 0, count = 0;
    const light = i => .2126 * d[i] + .7152 * d[i + 1] + .0722 * d[i + 2];
    for (let i = 0; i < d.length; i += 4) if (d[i + 3] > 200) { sum += light(i); count++; }
    const middle = sum / Math.max(1, count);
    for (let i = 0; i < d.length; i += 4) if (d[i + 3]) { const t = light(i) / middle; for (let q = 0; q < 3; q++) d[i + q] = t < 1 ? to[q] * (.25 + .75 * t) : to[q] + (255 - to[q]) * Math.min(1, (t - 1) * 1.1); }
    c.putImageData(image, 0, 0);
    if (mark) { c.font = `600 ${size * .3}px ui-rounded, -apple-system, sans-serif`; c.textAlign = 'center'; c.textBaseline = 'middle'; c.fillStyle = Backgrounds.light(color) > .45 ? 'rgba(0,0,0,.42)' : 'rgba(255,255,255,.7)'; c.fillText(mark, size / 2, size * .57); }
  }
  async function folderData(color, mark) { await folderBase(); const big = document.createElement('canvas'); big.width = big.height = 512; drawFolder(big, color, mark); return big.toDataURL().split(',')[1]; }
  /// All folders in the chosen places. Returns how many.
  async function folders(bg) {
    const t = Sill.state.tint, color = folderColor(bg), r = await Sill.call('matchFolders', { data: await folderData(color, t.mark), places: t.places });
    await Sill.patch({ tint: { ...Sill.state.tint, last: [color, t.mark, t.places].join() } }); return { count: r?.count || 0, problem: r?.problem || '' };
  }

  /// Background, icons and folders in one go, with one way back for all three. `first` puts a new background up before the rest follows.
  async function everything(bg, first) {
    await Sill.call('remember'); if (first) await first();
    const i = Sill.state.icons; if (i.scope === 'some' && !i.painted.length && Sill.mac.canTintAll) i.scope = 'all';
    // The first time it is on. Someone who turned it off keeps it off.
    const keep = Sill.state.tint.match ?? true;
    await Sill.patch({ icons: { ...i, color: '', match: keep, tone: i.tone === 'own' ? 'dark' : i.tone }, tint: { ...Sill.state.tint, color: '', match: keep } });
    const a = await icons(bg); let n = 0, problem = a.refused ? 'permission' : ''; try { const f = await folders(bg); n = f.count; problem ||= f.problem; } catch (e) { problem ||= e.message; }
    return { icons: a.done, folders: n, problem };
  }
  async function undo() {
    const before = await Sill.call('unmatch'); if (!before) return false;
    // Whatever was colored before that gets its earlier color again.
    const bg = Sill.state.background; if (!bg) return true;
    if (before.icons?.length && Sill.state.icons.scope === 'some') await icons(bg, before.icons);
    if (before.tint?.length) await folders(bg);
    return true;
  }
  /// After the background changed: only what follows it, and only when the color really is another one, because the Dock has to restart.
  async function follow(bg) {
    const { icons: i, tint: t } = Sill.state, was = (last, n) => String(last || '').split(',')[n];
    if (i.match && i.tone !== 'own' && i.tone !== 'clear') { if (i.color) await Sill.patch({ icons: { ...i, color: '' } }); const c = iconColor(bg); if (was(i.last, 0) !== i.scope || was(i.last, 1) !== i.tone || apart(was(i.last, 2), c) > 12) await icons(bg); }
    if (t.match) { if (t.color) await Sill.patch({ tint: { ...t, color: '' } }); if (apart(was(t.last, 0), folderColor(bg)) > 12) await folders(bg); }
  }
  return { source, sealed, backgroundColor, iconColor, folderColor, icons, folders, folderBase, drawFolder, folderData, everything, undo, follow, hasBase: () => !!base };
})();
