// Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
// Looks are plain JSON, so people can share them. A shared file is someone else's text, so nothing in it is
// trusted: this builds a fresh look from the values it recognises and ignores everything else.
const LookFile = (() => {
  const KINDS = ['dunes', 'sea', 'silk', 'strata', 'clouds', 'rain', 'peaks', 'tide'];
  const IDS = ['clock', 'calendar', 'weather', 'system', 'todo', 'notes', 'timer', 'music', 'photo', 'world', 'countdown', 'sound', 'events', 'habits'];
  const pick = (value, allowed, fallback) => allowed.includes(value) ? value : fallback;
  const number = (value, low, high, fallback) => typeof value === 'number' && Number.isFinite(value) ? Math.min(high, Math.max(low, value)) : fallback;
  const color = value => typeof value === 'string' && /^#[0-9a-f]{6}$/i.test(value) ? value.toLowerCase() : null;
  const words = (value, length) => typeof value === 'string' ? value.replace(/[\u0000-\u001f\u007f]/g, ' ').trim().slice(0, length) : '';

  function clean(raw) {
    if (!raw || typeof raw !== 'object' || Array.isArray(raw)) throw new Error('That file is not a look');
    const name = words(raw.name, 28), b = raw.background || {}, s = raw.style || {}, colors = Array.isArray(b.colors) ? b.colors.slice(0, 5).map(color) : [];
    if (!name) throw new Error('That look has no name');
    if (!KINDS.includes(b.kind)) throw new Error('That look uses a background this version does not have');
    if (colors.length !== 5 || colors.includes(null)) throw new Error('That look needs five colors, like #1a2340');
    const gadgets = {}, positions = {};
    for (const id of IDS) {
      const g = raw.gadgets && Object.hasOwn(raw.gadgets, id) ? raw.gadgets[id] : null;
      if (!g || typeof g !== 'object') continue;
      gadgets[id] = { on: true, size: number(g.size, .7, 1.8, 1), bare: g.bare === true };
      positions[id] = { x: number(g.x, 0, 1, .5), y: number(g.y, 0, 1, .5) };
    }
    return {
      name, author: words(raw.author, 40), clock: pick(raw.clock, ['digital', 'analog', 'words'], 'digital'),
      background: { kind: b.kind, colors, seed: Math.round(number(b.seed, 1, 1e6, 1)), dim: number(b.dim, 0, 1, 0), blur: number(b.blur, 0, 1, 0), grain: number(b.grain, 0, 1, 0), bar: b.bar === true },
      style: { face: pick(s.face, ['sf', 'rounded', 'serif', 'poster'], 'sf'), tone: pick(s.tone, ['light', 'dark'], 'dark'), card: pick(s.card, ['glass', 'solid'], 'glass'), accent: color(s.accent) || colors[4], radius: number(s.radius, 0, 36, 24) },
      mac: { dark: raw.dark === true, accent: pick(raw.accent, [-1, 0, 1, 2, 3, 4, 5, 6, 99], 99) },
      layout: { gadgets, positions },
    };
  }
  // The other way round: from a look in the app to the text of a file.
  function write(look, layout) {
    if (look.background.kind === 'photo') throw new Error('A look with your own picture can’t be shared');
    const gadgets = {};
    for (const id of IDS) if (layout.gadgets[id]?.on) { const p = layout.positions[id], g = layout.gadgets[id]; gadgets[id] = { x: +p.x.toFixed(3), y: +p.y.toFixed(3), size: g.size || 1, ...(g.bare ? { bare: true } : {}) }; }
    const { kind, colors, seed, dim, blur, grain, bar } = look.background;
    return JSON.stringify({ name: look.name, author: look.author || '', background: { kind, colors, seed, dim, blur, grain, bar: !!bar }, style: look.style, clock: look.clock, dark: look.mac.dark, accent: look.mac.accent, gadgets }, null, 2) + '\n';
  }
  return { clean, write, IDS };
})();
if (typeof module !== 'undefined') module.exports = LookFile;
