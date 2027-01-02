// Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
// The link to the Mac app, the shared settings, and the ready-made looks.
const $ = (selector, root = document) => root.querySelector(selector);
const $$ = (selector, root = document) => [...root.querySelectorAll(selector)];
const esc = text => String(text ?? '').replace(/[&<>"']/g, c => `&#${c.charCodeAt(0)};`);
const copy = value => JSON.parse(JSON.stringify(value));

const Sill = (() => {
  const waiting = new Map(), listeners = {};
  let ticket = 0;
  const api = {
    state: {}, screens: [], mac: {},
    call(cmd, args = {}) {
      return new Promise((resolve, reject) => {
        waiting.set(++ticket, { resolve, reject });
        window.webkit.messageHandlers.sill.postMessage({ cmd, args, ticket });
      });
    },
    answer(id, ok, value) { const w = waiting.get(id); waiting.delete(id); if (w) ok ? w.resolve(value) : w.reject(new Error(value)); },
    on(event, run) { (listeners[event] ||= []).push(run); },
    emit(event, value) { for (const run of listeners[event] || []) try { run(value); } catch (e) { reportError(e); } },
    receive(event, value) {
      // A setting that was taken away goes back to how it starts.
      if (event === 'state') { for (const k in value) if (value[k] === null && DEFAULTS[k] != null) value[k] = copy(DEFAULTS[k]); Object.assign(api.state, value); }
      if (event === 'mac') api.mac = value;
      if (event === 'screens') api.screens = value;
      if (event === 'claude') api.claude = value;
      if (event === 'shortcuts') api.shortcuts = value;
      if (event === 'dock') api.dock = value;
      api.emit(event, value);
    },
    patch(changes) {
      Object.assign(api.state, copy(changes));
      api.emit('state', changes);
      return api.call('patch', { changes });
    },
    async start() {
      const first = await api.call('boot'); api.saved = first.state;
      api.state = { ...copy(DEFAULTS), ...first.state };
      // Settings saved by an older version may miss newer parts, so each group is filled in from the defaults.
      for (const [key, value] of Object.entries(DEFAULTS)) if (value && typeof value === 'object' && !Array.isArray(value)) api.state[key] = { ...copy(value), ...api.state[key] };
      api.state.island.live = { ...DEFAULTS.island.live, ...api.state.island.live };
      api.screens = first.screens; api.mac = first.mac; api.dock = first.dock || []; api.shared = first.looks || []; api.wanted = first.wanted || null; api.version = first.version || ''; api.lyricBar = first.lyricBar || ''; api.shortcuts = []; api.claude = first.claude || { sessions: [], usage: {} };
      if (first.state.island?.on == null) api.state.island.on = api.screens.some(s => s.notch);
      if (!api.state.island.items) api.state.island.items = firstTiles(api);
    },
  };
  return api;
})();

const GADGETS = {
  clock: { name: 'Clock' }, calendar: { name: 'Calendar' }, weather: { name: 'Weather' }, system: { name: 'This Mac' },
  todo: { name: 'To-do' }, notes: { name: 'Notes' }, timer: { name: 'Timer' },
  music: { name: 'Music' }, photo: { name: 'Photo' }, world: { name: 'World Clock' }, countdown: { name: 'Countdown' }, sound: { name: 'Sounds' }, events: { name: 'Up Next' }, habits: { name: 'Habits' },
};
const FACES = {
  sf: { name: 'San Francisco', css: '-apple-system', weight: 600 },
  rounded: { name: 'Rounded', css: 'ui-rounded', weight: 600 },
  serif: { name: 'New York', css: 'ui-serif', weight: 500 },
  poster: { name: 'Big Shoulders', css: "'Big Shoulders'", weight: 650 },
};
const DEFAULTS = {
  style: { face: 'sf', tone: 'dark', card: 'glass', accent: '#ffc9a0', radius: 24 },
  gadgets: Object.fromEntries(Object.keys(GADGETS).map(id => [id, { on: false, size: 1 }])),
  positions: { habits: { x: 0.98, y: 0.95 }, clock: { x: 0.02, y: 0.02 }, calendar: { x: 0.98, y: 0.02 }, weather: { x: 0.02, y: 0.5 }, system: { x: 0.98, y: 0.55 }, todo: { x: 0.7, y: 0.95 }, notes: { x: 0.02, y: 0.95 }, timer: { x: 0.5, y: 0.95 }, music: { x: 0.02, y: 0.95 }, photo: { x: 0.98, y: 0.02 }, world: { x: 0.5, y: 0.02 }, countdown: { x: 0.5, y: 0.5 }, sound: { x: 0.98, y: 0.95 }, events: { x: 0.02, y: 0.3 } },
  clock: { kind: 'digital', day24: true, monday: true }, weather: { place: null, unit: 'c' },
  world: [{ name: 'London', tz: 'Europe/London' }, { name: 'New York', tz: 'America/New_York' }], countdown: { name: 'New Year', date: '' }, frame: 0,
  dayNight: { on: false, day: 'dunes', night: 'sea', dayAt: '07:00', nightAt: '18:00' },
  keys: {}, workspaces: [], clipboard: false, seen: '', fresh: 'off', filesAsked: false,
  focus: { hide: true, dim: true, clean: false, level: 0.45, idle: 0, keep: [] },
  habits: [{ name: 'Read', days: [] }, { name: 'Exercise', days: [] }], breaks: { on: false, every: 30, length: 30, wait: true }, standBy: { after: 0 }, shelf: [],
  island: { on: false, wait: 'quick', alerts: { badges: true, power: true, events: true, music: false }, items: null, show: 'all', search: true, panel: 'music', panels: {}, app: null, keys: true, beside: true, tabs: true, live: { timer: true, event: true, focus: true } }, makeRoom: true,
  apps: {}, claude: { on: false, line: false, doneGlow: true, askGlow: true, doneColor: '#30d158', askColor: '#ff9f0a', stay: 'seen', words: true, answer: true, chats: false, sound: '', beside: true },
  icons: { scope: 'all', tone: 'dark', color: '', match: false, painted: [] }, groups: [], dockBefore: null,
  tint: { color: '', mark: '', match: null, places: ['desktop', 'documents', 'downloads'], own: [], painted: [] },
  routines: [], routine: null,
  auto: 'me', mode: null, saved: [], modes: { work: 'graphite', free: 'sea', timed: true, from: '09:00', to: '18:00', days: [1, 2, 3, 4, 5], gadgets: false },
  weekly: { on: false, place: 'downloads', by: 'kind', days: 7, day: 0, hour: 18 }, tidyNews: null,
  swatches: [], engine: 'google', links: [{ name: 'YouTube', url: 'https://www.youtube.com/results?search_query=%s' }, { name: 'Wikipedia', url: 'https://en.wikipedia.org/w/index.php?search=%s' }, { name: 'GitHub', url: 'https://github.com/search?q=%s' }],
  notes: '', todos: [], pins: [], folders: [], myLooks: [],
  everySpace: true, gadgetsHidden: false, panelSide: 'right', panelEdge: true, panelKey: true,
  windowKeys: true, windowLetters: false, windowModifier: 'ctrl-opt', windowGap: 10,
};

// Accent numbers are macOS's own: -1 graphite, 0 red, 1 orange, 2 yellow, 3 green, 4 blue, 5 purple, 6 pink, 99 multicolor.
const look = (name, kind, palette, seed, style, mac, gadgets, extra = {}) => ({
  name, mac, style: { radius: 24, card: 'glass', ...style }, clock: extra.clock || 'digital',
  background: { kind, colors: Backgrounds.kinds[kind].palettes[palette], seed, blur: 0, dim: 0, grain: 0, ...extra.background },
  gadgets,
});
const LOOKS = {
  sea: look('Last Light', 'sea', 0, 7, { face: 'sf', tone: 'dark', accent: '#ffc9a0' }, { dark: true, accent: 1 },
    { clock: [0.5, 0.08, 1.35, true], weather: [0.015, 0.02, 1], calendar: [0.985, 0.02, 1] }),
  dunes: look('Dry Season', 'dunes', 0, 8, { face: 'serif', tone: 'light', accent: '#b4551f' }, { dark: false, accent: 1 },
    { clock: [0.015, 0.02, 1], weather: [0.985, 0.02, 1], todo: [0.985, 0.5, 1] }),
  ember: look('Ember', 'silk', 0, 9, { face: 'poster', tone: 'dark', accent: '#ffb27a' }, { dark: true, accent: 1 },
    { clock: [0.04, 0.9, 1.2, true], system: [0.985, 0.02, 1] }, { clock: 'words' }),
  graphite: look('Graphite', 'silk', 2, 4, { face: 'sf', tone: 'dark', accent: '#e9e4dc' }, { dark: true, accent: -1 },
    { clock: [0.015, 0.02, 1], calendar: [0.015, 0.42, 1], notes: [0.985, 0.02, 1], system: [0.985, 0.5, 1] }, { clock: 'analog' }),
  canyon: look('Canyon', 'strata', 0, 3, { face: 'rounded', tone: 'dark', accent: '#ffd08a' }, { dark: false, accent: 0 },
    { clock: [0.015, 0.02, 1], weather: [0.015, 0.42, 1], timer: [0.985, 0.02, 1], todo: [0.985, 0.35, 1] }),
  tide: look('Low Tide', 'tide', 0, 7, { face: 'serif', tone: 'dark', accent: '#f0b35a' }, { dark: true, accent: 3 },
    { clock: [0.015, 0.02, 1], calendar: [0.985, 0.02, 1], notes: [0.985, 0.5, 1] }),
};
const layoutOf = l => ({
  gadgets: Object.fromEntries(Object.keys(GADGETS).map(id => [id, { on: !!l.gadgets[id], size: l.gadgets[id]?.[2] || 1, bare: !!l.gadgets[id]?.[3] }])),
  positions: { ...copy(DEFAULTS.positions), ...Object.fromEntries(Object.entries(l.gadgets).map(([id, g]) => [id, { x: g[0], y: g[1] }])) },
});

// Colors for gadgets and the side panel, worked out from the background so they always belong to it.
function themeVars(style, background) {
  const sorted = [...(background?.colors || LOOKS.sea.background.colors)].slice(0, 4).sort((a, b) => Backgrounds.light(a) - Backgrounds.light(b));
  const dark = Backgrounds.mix(sorted[0], '#000000', 0.45), pale = Backgrounds.mix(sorted[3], '#ffffff', 0.7);
  const isLight = style.tone === 'light', surface = isLight ? pale : dark, ink = isLight ? Backgrounds.mix(sorted[0], '#000000', 0.55) : Backgrounds.mix(sorted[3], '#ffffff', 0.6);
  const face = FACES[style.face] || FACES.sf, clear = style.card !== 'solid';
  const over = isLight ? '#1c1a18' : '#ffffff';
  return {
    '--g-surface': surface, '--g-glass': surface + (isLight ? 'b8' : '80'), '--g-ink': clear ? (isLight ? '#1c1a18' : '#ffffff') : ink,
    '--g-muted': clear ? over + (isLight ? 'b0' : 'c4') : Backgrounds.mix(ink, surface, 0.28), '--g-line': over + '2b', '--g-field': over + '17',
    '--g-accent': style.accent, '--g-on-accent': Backgrounds.light(style.accent) > 0.42 ? '#1a1714' : '#fffdf8',
    '--g-face': `${face.css}, -apple-system, 'PingFang TC', sans-serif`, '--g-weight': face.weight, '--g-radius': `${style.radius ?? 24}px`,
    '--g-edge': isLight ? '#ffffff80' : '#ffffff2e', '--g-halo': isLight ? '#ffffff59' : '#00000052',
  };
}
function applyTheme(element, style, background, bare = false) {
  for (const [key, value] of Object.entries(themeVars(style, background))) element.style.setProperty(key, value);
  element.dataset.card = bare ? 'bare' : style.card; element.dataset.tone = style.tone; element.dataset.face = style.face;
}

const ZONES = {
  left: ['Left half', 0, 0, .5, 1, '←'], right: ['Right half', .5, 0, .5, 1, '→'], top: ['Top half', 0, 0, 1, .5, '↑'], bottom: ['Bottom half', 0, .5, 1, .5, '↓'],
  topLeft: ['Top left', 0, 0, .5, .5, 'U'], topRight: ['Top right', .5, 0, .5, .5, 'I'], bottomLeft: ['Bottom left', 0, .5, .5, .5, 'J'], bottomRight: ['Bottom right', .5, .5, .5, .5, 'K'],
  leftThird: ['Left third', 0, 0, 1 / 3, 1, 'D'], middleThird: ['Middle third', 1 / 3, 0, 1 / 3, 1, 'F'], rightThird: ['Right third', 2 / 3, 0, 1 / 3, 1, 'G'],
  fill: ['Fill the screen', 0, 0, 1, 1, '↩'], center: ['Center', .15, .08, .7, .84, 'C'], nextDisplay: ['Next display', 0, 0, 0, 0, 'N'],
  putBack: ['Put back', 0, 0, 0, 0, 'Z'], arrange: ['Arrange all', 0, 0, 0, 0, 'A'],
};
const zoneIcon = id => {
  if (id === 'nextDisplay' || id === 'putBack' || id === 'arrange') return `<span class="zone-icon">${icon({ nextDisplay: 'next', putBack: 'undo', arrange: 'gadgets' }[id], 19)}</span>`;
  const [, x, y, w, h] = ZONES[id];
  return `<svg width="28" height="19" viewBox="0 0 28 19" aria-hidden="true"><rect x=".75" y=".75" width="26.5" height="17.5" rx="3.25" fill="none" stroke="currentColor" stroke-width="1.5" opacity=".55"/><rect x="${3 + x * 22}" y="${3 + y * 13}" width="${w * 22}" height="${h * 13}" rx="1.25" fill="currentColor"/></svg>`;
};

// Drawing and applying looks, shared by the main window and the hidden studio page.
const Studio = {
  // Looks that came with the app as files are checked the same way as any shared look.
  looks() {
    Studio.extra ||= Object.fromEntries(Sill.shared.flatMap(text => { try { const l = LookFile.clean(JSON.parse(text)); return [[`file-${l.name.toLowerCase().replace(/[^a-z0-9]+/g, '-')}`, l]]; } catch { return []; } }));
    return { ...LOOKS, ...Studio.extra, ...Object.fromEntries(Sill.state.myLooks.map(l => [l.id, l])) };
  },
  parts(l) { const p = l.layout || layoutOf(l); return { gadgets: { ...copy(DEFAULTS.gadgets), ...p.gadgets }, positions: { ...copy(DEFAULTS.positions), ...p.positions } }; },
  images(bg) {
    return Sill.screens.map(s => {
      const c = document.createElement('canvas'); c.width = Math.round(s.width * s.scale); c.height = Math.round(s.height * s.scale);
      Backgrounds.paint(c, bg, 2, (s.menuBar || 0) * s.scale);
      const data = c.toDataURL('image/jpeg', .94).split(',')[1]; c.width = c.height = 1;
      return { screen: s.id, data };
    });
  },
  // The whole picture, not the small copy used in lists.
  async ready(bg) { if (bg.kind === 'photo' && !Backgrounds.hasPhoto(bg.photo)) await Backgrounds.setPhoto(await Sill.call('photo', { id: bg.photo || '' }), false, bg.photo); },
  async setBackground(bg) {
    await Studio.ready(bg); await Sill.call('setBackground', { images: Studio.images(bg) });
    if (JSON.stringify(Sill.state.background) !== JSON.stringify(bg)) await Sill.patch({ background: copy(bg) });
  },
  async apply(id, include = { background: true, layout: true, mac: true }) {
    const l = Studio.looks()[id]; if (!l) throw new Error('That look is gone');
    const look = copy(l), p = Studio.parts(look);
    if (include.background) await Studio.setBackground(look.background);
    const changes = { look: id, style: look.style, gadgetsHidden: false };
    if (include.layout) Object.assign(changes, { gadgets: p.gadgets, positions: p.positions, clock: { ...Sill.state.clock, kind: look.clock } });
    await Sill.patch(changes);
    if (include.mac) await Sill.call('mac', { changes: look.mac });
  },
};

// Shortcuts. The numbers are the Mac's own key codes; names come from the browser's `code`, so any keyboard layout works.
const Keys = (() => {
  const letters = { A: 0, S: 1, D: 2, F: 3, H: 4, G: 5, Z: 6, X: 7, C: 8, V: 9, B: 11, Q: 12, W: 13, E: 14, R: 15, Y: 16, T: 17, O: 31, U: 32, I: 34, P: 35, L: 37, J: 38, K: 40, N: 45, M: 46 };
  const digits = [29, 18, 19, 20, 21, 23, 22, 26, 28, 25], functions = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111];
  const others = { Space: [49, 'Space'], Enter: [36, '↩'], Tab: [48, '⇥'], ArrowLeft: [123, '←'], ArrowRight: [124, '→'], ArrowDown: [125, '↓'], ArrowUp: [126, '↑'], Minus: [27, '-'], Equal: [24, '='], BracketLeft: [33, '['], BracketRight: [30, ']'], Semicolon: [41, ';'], Quote: [39, "'"], Comma: [43, ','], Period: [47, '.'], Slash: [44, '/'], Backslash: [42, '\\'], Backquote: [50, '`'] };
  function find(code) {
    if (/^Key[A-Z]$/.test(code)) return [letters[code[3]], code[3]];
    if (/^Digit\d$/.test(code)) return [digits[code[5]], code[5]];
    if (/^F([1-9]|1[0-2])$/.test(code)) return [functions[code.slice(1) - 1], code];
    return others[code];
  }
  // Returns null while only modifiers are down, and a reason when the keys cannot be a shortcut.
  function read(e) {
    const found = find(e.code); if (!found) return null;
    if (!(e.ctrlKey || e.altKey || e.metaKey) && !/^F\d/.test(e.code)) return { reason: 'Add ⌃, ⌥ or ⌘ to that key' };
    return { key: found[0], mods: (e.metaKey ? 256 : 0) | (e.shiftKey ? 512 : 0) | (e.altKey ? 2048 : 0) | (e.ctrlKey ? 4096 : 0), label: `${e.ctrlKey ? '⌃' : ''}${e.altKey ? '⌥' : ''}${e.shiftKey ? '⇧' : ''}${e.metaKey ? '⌘' : ''}${found[1].length > 1 && !/^F/.test(found[1]) ? ' ' : ''}${found[1]}` };
  }
  function label(action, state) {
    if (action in state.keys) return state.keys[action]?.label || '';
    if (action === 'panel') return '⌥ Space';
    return ZONES[action] && state.windowKeys && (state.windowLetters || ['left', 'right', 'top', 'bottom'].includes(action)) ? (state.windowModifier === 'ctrl-opt-cmd' ? '⌃⌥⌘' : '⌃⌥') + ZONES[action][5] : '';
  }
  return { read, label };
})();

// A small calculator for the side panel. It reads the sum itself and never runs typed text as code.
function calculate(text) {
  if (!/\d/.test(text) || !/[-+*/^×÷%]/.test(text.replace(/^\s*-/, '')) || !/^[\d\s.,+\-*/^×÷%()]+$/.test(text)) return null;
  const parts = text.replace(/,/g, '').replace(/×/g, '*').replace(/÷/g, '/').match(/\d*\.?\d+|[-+*/^%()]/g) || []; let i = 0;
  const atom = () => {
    const t = parts[i++]; let v;
    if (t === '(') { v = sum(); if (parts[i++] !== ')') throw 0; } else if (t === '-') return -power(); else if (t !== undefined && /\d/.test(t)) v = +t; else throw 0;
    while (parts[i] === '%' && !/^[\d(]/.test(parts[i + 1] || '')) { v /= 100; i++; }
    return v;
  };
  const power = () => { const v = atom(); return parts[i] === '^' ? (i++, v ** power()) : v; };
  const product = () => { let v = power(); while (['*', '/', '%'].includes(parts[i])) { const o = parts[i++], w = power(); v = o === '*' ? v * w : o === '/' ? v / w : v % w; } return v; };
  const sum = () => { let v = product(); while (['+', '-'].includes(parts[i])) v = parts[i++] === '+' ? v + product() : v - product(); return v; };
  try { const v = sum(); return i === parts.length && Number.isFinite(v) ? String(+v.toPrecision(12)) : null; } catch { return null; }
}

// Units for the side panel: "10 km to mi", "72f in c", "5 ft to cm".
const Units = (() => {
  // Each kind is measured in one base unit. Names people type come first, then the name shown.
  const kinds = [
    { mm: [.001, 'mm millimeter millimetre'], cm: [.01, 'cm centimeter centimetre'], m: [1, 'm meter metre'], km: [1000, 'km kilometer kilometre'], in: [.0254, 'in inch inches "'], ft: [.3048, "ft foot feet '"], yd: [.9144, 'yd yard'], mi: [1609.344, 'mi mile'] },
    { mg: [1e-6, 'mg milligram'], g: [.001, 'g gram'], kg: [1, 'kg kilo kilogram'], oz: [.028349523125, 'oz ounce'], lb: [.45359237, 'lb pound'] },
    { ml: [.001, 'ml milliliter millilitre'], l: [1, 'l liter litre'], tsp: [.00492892159375, 'tsp teaspoon'], tbsp: [.01478676478125, 'tbsp tablespoon'], cup: [.2365882365, 'cup'], 'fl oz': [.0295735295625, 'floz fl-oz'], pt: [.473176473, 'pt pint'], gal: [3.785411784, 'gal gallon'] },
    { 'km/h': [1 / 3.6, 'km/h kmh kph'], mph: [.44704, 'mph'], 'm/s': [1, 'm/s'], kn: [1852 / 3600, 'kn knot'] },
    { KB: [1e3, 'kb'], MB: [1e6, 'mb'], GB: [1e9, 'gb'], TB: [1e12, 'tb'] },
    { s: [1, 's sec second'], min: [60, 'min minute'], h: [3600, 'h hr hour'], days: [86400, 'day'], weeks: [604800, 'week wk'] },
    { 'm²': [1, 'm2 sqm'], 'ft²': [.09290304, 'ft2 sqft'], ha: [1e4, 'ha hectare'], acres: [4046.8564224, 'acre'], ping: [400 / 121, 'ping'] },
    { '°C': [1, 'c celsius °c', 0], '°F': [5 / 9, 'f fahrenheit °f', 32], K: [1, 'k kelvin', 273.15] },
  ];
  const find = word => { const w = word.toLowerCase(), one = w.replace(/s$/, ''); for (const kind of kinds) for (const [name, [size, names, zero = 0]] of Object.entries(kind)) if (names.split(' ').some(n => n === w || (n.length > 1 && n === one))) return { kind, name, size, zero }; return null; };
  return text => {
    const m = text.trim().match(/^(-?[\d,]*\.?\d+)\s*(\S+?)\s+(?:to|in|as)\s+(\S+)$/i); if (!m) return null;
    const from = find(m[2]), to = find(m[3]), n = +m[1].replace(/,/g, ''); if (!from || !to || from.kind !== to.kind || !Number.isFinite(n)) return null;
    const v = (n - from.zero) * from.size / to.size + to.zero;
    // Six figures are plenty, and tiny results keep their digits.
    return `${+v.toPrecision(6)} ${to.name}`;
  };
})();

const ENGINES = { google: ['Google', 'https://www.google.com/search?q=%s'], duck: ['DuckDuckGo', 'https://duckduckgo.com/?q=%s'], bing: ['Bing', 'https://www.bing.com/search?q=%s'], ecosia: ['Ecosia', 'https://www.ecosia.org/search?q=%s'] };
// Turns what someone typed into a web address, or null when it is not one.
function webAddress(text) {
  const full = /^https?:\/\//i.test(text) ? text : `https://${text}`;
  if (/\s/.test(text) || !/^https?:\/\/([a-z0-9-]+\.)+[a-z]{2,}(:\d+)?([/?#]|$)/i.test(full)) return null;
  try { return new URL(full.replaceAll('%s', 'SILLQUERY')).href.replaceAll('SILLQUERY', '%s'); } catch { return null; }
}
const dayKey = d => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
// How many days in a row, counting back from today, or from yesterday while today is still open.
function streak(days, now = new Date()) {
  const done = new Set(days), at = new Date(now.getFullYear(), now.getMonth(), now.getDate(), 12); let n = 0;
  if (!done.has(dayKey(at))) at.setDate(at.getDate() - 1);
  while (done.has(dayKey(at))) { n++; at.setDate(at.getDate() - 1); }
  return n;
}

// Is version b newer than version a? Compares number by number, so 2.10 comes after 2.9.
function newer(a, b) {
  const x = String(a).replace(/^v/, '').split('.').map(Number), y = String(b).replace(/^v/, '').split('.').map(Number);
  for (let i = 0; i < Math.max(x.length, y.length); i++) if ((x[i] || 0) !== (y[i] || 0)) return (y[i] || 0) > (x[i] || 0);
  return false;
}
// The same rule the desktop uses to line gadgets up while you drag them, for the small copy. Returns the nudge and where the guides go.
function lineUp(card, others, area, reach = 7, gap = 14) {
  const mid = (a, b) => (a + b) / 2, x = [[mid(area.left, area.right) - mid(card.left, card.right), mid(area.left, area.right)]], y = [[mid(area.top, area.bottom) - mid(card.top, card.bottom), mid(area.top, area.bottom)]];
  for (const o of others) {
    x.push([o.left - card.left, o.left], [o.right - card.right, o.right], [mid(o.left, o.right) - mid(card.left, card.right), mid(o.left, o.right)]);
    y.push([o.top - card.top, o.top], [o.bottom - card.bottom, o.bottom], [mid(o.top, o.bottom) - mid(card.top, card.bottom), mid(o.top, o.bottom)]);
    if (card.top < o.bottom && card.bottom > o.top) x.push([o.right + gap - card.left, null], [o.left - gap - card.right, null]);
    if (card.left < o.right && card.right > o.left) y.push([o.bottom + gap - card.top, null], [o.top - gap - card.bottom, null]);
  }
  const near = all => all.filter(([d]) => Math.abs(d) <= reach).sort((a, b) => Math.abs(a[0]) - Math.abs(b[0]))[0];
  const [dx, atX] = near(x) || [0, null], [dy, atY] = near(y) || [0, null];
  return { dx, dy, atX, atY };
}

// What the island starts with: the tools most people reach for, then their own apps.
const firstTiles = api => {
  const apps = (api.state.pins.length ? api.state.pins : api.dock).filter(a => a.path !== api.lyricBar).slice(0, 8).map(a => ({ k: 'app', name: a.name, path: a.path })), room = api.lyricBar ? 2 : 5;
  const quick = ['focus', 'dark', 'color', 'standby', 'awake'].slice(0, room).map(id => ({ k: 'do', id }));
  return [{ k: 'music' }, { k: 'volume' }, { k: 'timer' }, { k: 'calc' }, ...(api.lyricBar ? [{ k: 'lyrics' }] : []), ...quick, { k: 'shelf' }, { k: 'do', id: 'hideOthers' }, ...apps];
};

// One press for a whole situation. These are ready to use, and every part of them can be changed.
const Routines = (() => {
  const plain = { look: '', tone: '', apps: [], sites: [], arrangement: '', shortcut: '', hide: false, focus: false, awake: false, closes: false, minutes: 0, when: { kind: 'hand', at: '09:00', days: [1, 2, 3, 4, 5], app: null } };
  const READY = {
    study: { name: 'Study', note: 'Focus for 50 minutes, and the rest steps back', hide: true, focus: true, awake: true, minutes: 50 },
    work: { name: 'Work', note: 'Your apps and websites, all at once', hide: true, awake: true, look: 'graphite' },
    relax: { name: 'Relax', note: 'A calm look, and nothing else in the way', hide: true, look: 'sea' },
    present: { name: 'Present', note: 'The Mac stays awake while another display is on', hide: true, awake: true, when: { kind: 'display' } },
    night: { name: 'Night', note: 'Dark from eleven in the evening', tone: 'dark', when: { kind: 'time', at: '23:00', days: [0, 1, 2, 3, 4, 5, 6] } },
  };
  const full = r => ({ ...plain, ...r, when: { ...plain.when, ...r.when } });
  const make = key => { const { note, ...r } = READY[key] || { name: 'New Routine' }; return full({ ...copy(r), id: `r${Date.now().toString(36)}${Math.floor(Math.random() * 1296).toString(36)}`, glyph: READY[key] ? key : 'routines', kind: READY[key] ? key : '' }); };
  const now = () => Sill.state.routine && Sill.state.routines.find(r => r.id === Sill.state.routine.id);
  const clock = end => { const m = Math.max(1, Math.ceil((end - Date.now()) / 6e4)); return m >= 60 ? `${Math.floor(m / 60)} h ${m % 60} min left` : `${m} min left`; };
  const press = id => now()?.id === id ? { cmd: 'endRoutine' } : { cmd: 'startRoutine', args: { id } };
  /// Everything that is on at this moment, each with its way to stop. Parts of a routine are not listed a second time.
  function running() {
    const s = Sill.state, m = Sill.mac, r = now(), out = [];
    if (s.routine) out.push({ id: 'routine', glyph: r?.glyph || 'routines', name: s.routine.name, note: s.routine.until ? clock(s.routine.until) : 'Until you stop it', cmd: 'endRoutine', longer: !!s.routine.until });
    if (m.focus && !r?.focus) out.push({ id: 'focus', glyph: 'focus', name: 'Focus', note: 'One app at a time', cmd: 'focus', args: { on: false } });
    if (s.timer?.end > Date.now()) out.push({ id: 'timer', glyph: 'timer', name: 'Timer', note: clock(s.timer.end), cmd: 'timer', args: {} });
    if (m.awake && !r?.awake) out.push({ id: 'awake', glyph: 'awake', name: 'Keep Awake', note: 'The Mac does not sleep', cmd: 'awake', args: { on: false } });
    if (m.clean) out.push({ id: 'clean', glyph: 'clean', name: 'Clean Desktop', note: 'Your files are hidden', cmd: 'clean' });
    return out;
  }
  /// What it does, in one line.
  const says = r => { const t = parts(r); return t[0].toUpperCase() + t.slice(1); };
  function parts(r) {
    const n = r.apps.length, w = r.sites.length, look = r.look && Studio.looks()[r.look]?.name;
    return [look, r.tone && !r.look && `${r.tone === 'dark' ? 'Dark' : 'Light'} Mode`, n && `${n} ${n === 1 ? 'app' : 'apps'}`, w && `${w} ${w === 1 ? 'website' : 'websites'}`, r.hide && 'hides the rest', r.focus && 'Focus', r.minutes && `${r.minutes} min`].filter(Boolean).join(', ') || 'Nothing yet';
  }
  return { READY, make, full, now, press, running, says };
})();
