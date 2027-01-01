// Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
// The main window: a small live copy of the desktop, with the controls around it.
(async () => {
  await Sill.start();
  const S = Sill.state;
  const SECTIONS = { home: 'Home', looks: 'Looks', daynight: 'Day & Night', background: 'Background', icons: 'App Icons', folders: 'Folders', gadgets: 'Gadgets', island: 'Island', apps: 'Apps', claude: 'Claude', files: 'Files', dockorder: 'Dock Order', groups: 'App Groups', windows: 'Windows', panel: 'Side Panel', focus: 'Focus', breaks: 'Breaks', standby: 'Stand By', dock: 'Dock', desktop: 'Desktop', restore: 'Restore' };
  // What the sidebar shows. A page with more than one part has tabs at its top.
  const NAV = [['', ['home']], ['Style', ['looks', 'daynight'], ['background'], ['icons', 'folders'], ['gadgets']], ['Notch', ['island', 'apps'], ['claude']], ['Order', ['files', 'dockorder', 'groups'], ['windows', 'panel'], ['focus', 'breaks', 'standby']], ['Mac', ['dock', 'desktop', 'restore']]];
  const NAMES = { files: 'Organize', dock: 'Mac' }, GLYPHS = { icons: 'appicons' };
  const pageOf = id => NAV.flatMap(([, ...pages]) => pages).find(p => p.includes(id)) || ['home'];
  let section = 'home', lookId = S.look || 'sea', chosen = 'clock', zone = 'left', places = null, busy = false;
  let running = [], minutes = 25, recording = null, update = '', fresh = false, arrangement = null, plan = null, skipped = new Set();
  let everyApp = [], tileWords = '', pulled = null, appPath = '', menuWords = '';
  const menusOf = new Map();
  let iconApps = [], iconWork = '', way = { place: 'desktop', by: 'kind', days: 0 }, order = 'color', groupId = '', words = '';
  const inApps = () => section === 'apps' || section === 'claude';
  const include = { background: true, layout: true, mac: true };
  let draft = copy(S.background || LOOKS.sea.background);
  if (await Backgrounds.setPhoto(await Sill.call('photo'))) { /* An earlier picture is ready to use again. */ }

  // The desktop reads these from the saved file, so the starting layout has to be in it.
  if (!Sill.saved.positions) Sill.patch({ positions: S.positions, gadgets: S.gadgets, style: S.style });
  let mine = null;
  if (!S.background && await Backgrounds.setPhoto(await Sill.call('currentPicture').catch(() => null), true)) mine = { kind: 'desktop', colors: Backgrounds.photoColors(true), seed: 1, dim: 0, blur: 0, grain: 0 };

  if (S.gadgets.photo.on) await Gadgets.loadFrame().catch(() => {});
  const allLooks = Studio.looks, parts = Studio.parts;
  const currentLook = () => allLooks()[lookId] || LOOKS.sea;

  // ---- Small building blocks ----
  const row = (label, control, note = '') => `<label class="row"><span>${label}${note ? `<small>${note}</small>` : ''}</span>${control}</label>`;
  const toggle = (id, label, on, note = '') => row(label, `<input type="checkbox" class="switch" data-set="${id}"${on ? ' checked' : ''}>`, note);
  const slider = (id, label, value, min, max, step, show) => `<label class="row slide"><span>${label}</span><input type="range" data-set="${id}" min="${min}" max="${max}" step="${step}" value="${value}" style="--fill:${(value - min) / (max - min)}"><output>${show(value)}</output></label>`;
  const choice = (id, label, value, options) => `<div class="row choice" role="group" aria-label="${label}"><span class="legend">${label}</span><div>${options.map(([v, text, css = '']) => `<label${css ? ` style="${css}"` : ''}><input type="radio" name="${id}" data-set="${id}" value="${v}"${String(v) === String(value) ? ' checked' : ''}><span>${text}</span></label>`).join('')}</div></div>`;
  const keyButton = action => `<button class="keys${recording === action ? ' on' : ''}" data-record="${esc(action)}" title="Click, then press the keys. Delete clears it." aria-label="Shortcut">${recording === action ? 'Press keys…' : esc(Keys.label(action, S)) || 'Set'}</button>`;
  const group = (...rows) => `<div class="group">${rows.join('')}</div>`;
  const percent = v => `${Math.round(v * 100)}%`;
  let toastTimer;
  function toast(text) { const t = $('#toast'); t.textContent = text; t.classList.add('show'); clearTimeout(toastTimer); toastTimer = setTimeout(() => t.classList.remove('show'), 4200); }
  const attempt = async run => { try { return await run(); } catch (e) { toast(e.message); } };

  // ---- The small desktop ----
  function view() {
    if (section === 'looks' || (section === 'home' && lookId !== (S.look || 'sea'))) { const l = currentLook(), p = parts(l); return { background: l.background, style: l.style, gadgets: p.gadgets, positions: p.positions, clock: { ...S.clock, kind: l.clock } }; }
    if (['icons', 'dockorder', 'groups', 'files'].includes(section)) return { background: S.background || mine || draft, style: S.style, gadgets: Object.fromEntries(Object.keys(GADGETS).map(id => [id, { on: false }])), positions: S.positions, clock: S.clock };
    if (section === 'island') return { background: S.background || mine || draft, style: S.style, gadgets: Object.fromEntries(Object.keys(GADGETS).map(id => [id, { on: false }])), positions: S.positions, clock: S.clock };
    return { background: section === 'background' ? draft : S.background || mine || draft, style: S.style, gadgets: S.gadgets, positions: S.positions, clock: S.clock };
  }
  const chosenLook = part => allLooks()[S.dayNight[part]] || LOOKS[part === 'day' ? 'dunes' : 'sea'];
  function paintStage(paper, bg, bar) {
    if (section !== 'daynight') { Backgrounds.paint(paper, bg, 1, bar); return; }
    const night = document.createElement('canvas'); night.width = paper.width; night.height = paper.height;
    Backgrounds.paint(paper, chosenLook('day').background); Backgrounds.paint(night, chosenLook('night').background);
    const c = paper.getContext('2d'), w = paper.width, h = paper.height, lean = h * .16;
    c.save(); c.beginPath(); c.moveTo(w / 2 + lean, 0); c.lineTo(w, 0); c.lineTo(w, h); c.lineTo(w / 2 - lean, h); c.closePath(); c.clip(); c.drawImage(night, 0, 0); c.restore();
  }
  let painted = '', shownKind = '', ambientTimer;
  // The room around the small display takes its light from the background.
  function ambient() {
    const c = document.createElement('canvas'); c.width = 32; c.height = 20; const x = c.getContext('2d'); x.drawImage($('#paper'), 0, 0, 32, 20);
    const layers = $$('#ambient i'), next = layers.find(l => !l.classList.contains('on')) || layers[0]; next.style.backgroundImage = `url(${c.toDataURL()})`;
    layers.forEach(l => l.classList.toggle('on', l === next));
  }
  function stage() {
    const showFolder = section === 'folders'; $('#stage').hidden = showFolder; $('#folder').hidden = !showFolder;
    if (showFolder) { drawFolder(); return; }
    const screen = Sill.screens[0] || { width: 1512, height: 982 }, area = $('#stageArea').getBoundingClientRect(), box = $('#stage');
    const scale = Math.min((area.width - 64) / screen.width, (area.height - 40) / screen.height);
    const w = Math.round(screen.width * scale), h = Math.round(screen.height * scale), v = view(), paper = $('#paper');
    box.style.width = `${w}px`; box.style.height = `${h}px`;
    const key = JSON.stringify([w, h, v.background, Backgrounds.hasPhoto(), section === 'daynight' && [chosenLook('day').background, chosenLook('night').background]]);
    if (key !== painted) {
      const kind = v.background.kind + v.background.colors + v.background.seed, old = $('#old');
      if (painted && kind !== shownKind && paper.width) { old.width = paper.width; old.height = paper.height; old.getContext('2d').drawImage(paper, 0, 0); old.getAnimations().forEach(a => a.cancel()); old.animate([{ opacity: 1 }, { opacity: 0 }], { duration: matchMedia('(prefers-reduced-motion: reduce)').matches ? 1 : 420, easing: 'ease-out' }); }
      shownKind = kind; clearTimeout(ambientTimer); ambientTimer = setTimeout(ambient, 40); painted = key; const d = window.devicePixelRatio || 1; paper.width = w * d; paper.height = h * d; paintStage(paper, v.background, 30 * scale * d); }

    const desk = $('#onDesk'), mac = Sill.mac, dockAt = mac.dockPosition || 'bottom', dockWide = mac.dockHide ? 0 : (mac.dockSize || 48) + 22;
    // The island is small, so its section looks closer at the top of the screen.
    const zoom = section === 'island' || inApps() ? Math.max(1, w / (764 * scale)) : 1;
    paper.style.transform = zoom > 1 ? `scale(${zoom})` : ''; paper.style.transformOrigin = '50% 0';
    desk.style.cssText = `width:${screen.width}px;height:${screen.height}px;transform:translateX(${(w - screen.width * scale * zoom) / 2}px) scale(${scale * zoom})`;
    const free = { left: dockAt === 'left' ? dockWide : 0, right: dockAt === 'right' ? dockWide : 0, bottom: dockAt === 'bottom' ? dockWide : 0, top: 30 };
    const room = { w: screen.width - free.left - free.right, h: screen.height - free.top - free.bottom };
    $$('.mini', desk).forEach(m => { if (!v.gadgets[m.dataset.id]?.on) m.remove(); });
    const shown = { ...S, ...v };
    for (const id of Object.keys(GADGETS)) {
      if (!v.gadgets[id].on) continue;
      let m = $(`.mini[data-id=${id}]`, desk);
      if (!m) { m = document.createElement('div'); m.className = 'mini'; m.dataset.id = id; m.innerHTML = `<section class="gadget g-${id}" inert></section>`; desk.append(m); }
      m.classList.toggle('chosen', section === 'gadgets' && chosen === id);
      const g = m.firstChild; applyTheme(g, v.style, v.background, v.gadgets[id].bare); g.style.zoom = v.gadgets[id].size || 1; Gadgets.render(id, g, shown);
      if (m.dataset.held) continue;
      const p = v.positions[id];
      m.style.left = `${free.left + p.x * Math.max(0, room.w - m.offsetWidth)}px`; m.style.top = `${free.top + p.y * Math.max(0, room.h - m.offsetHeight)}px`;
    }
    let extra = $('.extras', desk); if (!extra) { extra = document.createElement('div'); extra.className = 'extras'; desk.append(extra); }
    const zoomed = section === 'icons' || section === 'dockorder', size = zoomed ? Math.min(104, (screen.width - 120) / Math.max(1, Sill.dock.length)) : mac.dockSize || 48, shownDock = section === 'dockorder' ? ordered() : Sill.dock, tiles = shownDock.map(a => `<i data-icon="${esc(a.path)}"></i>`).join(''), now = new Date();
    let html = `<div class="mini-bar"><b>Finder</b><span>File</span><span>Edit</span><span>View</span><span>Go</span><span>Window</span><span>Help</span><time>${now.toLocaleDateString('en-GB', { weekday: 'short', day: 'numeric', month: 'short' })}&ensp;${now.toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit' })}</time></div><div class="mini-dock at-${dockAt}${mac.dockHide || !tiles ? ' hidden' : ''}" style="--size:${size}px">${tiles}</div>`;
    const outline = arrangement && S.workspaces.find(w => w.id === arrangement);
    if (section === 'windows' && outline) html += outline.windows.map(w => `<div class="mini-window" style="left:${free.left + w.x * room.w}px;top:${free.top + w.y * room.h}px;width:${w.w * room.w}px;height:${w.h * room.h}px"><b><i></i><i></i><i></i></b><em>${esc(w.app)}</em></div>`).join('');
    else if (section === 'windows') {
      const cells = zone === 'arrange' ? [[0, 0], [.5, 0], [0, .5], [.5, .5]] : [null];
      for (const cell of cells) {
      let gap = S.windowGap, z = ZONES[zone], x = z[1], y = z[2], loose = zone === 'nextDisplay' || zone === 'putBack', ww = loose ? .6 : z[3], hh = loose ? .7 : z[4];
      if (loose) { x = .2; y = .15; }
      if (cell) { [x, y] = cell; ww = hh = .5; }
      const iw = room.w - gap, ih = room.h - gap;
      html += `<div class="mini-window" style="left:${free.left + gap + x * iw}px;top:${free.top + gap + y * ih}px;width:${ww * iw - gap}px;height:${hh * ih - gap}px"><b><i></i><i></i><i></i></b></div>`;
      }
    }
    if (section === 'focus') {
      const f = S.focus, win = (x, y, w, h, extra) => `<div class="mini-window" style="left:${free.left + x * room.w}px;top:${free.top + y * room.h}px;width:${w * room.w}px;height:${h * room.h}px;${extra}"><b><i></i><i></i><i></i></b></div>`;
      html += `${win(.04, .06, .46, .6, `transition:opacity .25s;opacity:${f.hide ? 0 : 1}`)}${win(.5, .3, .46, .62, `transition:opacity .25s;opacity:${f.hide ? 0 : 1}`)}<div class="mini-shade" style="opacity:${f.dim ? f.level : 0}"></div>${win(.21, .12, .58, .74, '')}`;
    }
    if (section === 'breaks') html += '<div class="mini-rest"><div class="rest" inert></div></div>';
    if (section === 'standby') html += '<div class="mini-rest"><div class="stand" inert></div></div>';
    if (section === 'island' || inApps()) html += '<div class="mini-island"></div>';
    if (section === 'panel') html += `<div class="mini-panel on-${S.panelSide}" style="top:${free.top + 12}px;bottom:${free.bottom + 12}px;${S.panelSide}:${free[S.panelSide] + 12}px"><aside class="panel" inert></aside></div>`;
    if (section === 'icons') html += `<!--${[S.icons.scope, S.icons.tone, iconColor(), [...wanted]].join()}-->`;
    if (extra._html !== html) { extra._html = html; extra.innerHTML = html; dockIcons(extra); }
    const isle = $('.mini-island', extra); if (isle) drawIsland(isle);
    const p = $('.panel', extra); if (p) Panel.render(p);
    const stand = $('.stand', extra); if (stand) Stand.render(stand, S, v.background);
    const rest = $('.rest', extra), restKey = JSON.stringify([v.background, v.style.face, S.breaks.length]); if (rest && rest._key !== restKey) { rest._key = restKey; Rest.render(rest, 0, v.background); }
    desk.classList.toggle('arranging', section === 'gadgets');
    return { scale, free, room };
  }

  // ---- The island's tiles: drag to move, click the cross to remove ----
  function drawIsland(box) {
    const app = inApps() && thisApp(), glow = app && appGlow(app.path);
    box.classList.toggle('open', inApps()); box.parentElement.classList.toggle('glowing', !!glow); if (glow) box.parentElement.style.setProperty('--glow', glow);
    Island.render(box, app ? { ...S, island: { ...S.island, show: 'app', app } } : S, Gadgets.facts(), { top: 30 });
    if (app || S.island.show === 'app') { $$('.i-remove', box).forEach(n => n.remove()); return; }
    for (const tile of $$('[data-tile]', box)) {
      tile.classList.toggle('pulled', pulled?.key === tile.dataset.tile);
      if (!$('.i-remove', tile)) tile.insertAdjacentHTML('beforeend', `<button class="i-remove" data-untile="${esc(tile.dataset.tile)}" aria-label="Remove">${icon('x', 12)}</button>`);
    }
  }
  const tilesNow = () => Island.items(S);
  const setTiles = items => Sill.patch({ island: Island.withItems(S, items) });

  // ---- Apps: each one has its own buttons and its own glow ----
  const claudeApp = () => ({ name: 'Claude', path: Sill.claude.path || 'claude' }), isClaude = path => path === claudeApp().path, NEWS = '#5ac8fa';
  const nameOf = path => (path.split('/').pop() || 'App').replace(/\.app$/, '');
  function appsHere() {
    const all = [claudeApp(), ...(Sill.lyricBar ? [{ name: 'LyricBar', path: Sill.lyricBar }] : []), ...Object.entries(S.apps).map(([path, a]) => ({ name: a.name || nameOf(path), path })), ...S.pins, ...Sill.dock], seen = new Set();
    return all.filter(a => a.path && (section !== 'apps' || !isClaude(a.path)) && !seen.has(a.path) && seen.add(a.path)).slice(0, 24).map(a => ({ name: a.name, path: a.path }));
  }
  const thisApp = () => section === 'claude' ? claudeApp() : appsHere().find(a => a.path === appPath) || appsHere()[0];
  // Claude's glow in the preview is the real one. While a color is chosen or tried, it shows that instead for a moment.
  let sampled = '', sampleEnds;
  const sample = color => { sampled = color; clearTimeout(sampleEnds); sampleEnds = setTimeout(() => { sampled = ''; stage(); strip(); }, 4000); stage(); };
  const claudeGlow = () => {
    if (sampled) return sampled; const c = S.claude, now = (Sill.claude.sessions || []).map(x => x.state); if (!c.on && !c.chats) return '';
    return now.some(x => x === 'asking' || x === 'stopped') ? c.askGlow ? c.askColor : '' : now.includes('done') && c.doneGlow ? c.doneColor : '';
  };
  const appGlow = path => isClaude(path) ? claudeGlow() : S.apps[path]?.glow ? S.apps[path].color || NEWS : '';
  const setApp = changes => { const a = thisApp(); return Sill.patch({ apps: { ...S.apps, [a.path]: { ...S.apps[a.path], name: a.name, ...changes } } }); };
  async function loadMenus() {
    const { path } = thisApp(); if (!Sill.mac.windowsAllowed || path === 'claude') return;
    try { menusOf.set(path, await Sill.call('menus', { path })); } catch (e) { menusOf.set(path, e.message); }
    if (inApps() && thisApp().path === path && $('#menuFound')) $('#menuFound').innerHTML = menuList();
  }
  const foundMenus = () => {
    const { path } = thisApp(), all = menusOf.get(path), q = menuWords.trim().toLowerCase(), have = new Set((S.apps[path]?.commands || []).map(c => c.join('\n')));
    return Array.isArray(all) ? all.filter(c => !have.has(c.join('\n')) && (!q || c.join(' ').toLowerCase().includes(q))).sort((a, b) => q ? b.at(-1).toLowerCase().startsWith(q) - a.at(-1).toLowerCase().startsWith(q) : 0).slice(0, q ? 12 : 6) : [];
  };
  function menuList() {
    const all = menusOf.get(thisApp().path); if (!all) return '<p class="row">Reading its menus…</p>';
    if (typeof all === 'string') return `<div class="row"><span>${esc(all)}</span><button class="plain" data-menus>Try Again</button></div>`;
    const f = foundMenus(); return f.length ? `<ul class="places">${f.map((c, i) => `<li><button data-add-menu="${i}">${esc(c.at(-1))}<small>${esc(c.slice(0, -1).join(', '))}</small></button></li>`).join('')}</ul>` : '<p class="row">No command by that name</p>';
  }
  // Whether anything has arrived yet, in plain words.
  const codeWord = () => { const at = Sill.claude.heard, m = Math.round((Date.now() - at) / 6e4); return !at ? 'Connected. Send it a message to see it here' : `Connected, last heard ${m < 1 ? 'just now' : m < 60 ? `${m} min ago` : m < 1440 ? `${Math.round(m / 60)} h ago` : 'over a day ago'}`; };
  const tileOf = id => { const [k, ...rest] = id.split(':'), own = rest.join(':'); return own ? { k, id: own } : { k }; };
  $('#onDesk').addEventListener('pointerdown', e => {
    const tile = e.target.closest('.mini-island [data-tile]'); if (!tile || section !== 'island' || S.island.show === 'app' || e.target.closest('.i-remove') || e.button) return;
    pulled = { key: tile.dataset.tile, over: tile.dataset.tile, moved: false }; $('#onDesk').setPointerCapture(e.pointerId); drawIsland(tile.closest('.mini-island'));
  });
  $('#onDesk').addEventListener('pointermove', e => {
    if (!pulled) return;
    const over = document.elementsFromPoint(e.clientX, e.clientY).map(n => n.closest('.mini-island [data-tile]')).find(Boolean)?.dataset.tile;
    // Wait for the pointer to reach another tile, so two of different sizes do not keep trading places.
    if (!over || over === pulled.over) return; pulled.over = over; if (over === pulled.key) return;
    const items = [...tilesNow()], from = items.findIndex(t => Island.key(t) === pulled.key), to = items.findIndex(t => Island.key(t) === over);
    items.splice(to, 0, items.splice(from, 1)[0]); S.island = Island.withItems(S, items); pulled.moved = true; drawIsland($('.mini-island'));
    const under = document.elementsFromPoint(e.clientX, e.clientY).map(n => n.closest('.mini-island [data-tile]')).find(Boolean)?.dataset.tile; pulled.over = under || pulled.over;
  });
  const letTileGo = () => { if (!pulled) return; const { moved } = pulled; pulled = null; if (moved) setTiles(tilesNow()); else stage(); };
  $('#onDesk').addEventListener('pointerup', letTileGo); $('#onDesk').addEventListener('pointercancel', letTileGo);
  function foundTiles() {
    const q = tileWords.trim().toLowerCase(); if (!q) return [];
    const have = new Set(tilesNow().map(Island.key)), hit = n => n.toLowerCase().includes(q), first = n => n.toLowerCase().startsWith(q) ? 0 : 1, address = webAddress(tileWords.trim());
    const out = [...everyApp.filter(a => hit(a.name)).map(a => ({ k: 'app', name: a.name, path: a.path })), ...S.links.filter(l => hit(l.name)).map(l => ({ k: 'link', name: l.name, url: l.url.includes('%s') ? new URL(l.url.replaceAll('%s', '')).origin : l.url }))].sort((a, b) => first(a.name) - first(b.name));
    out.push(...(Sill.shortcuts || []).filter(hit).slice(0, 4).map(n => ({ k: 'shortcut', id: n, name: n })));
    if (address) out.push({ k: 'link', name: new URL(address).hostname.replace(/^www\./, ''), url: address });
    if (inApps()) return out.filter(t => t.k === 'app').slice(0, 6);
    return out.filter(t => !have.has(Island.key(t))).slice(0, 6);
  }
  const foundList = () => { const found = foundTiles(); return tileWords.trim() ? found.length ? `<ul class="places">${found.map((t, i) => `<li><button data-add-tile="${i}">${esc(t.name)}<small>${t.k === 'app' ? 'App' : t.k === 'shortcut' ? 'Shortcut' : 'Website'}</small></button></li>`).join('')}</ul>` : '<p class="row">Nothing by that name, or it is already there</p>' : ''; };

  const dockPictures = new Map();
  async function dockIcons(root) {
    for (const spot of $$('.mini-dock i, .app-icon', root)) {
      const path = spot.dataset.icon;
      if (section === 'icons') { iconPreview(path).then(url => { if (url && spot.isConnected) spot.style.backgroundImage = `url(${url})`; }); continue; }
      if (!dockPictures.has(path)) dockPictures.set(path, await Sill.call('icon', { path }).catch(() => null));
      if (dockPictures.get(path)) spot.style.backgroundImage = `url(${dockPictures.get(path)})`;
    }
  }

  // ---- App icons in the color of the background ----
  const sources = new Map(), tinted = new Map();
  const source = path => { if (!sources.has(path)) sources.set(path, Sill.call('iconPicture', { path }).then(async data => { const i = new Image(); i.src = data; await i.decode(); return i; }).catch(() => null)); return sources.get(path); };
  const iconColor = () => S.icons.color || backgroundColor();
  /// The color the background has as a whole, a little stronger, so that it does not turn to gray. A gray background stays gray.
  const seenColors = new Map();
  function backgroundColor(bg = S.background || mine || draft) {
    const key = JSON.stringify([bg.kind, bg.colors, bg.seed, Backgrounds.hasPhoto()]); if (seenColors.has(key)) return seenColors.get(key);
    const c = document.createElement('canvas'); c.width = 64; c.height = 40; Backgrounds.paint(c, bg); const d = c.getContext('2d').getImageData(0, 0, 64, 40).data, sum = [0, 0, 0]; let all = 0;
    for (let i = 0; i < d.length; i += 4) { const hi = Math.max(d[i], d[i + 1], d[i + 2]), w = .15 + (hi - Math.min(d[i], d[i + 1], d[i + 2])) / 255 + hi / 510; all += w; for (let k = 0; k < 3; k++) sum[k] += d[i + k] * w; }
    const v = sum.map(x => x / all), mean = (v[0] + v[1] + v[2]) / 3, out = `#${v.map(x => Math.round(Math.max(0, Math.min(255, mean + (x - mean) * 1.35))).toString(16).padStart(2, '0')).join('')}`;
    seenColors.set(key, out); return out;
  }
  const wanted = new Set(S.icons.painted);
  const sealed = path => path.startsWith('/System/');
  async function iconPreview(path) {
    const { scope, tone } = S.icons, on = scope === 'all' ? tone !== 'own' : wanted.has(path) && !sealed(path), image = await source(path); if (!image) return null; if (!on) return image.src;
    const key = [path, tone, iconColor()].join(); if (!tinted.has(key)) tinted.set(key, (tone === 'clear' ? Paint.clear(image, 'dark', 256) : Paint.app(image, iconColor(), tone === 'light' ? 'light' : 'dark', 256)).toDataURL());
    return tinted.get(key);
  }
  async function loadIconApps() { iconApps = await Sill.call('iconApps').catch(() => []); if (['icons', 'dockorder', 'groups'].includes(section)) { strip(); controls(); stage(); } }
  const numbers = hex => [1, 3, 5].map(i => (parseInt(hex.slice(i, i + 2), 16) / 255).toFixed(4)).join(' ') + ' 1.0';
  async function applyIcons(quiet) {
    const { scope, tone } = S.icons, color = iconColor(); iconWork = 'Coloring…'; controls();
    try {
      if (scope === 'all') {
        if (S.icons.painted.length) { await Sill.call('clearIcons', { paths: S.icons.painted }); await Sill.patch({ icons: { ...S.icons, painted: [] } }); wanted.clear(); }
        const style = { dark: 'TintedDark', light: 'TintedLight', clear: 'ClearDark', own: '' }[tone];
        await Sill.call('mac', { changes: { ...(style.startsWith('Tinted') ? { iconTintName: 'Other', iconTint: numbers(color) } : {}), iconStyle: style } });
        if (!quiet) toast(tone === 'own' ? 'Your apps have their own colors again' : 'All icons are in one color now');
        return;
      }
      if (/^(Tinted|Clear)/.test(Sill.mac.iconStyle || '')) await Sill.call('mac', { changes: { iconStyle: '' } });
      const gone = S.icons.painted.filter(p => !wanted.has(p)); if (gone.length) await Sill.call('clearIcons', { paths: gone });
      const done = []; let refused = false;
      for (const path of [...wanted].filter(p => !sealed(p))) {
        const image = await source(path); if (!image) continue;
        try { await Sill.call('paintIcon', { path, data: Paint.app(image, color, tone === 'light' ? 'light' : 'dark', 1024).toDataURL().split(',')[1] }); done.push(path); iconWork = `Coloring ${done.length} of ${wanted.size}…`; controls(); }
        catch (e) { if (e.message === 'permission') { refused = true; break; } throw e; }
      }
      await Sill.patch({ icons: { ...S.icons, painted: done } }); if (done.length || gone.length) await Sill.call('showIcons');
      iconBlocked = refused; if (!quiet) toast(refused ? 'macOS needs your permission first' : done.length === 1 ? '1 icon changed' : `${done.length} icons changed`);
    } finally { iconWork = ''; all(); }
  }
  let iconBlocked = false;
  const followIcons = async () => { if (S.icons.match && S.icons.tone !== 'own') { await Sill.patch({ icons: { ...S.icons, color: '' } }); await applyIcons(true); } };

  // ---- Groups and the order of the Dock ----
  const KINDS = { 'social-networking': 'Social', 'developer-tools': 'Coding', productivity: 'Work', business: 'Work', utilities: 'Tools', music: 'Music and Video', video: 'Music and Video', entertainment: 'Music and Video', photography: 'Creative', 'graphics-design': 'Creative', education: 'Study', reference: 'Study', news: 'Reading', books: 'Reading', finance: 'Money', lifestyle: 'Life', travel: 'Life', 'healthcare-fitness': 'Life', weather: 'Life', games: 'Games' };
  const KNOWN = { 'Google Chrome': 'Web', Safari: 'Web', Firefox: 'Web', Arc: 'Web', 'Microsoft Edge': 'Web', Claude: 'AI', ChatGPT: 'AI', Gemini: 'AI', LINE: 'Social', Messages: 'Social', FaceTime: 'Social', Mail: 'Social', Phone: 'Social', Contacts: 'Social', Discord: 'Social', Slack: 'Social', WhatsApp: 'Social', Telegram: 'Social', Terminal: 'Coding', cmux: 'Coding', iTerm: 'Coding', Cursor: 'Coding', Spotify: 'Music and Video', LyricBar: 'Music and Video', Music: 'Music and Video', TV: 'Music and Video', Podcasts: 'Music and Video', Notes: 'Work', Calendar: 'Work', Reminders: 'Work', Photos: 'Creative', Freeform: 'Creative', Books: 'Reading', News: 'Reading' };
  const kindOf = a => KNOWN[a.name] || KINDS[a.kind] || (/games/.test(a.kind) ? 'Games' : '');
  const factsOf = path => iconApps.find(a => a.path === path) || { name: nameOf(path), path, kind: '' };
  const hues = new Map();
  function ordered() {
    const [finder, ...rest] = Sill.dock, name = (a, b) => a.name.localeCompare(b.name); if (!finder) return [];
    const kinds = ['Web', 'AI', 'Work', 'Study', 'Coding', 'Creative', 'Social', 'Music and Video', 'Reading', 'Life', 'Money', 'Games', 'Tools', ''], rank = a => { const k = kinds.indexOf(kindOf(factsOf(a.path))); return k < 0 || k === kinds.length - 1 ? 99 : k; };
    return [finder, ...[...rest].sort(order === 'name' ? name : order === 'kind' ? (a, b) => rank(a) - rank(b) || name(a, b) : (a, b) => (hues.get(a.path) ?? 50) - (hues.get(b.path) ?? 50))];
  }
  async function loadHues() { for (const a of Sill.dock) if (!hues.has(a.path)) { const i = await source(a.path); hues.set(a.path, i ? Paint.hue(i) : 50); } if (section === 'dockorder') stage(); }
  const group_ = () => S.groups.find(g => g.id === groupId) || S.groups[0];
  const saveGroups = groups => { const there = new Set(groups.map(g => g.id)), items = S.island.items.filter(t => t.k !== 'group' || there.has(t.id)); return Sill.patch({ groups, island: { ...S.island, items: [...items, ...groups.filter(g => !items.some(t => t.k === 'group' && t.id === g.id)).map(g => ({ k: 'group', id: g.id }))] } }); };
  function suggestGroups() {
    const used = new Set(S.groups.flatMap(g => g.apps.map(a => a.path))), sets = new Map(), pinned = new Set(Sill.dock.map(a => a.path));
    for (const a of iconApps) { const k = kindOf(a); if (!k || k === 'Tools' || used.has(a.path) || (a.sealed && !pinned.has(a.path))) continue; if (!sets.has(k)) sets.set(k, []); sets.get(k).push(a); }
    return [...sets].filter(([name, apps]) => apps.length > 1 && !S.groups.some(g => g.name === name)).sort((a, b) => b[1].length - a[1].length).slice(0, 6).map(([name, apps], i) => ({ id: `g${Date.now().toString(36)}${i}`, name, apps: apps.sort((a, b) => pinned.has(b.path) - pinned.has(a.path)).slice(0, 12).map(a => ({ name: a.name, path: a.path })) }));
  }
  async function scan() { plan = await attempt(() => Sill.call('tidyPlan', way)) || null; skipped = new Set(plan?.counts.Other ? ['Other'] : []); if (section === 'files') all(); }

  // ---- Folder colors ----
  const FOLDERS = ['#e07b6a', '#e8a15c', '#e6c565', '#8fb573', '#5fa39b', '#6f9fc8', '#8a86c9', '#c58ab5', '#e9b7b3', '#d9cbb4', '#8d8f96', '#3a3d45'];
  const folder = { color: FOLDERS[4], mark: '' }; let folderBase = null;
  async function loadFolder() {
    const image = new Image(); image.src = await Sill.call('folderIcon'); await image.decode(); folderBase = image;
  }
  // Keeps the shading of the Mac's own folder and swaps its color.
  function tint(canvas, color, mark) {
    const c = canvas.getContext('2d', { willReadFrequently: true }), size = canvas.width; c.clearRect(0, 0, size, size); if (!folderBase) return;
    c.drawImage(folderBase, 0, 0, size, size);
    const image = c.getImageData(0, 0, size, size), d = image.data, to = [1, 3, 5].map(i => parseInt(color.slice(i, i + 2), 16)); let sum = 0, count = 0;
    const light = i => .2126 * d[i] + .7152 * d[i + 1] + .0722 * d[i + 2];
    for (let i = 0; i < d.length; i += 4) if (d[i + 3] > 200) { sum += light(i); count++; }
    const middle = sum / Math.max(1, count);
    for (let i = 0; i < d.length; i += 4) if (d[i + 3]) { const t = light(i) / middle; for (let q = 0; q < 3; q++) d[i + q] = t < 1 ? to[q] * (.25 + .75 * t) : to[q] + (255 - to[q]) * Math.min(1, (t - 1) * 1.1); }
    c.putImageData(image, 0, 0);
    if (mark) { c.font = `600 ${size * .3}px ui-rounded, -apple-system, sans-serif`; c.textAlign = 'center'; c.textBaseline = 'middle'; c.fillStyle = Backgrounds.light(color) > .45 ? 'rgba(0,0,0,.42)' : 'rgba(255,255,255,.7)'; c.fillText(mark, size / 2, size * .57); }
  }
  async function drawFolder() { if (!folderBase) { await attempt(loadFolder); thumbs.clear(); strip(); } tint($('#folder'), folder.color, folder.mark); }

  // Drag gadgets on the small desktop.
  let held = null;
  $('#onDesk').addEventListener('pointerdown', e => {
    const m = e.target.closest('.mini'); if (!m || section !== 'gadgets') return;
    if (chosen !== m.dataset.id) { chosen = m.dataset.id; places = null; strip(); controls(); }
    const g = stage(); held = { m, g, x: e.clientX, y: e.clientY, left: m.offsetLeft, top: m.offsetTop }; m.dataset.held = 1; m.setPointerCapture(e.pointerId);
  });
  $('#onDesk').addEventListener('pointermove', e => {
    if (!held) return; const { m, g } = held;
    const left = Math.min(Math.max(held.left + (e.clientX - held.x) / g.scale, g.free.left), g.free.left + g.room.w - m.offsetWidth);
    const top = Math.min(Math.max(held.top + (e.clientY - held.y) / g.scale, g.free.top), g.free.top + g.room.h - m.offsetHeight);
    const box = (x, y, n) => ({ left: x + 14, top: y + 14, right: x + n.offsetWidth - 14, bottom: y + n.offsetHeight - 14 });
    const near = e.metaKey ? { dx: 0, dy: 0, atX: null, atY: null } : lineUp(box(left, top, m), $$('.mini', $('#onDesk')).filter(n => n !== m).map(n => box(n.offsetLeft, n.offsetTop, n)), { left: g.free.left, top: g.free.top, right: g.free.left + g.room.w, bottom: g.free.top + g.room.h }, 10);
    m.style.left = `${left + near.dx}px`; m.style.top = `${top + near.dy}px`; guides(near);
  });
  function guides({ atX, atY }) {
    let box = $('.guides', $('#onDesk')); if (!box) { box = document.createElement('div'); box.className = 'guides'; $('#onDesk').append(box); }
    box.innerHTML = `${atX == null ? '' : `<i style="left:${atX}px;top:0;bottom:0;width:2px"></i>`}${atY == null ? '' : `<i style="top:${atY}px;left:0;right:0;height:2px"></i>`}`;
  }
  const letGo = () => {
    if (!held) return; guides({}); const { m, g } = held; held = null; delete m.dataset.held;
    const x = (m.offsetLeft - g.free.left) / Math.max(1, g.room.w - m.offsetWidth), y = (m.offsetTop - g.free.top) / Math.max(1, g.room.h - m.offsetHeight);
    Sill.patch({ positions: { ...S.positions, [m.dataset.id]: { x, y } } });
  };
  $('#onDesk').addEventListener('pointerup', letGo); $('#onDesk').addEventListener('pointercancel', letGo);

  // ---- The strip under the desktop ----
  const thumbs = new Map();
  function thumb(bg) {
    const key = JSON.stringify([bg, Backgrounds.hasPhoto()]);
    if (!thumbs.has(key)) { const c = document.createElement('canvas'); c.width = 296; c.height = 186; Backgrounds.paint(c, bg, 2); thumbs.set(key, c.toDataURL('image/jpeg', .88)); }
    return thumbs.get(key);
  }
  const card = (attr, name, picture, on) => `<button class="card" ${attr} aria-pressed="${on}"><img src="${picture}" alt=""><span>${esc(name)}</span></button>`;
  function strip() {
    const box = $('#strip'); let html = '';
    if (section === 'looks' || section === 'home') html = Object.entries(allLooks()).map(([id, l]) => card(`data-look="${esc(id)}"`, l.name, thumb(l.background), id === lookId)).join('');
    if (section === 'background') html = Object.entries(Backgrounds.kinds).map(([id, k]) => id === 'photo' && !Backgrounds.hasPhoto()
      ? `<button class="card empty" data-photo><span class="slot">${icon('image', 24)}</span><span>Your Picture</span></button>`
      : card(`data-kind="${id}"`, k.name, thumb(id === draft.kind ? draft : { kind: id, colors: k.palettes[0], seed: k.seed, blur: 0, dim: 0, grain: 0 }), id === draft.kind)).join('');
    if (section === 'gadgets') html = Object.entries(GADGETS).map(([id, g]) => `<div class="pick${id === chosen ? ' chosen' : ''}"><button data-gadget="${id}" aria-pressed="${id === chosen}">${icon(id, 22)}<span>${g.name}</span></button><input type="checkbox" class="switch" data-set="on:${id}" aria-label="Show ${g.name}"${S.gadgets[id].on ? ' checked' : ''}></div>`).join('');
    if (section === 'apps' || (section === 'island' && S.island.show === 'app')) {
      const apps = inApps(), now = apps ? thisApp().path : S.island.app?.path;
      html = appsHere().map(a => `<button class="adds of-app" data-${apps ? 'app' : 'only'}="${esc(a.path)}" aria-pressed="${a.path === now}" title="${esc(a.name)}">${a.path === 'claude' ? `<span style="height:38px;display:grid;place-items:center">${icon('claude', 26)}</span>` : `<span class="app-icon" data-icon="${esc(a.path)}"></span>`}<span>${esc(a.name)}</span>${appGlow(a.path) ? `<i class="on-dot" style="--dot:${esc(appGlow(a.path))}"></i>` : ''}</button>`).join('');
    } else if (section === 'island') { const have = new Set(tilesNow().map(Island.key)), all = [...Object.keys(Island.TOOLS).filter(k => k !== 'lyrics' || Sill.lyricBar).map(k => ({ k })), ...Object.keys(Island.DOES).map(id => ({ k: 'do', id }))]; html = all.map(t => `<button class="adds" data-tool="${Island.key(t)}" aria-pressed="${have.has(Island.key(t))}">${icon(Island.glyph(t), 21)}<span>${Island.label(t)}</span><i>${icon(have.has(Island.key(t)) ? 'check' : 'plus', 11)}</i></button>`).join(''); }
    if (section === 'folders') html = FOLDERS.map(c => { const key = `folder${c}${!!folderBase}`; if (!thumbs.has(key)) { const t = document.createElement('canvas'); t.width = t.height = 128; tint(t, c, ''); thumbs.set(key, t.toDataURL()); } return `<button class="tinted" data-folder-color="${c}" aria-label="Folder color ${c}" aria-pressed="${c === folder.color}"><img src="${thumbs.get(key)}" alt=""></button>`; }).join('');
    if (section === 'windows') { html = Object.entries(ZONES).map(([id, z]) => `<div class="zone${id === zone ? ' on' : ''}" data-over="${id}"><button data-zone="${id}">${zoneIcon(id)}<span>${z[0]}</span></button>${keyButton(id)}</div>`).join(''); }
    if (section === 'focus') html = running.map(a => `<div class="app"><span class="app-icon" data-icon="${esc(a.path)}"></span><span><b>${esc(a.name)}</b><small>${a.front ? 'In front' : a.hidden ? 'Hidden' : a.idle >= 1 ? `Not used for ${a.idle} min` : 'Open'}</small></span>${S.focus.keep.includes(a.bundle) ? `<button class="plain" data-unkeep="${esc(a.bundle)}">Always Shown</button>` : `<button class="plain" data-keep="${esc(a.bundle)}">Never Hide</button>${a.front ? '' : `<button class="plain" data-act="${a.hidden ? 'show' : 'hide'}" data-pid="${a.pid}">${a.hidden ? 'Show' : 'Hide'}</button>`}`}</div>`).join('');
    if (section === 'files' && plan) html = Object.entries(plan.counts).sort((x, y) => y[1] - x[1]).map(([name, n]) => `<div class="pick"><span class="count">${n}</span><span>${name}</span><input type="checkbox" class="switch" data-set="kind:${name}" aria-label="Sort ${name}"${skipped.has(name) ? '' : ' checked'}></div>`).join('');
    if (section === 'icons' || section === 'groups') {
      const pinned = new Map(Sill.dock.map((a, i) => [a.path, i])), g = group_(), have = new Set(g?.apps.map(a => a.path)), list = [...iconApps].sort((a, b) => (pinned.get(a.path) ?? 999) - (pinned.get(b.path) ?? 999) || a.sealed - b.sealed || a.name.localeCompare(b.name)).slice(0, 80), free = S.icons.scope === 'some';
      html = section === 'groups' && !g ? '' : list.map(a => { const on = section === 'groups' ? have.has(a.path) : free ? wanted.has(a.path) && !a.sealed : S.icons.tone !== 'own', shut = section === 'icons' && free && a.sealed; return `<button class="adds of-app" data-tick="${esc(a.path)}" aria-pressed="${on}" title="${esc(shut ? `macOS does not let ${a.name} change by itself` : a.name)}"${section === 'icons' && (!free || shut) ? ' disabled' : ''}><span class="app-icon" data-icon="${esc(a.path)}"></span><span>${esc(a.name)}</span>${shut ? `<i>${icon('lock', 12)}</i>` : section === 'groups' || free ? `<b class="tick${on ? ' on' : ''}">${on ? icon('check', 11) : ''}</b>` : ''}</button>`; }).join('');
    }
    box.className = `strip strip-${section === 'home' ? 'looks' : ['icons', 'groups'].includes(section) ? 'ticks' : section === 'files' ? 'desktop' : section}`; box.hidden = !html;
    if (box._html !== html) { const x = box.scrollLeft; box._html = html; box.innerHTML = html; box.scrollLeft = x; if (['focus', 'apps', 'island', 'icons', 'groups'].includes(section)) dockIcons(box); }
  }

  // ---- The controls on the right ----
  const styleControls = () => {
    const swatches = [...new Set([S.style.accent, ...Object.values(LOOKS).map(l => l.style.accent)])].slice(0, 6);
    return group(choice('style.face', 'Lettering', S.style.face, Object.entries(FACES).map(([id, f]) => [id, '12', `font-family:${f.css};font-weight:${f.weight}`])),
      choice('style.card', 'Material', S.style.card, [['glass', 'Glass'], ['solid', 'Solid']]), choice('style.tone', 'Shade', S.style.tone, [['light', 'Light'], ['dark', 'Dark']]),
      `<div class="row colors stacked" role="group" aria-label="Highlight"><span class="legend">Highlight</span><div>${swatches.map(c => `<button class="dot" data-accent="${c}" style="--c:${c}" aria-label="Highlight ${c}" aria-pressed="${c === S.style.accent}"></button>`).join('')}<input type="color" data-set="style.accent" value="${S.style.accent}" aria-label="Any other color"></div></div>`,
      slider('style.radius', 'Corners', S.style.radius ?? 24, 0, 36, 2, v => `${v}`));
  };
  const cityList = () => places ? places.length ? `<ul class="places">${places.map((p, i) => `<li><button data-place="${i}">${esc(p.name)}<small>${esc(p.region)}</small></button></li>`).join('')}</ul>` : '<p class="row">No city by that name</p>' : '';
  const gadgetControls = {
    clock: () => [choice('clock.kind', 'Face', S.clock.kind, [['digital', 'Digits'], ['analog', 'Hands'], ['words', 'Words']]), S.clock.kind === 'digital' ? toggle('clock.day24', '24-Hour Time', S.clock.day24) : ''],
    calendar: () => [toggle('clock.monday', 'Start Week on Monday', S.clock.monday)],
    photo: () => [`<div class="row"><span>Picture</span><button class="plain" data-frame>Choose…</button></div>`],
    world: () => [...S.world.map((c, i) => `<div class="row"><span>${esc(c.name)}</span><button class="plain" data-drop-city="${i}" aria-label="Remove ${esc(c.name)}">Remove</button></div>`), S.world.length < 5 ? `<form id="placeForm" class="row find"><label for="place">Add</label><div><input id="place" type="text" placeholder="City" autocomplete="off" spellcheck="false"><button class="plain">Find</button></div></form>` : '', cityList()],
    habits: () => [...S.habits.map((h, i) => `<div class="row"><span>${esc(h.name)}</span><button class="plain" data-drop-habit="${i}" aria-label="Remove ${esc(h.name)}">Remove</button></div>`), S.habits.length < 6 ? '<form id="habitForm" class="row find"><div><input id="habitName" type="text" maxlength="24" placeholder="New habit" aria-label="New habit" autocomplete="off"><button class="plain">Add</button></div></form>' : ''],
    countdown: () => [row('Until', `<input type="text" class="field" data-set="countdown.name" maxlength="30" value="${esc(S.countdown.name)}" placeholder="New Year">`), row('Date', `<input type="date" class="field" data-set="countdown.date" value="${esc(S.countdown.date)}">`)],
    weather: () => [`<form id="placeForm" class="row find"><label for="place">City</label><div><input id="place" type="text" value="${esc(S.weather.place?.name || '')}" placeholder="Taipei" autocomplete="off" spellcheck="false"><button class="plain">Find</button></div></form>`, cityList(), choice('weather.unit', 'Degrees', S.weather.unit, [['c', '°C'], ['f', '°F']])],
  };
  const ACCENTS = [[99, 'Multicolor', 'conic-gradient(#e0443e,#f0892f,#f3c13a,#62ba46,#2f7de1,#9a4da0,#e0443e)'], [4, 'Blue', '#2f7de1'], [5, 'Purple', '#9a4da0'], [6, 'Pink', '#e55c9c'], [0, 'Red', '#e0443e'], [1, 'Orange', '#f0892f'], [2, 'Yellow', '#f3c13a'], [3, 'Green', '#62ba46'], [-1, 'Graphite', '#8c8c8c']];

  const action = (attr, text, off = false) => `<footer><button class="main" ${attr}${off ? ' disabled' : ''}>${text}</button></footer>`;
  // ---- Finding a setting by what it is called ----
  const INDEX = [['Change the whole look', 'looks', 'theme wallpaper colors'], ['Wallpaper and background', 'background', 'picture image'], ['App icon colors', 'icons', 'tint theme gray grey match'], ['Folder colors', 'folders', 'finder icon'], ['Gadgets and widgets', 'gadgets', 'clock calendar weather todo notes timer'], ['Light and dark by time', 'daynight', 'night schedule'], ['What the notch shows', 'island', 'control center tiles'], ['Buttons for an app', 'apps', 'commands menus'], ['Claude glow and limits', 'claude', 'usage tokens done finished weekly'], ['Tidy Desktop or Downloads', 'files', 'organize sort files clean'], ['Arrange the Dock', 'dockorder', 'order color organize apps'], ['App groups', 'groups', 'folders organize launcher'], ['Snap windows', 'windows', 'left right half workspace move'], ['Side panel and search', 'panel', 'launcher clipboard'], ['Focus and hiding apps', 'focus', 'background apps dim'], ['Breaks', 'breaks', 'rest eyes'], ['Stand By clock', 'standby', 'screensaver'], ['Dock size and position', 'dock', 'hide magnify'], ['Dark Mode and accent', 'dock', 'light appearance'], ['Hidden files and extensions', 'dock', 'finder path bar'], ['Open at login', 'dock', 'start update version'], ['Screenshots', 'desktop', 'format png folder'], ['Color picker', 'desktop', 'hex'], ['Undo everything', 'restore', 'reset original back']];
  const hits = () => { const q = words.trim().toLowerCase().split(/\s+/); return INDEX.filter(([a, , b]) => q.every(w => `${a} ${b}`.toLowerCase().includes(w))).slice(0, 7); };
  const hitList = () => { if (!words.trim()) return ''; const h = hits(); return h.length ? h.map(([name, id]) => `<button class="row go" data-section="${id}"><span>${esc(name)}</span>${icon('chevron', 15)}</button>`).join('') : '<p class="row">Nothing by that name</p>'; };
  const goRow = (id, title, note) => `<button class="row go" data-section="${id}"><span>${title}<small>${note}</small></span>${icon('chevron', 15)}</button>`;
  function claudeWord() {
    const c = S.claude, all = Sill.claude.sessions || [], n = k => all.filter(x => x.state === k).length; if (!c.on && !c.chats) return 'Off';
    return n('asking') ? 'Needs you' : n('working') ? `Working in ${n('working') === 1 ? '1 chat' : `${n('working')} chats`}` : n('done') ? 'Done' : Sill.claude.appStatus || 'Ready';
  }
  const meter = m => `<div class="row meter"><span>${m.name}<small>${esc(m.note)}</small></span><span class="gauge"><i style="transform:scaleX(${Math.min(1, m.part || 0)})"${m.part >= .9 ? ' class="full"' : m.part >= .75 ? ' class="high"' : ''}></i></span><output>${m.value}</output></div>`;
  const inspect = {
    home() {
      const c = S.claude, on = c.on || c.chats, [five, week] = Island.claudeNow().meters;
      return `<h1>Home</h1><form class="group" id="findForm"><div class="row find"><div><input id="homeWords" type="text" value="${esc(words)}" placeholder="What do you want to change?" aria-label="Find a setting" autocomplete="off" spellcheck="false"></div></div><div id="homeFound">${hitList()}</div></form>
        ${Sill.mac.windowsAllowed ? '' : '<div class="ask"><p><b>One permission is missing.</b> Claude’s glow, moving windows and app buttons need Accessibility.</p><button class="plain" data-allow>Allow…</button></div>'}
        <h2>Change Something</h2>${group(goRow('looks', 'The Whole Look', 'Background, gadgets and colors at once'), goRow('icons', 'App Icons', 'In the color of your background'), goRow('files', 'Tidy My Files', 'Desktop or Downloads, with Undo'), goRow('groups', 'Group My Apps', 'Folders of apps in the notch'))}
        <h2>At the Notch</h2>${group(toggle('island.on', 'Island', S.island.on, Sill.screens.some(s => s.notch) ? 'Move the pointer into the camera' : 'Move the pointer to the top middle'), toggle('claude.chats', 'Claude', c.chats, esc(claudeWord())), ...(on ? [meter(five), meter(week)] : []))}
        ${lookId !== (S.look || 'sea') ? action('data-use', busy ? 'Applying…' : `Apply ${esc(currentLook().name)}`, busy) : ''}`;
    },
    icons() {
      const i = S.icons, all = i.scope === 'all', bg = S.background || mine || draft, n = [...wanted].filter(p => !sealed(p)).length, dots = [...new Set([backgroundColor(), ...bg.colors, S.style.accent])].slice(0, 7);
      if (all && !Sill.mac.canTintAll) { S.icons = { ...i, scope: 'some' }; return inspect.icons(); }
      const state = iconWork || (all ? i.tone === 'own' ? 'Use Original Icons' : 'Color Every Icon' : n ? `Color ${n} ${n === 1 ? 'Icon' : 'Icons'}` : i.painted.length ? 'Use Original Icons' : 'Tick Some Apps Below');
      return `<h1>App Icons</h1><p class="lead">Gives your apps one color, so they belong to your background. The preview shows how it will look.</p>
        ${Sill.mac.canTintAll ? group(choice('icons.scope', 'Change', i.scope, [['all', 'Every App'], ['some', 'Only Ticked']])) : ''}
        ${group(choice('icons.tone', 'Style', i.tone, [['dark', 'Dark'], ['light', 'Filled'], ...(all ? [['clear', 'Clear'], ['own', 'Original']] : [])]), ...(i.tone === 'clear' || i.tone === 'own' ? [] : [`<div class="row colors stacked" role="group" aria-label="Color"><span class="legend">Color from Your Background</span><div>${dots.map(c => `<button class="dot" data-icon-color="${c}" style="--c:${c}" aria-label="Color ${c}" aria-pressed="${c === iconColor()}"></button>`).join('')}<input type="color" data-set="icons.color" value="${iconColor()}" aria-label="Another color"></div></div>`]), toggle('icons.match', 'Follow My Background', i.match, 'New background, new icon color'))}
        ${iconBlocked ? '<div class="ask"><p>macOS protects other apps. Turn on Sill under <b>App Management</b>, then come back and press the button again.</p><button class="plain" data-allow-icons>Open Settings…</button></div>' : ''}
        <p class="note">${all ? 'Uses macOS’s own icon tint, so it covers the apps from Apple too. Apps that are open may need to be reopened.' : 'Apps from Apple are locked by macOS. Use Every App to color those too. Nothing inside an app changes.'}</p>
        ${action('data-icons', state, !!iconWork || (!all && !n && !i.painted.length))}`;
    },
    files() {
      const total = plan ? Object.entries(plan.counts).reduce((n, [k, v]) => n + (skipped.has(k) ? 0 : v), 0) : 0, where = way.place === 'downloads' ? 'Downloads' : 'your desktop';
      return `<h1>Organize Files</h1><p class="lead">Sorts loose files into folders. Your own folders stay as they are, and Undo puts every file back.</p>
        ${group(choice('way.place', 'Where', way.place, [['desktop', 'Desktop'], ['downloads', 'Downloads']]), choice('way.by', 'Into Folders by', way.by, [['kind', 'Kind'], ['month', 'Month']]), row('Only Files', `<select class="field" data-set="way.days">${[[0, 'of any age'], [7, 'older than a week'], [30, 'older than a month'], [90, 'older than 3 months']].map(([v, t]) => `<option value="${v}"${v === way.days ? ' selected' : ''}>${t}</option>`).join('')}</select>`))}
        <p class="note">${!plan ? '' : Object.keys(plan.counts).length ? 'Turn off below what should stay where it is.' : `Nothing to sort in ${where}.`}</p>
        ${plan?.undo ? `<button class="plain wide" data-untidy>Undo Last Tidy (${plan.undo})</button>` : ''}${total ? action('data-tidy', `Tidy ${total} ${total === 1 ? 'File' : 'Files'}`) : ''}`;
    },
    dockorder() {
      loadHues();
      return `<h1>Dock Order</h1><p class="lead">Puts the apps in your Dock in order. The preview shows the result.</p>${group(choice('order', 'Arrange by', order, [['color', 'Color'], ['kind', 'Kind'], ['name', 'Name']]))}<p class="note">${{ color: 'Like a rainbow, then the gray ones.', kind: 'Web, work, coding, social, music and so on.', name: 'From A to Z.' }[order]} Finder always stays first.</p>
        ${Array.isArray(S.dockBefore) ? '<button class="plain wide" data-dock-back>Put It Back as It Was</button>' : ''}${action('data-arrange', 'Arrange My Dock')}`;
    },
    groups() {
      const g = group_(), ideas = suggestGroups();
      return `<h1>App Groups</h1><p class="lead">A folder of apps in the island. Click it there, and its apps open up.</p>
        ${S.groups.length ? group(...S.groups.map(x => `<div class="row workspace"><button class="pickrow" data-group="${esc(x.id)}" aria-pressed="${x.id === g?.id}"><b>${esc(x.name)}</b><small>${x.apps.length} ${x.apps.length === 1 ? 'app' : 'apps'}</small></button><button class="plain square" data-ungroup="${esc(x.id)}" aria-label="Delete ${esc(x.name)}">${icon('x', 14)}</button></div>`)) : ''}
        ${S.groups.length < 12 ? '<form id="groupForm" class="group"><div class="row find"><div><input id="groupName" type="text" maxlength="20" placeholder="New group" aria-label="Name for a new group" autocomplete="off"><button class="plain">Add</button></div></div></form>' : ''}
        ${g ? `<p class="note">Tick below what belongs in ${esc(g.name)}.</p>` : ''}
        ${ideas.length ? action('data-suggest', `Make ${ideas.length} ${ideas.length === 1 ? 'Group' : 'Groups'} for Me`) + `<p class="note under">${esc(ideas.map(i => i.name).join(', '))}</p>` : ''}`;
    },
    claude() { return inspect.apps(); },
    looks() {
      const l = currentLook();
      return `<h1>${esc(l.name)}</h1>${group(toggle('inc.background', 'Background', include.background), toggle('inc.layout', 'Gadgets', include.layout), toggle('inc.mac', `${l.mac.dark ? 'Dark' : 'Light'} Mode & Accent`, include.mac))}
        <form id="saveForm" class="group"><div class="row find"><div><input id="lookName" type="text" maxlength="28" placeholder="Save current setup as…" aria-label="Name for a new look" autocomplete="off"><button class="plain">Save</button></div></div></form>${group(`<div class="row"><span>Share</span><span class="pair"><button class="plain" data-export>${icon('share', 15)}Export…</button><button class="plain" data-import>${icon('down', 15)}Import…</button></span></div>`)}${l.author && !l.id ? '' : l.author ? `<p class="note">By ${esc(l.author)}</p>` : ''}${l.id ? '<button class="link" data-forget>Delete This Look</button>' : ''}
        ${action('data-use', busy ? 'Applying…' : 'Apply Look', busy)}`;
    },
    background() {
      const kind = Backgrounds.kinds[draft.kind], isPhoto = draft.kind === 'photo';
      return `<h1>${kind.name}</h1>${isPhoto ? '<button class="plain wide" data-photo>Choose Another Picture…</button>' : `
        <div class="palettes" role="group" aria-label="Color sets">${kind.palettes.map((p, i) => `<button data-palette="${i}" aria-label="Color set ${i + 1}" aria-pressed="${p.join() === draft.colors.join()}">${p.map(c => `<i style="background:${c}"></i>`).join('')}</button>`).join('')}</div>
        ${group(`<div class="row mixer stacked" role="group" aria-label="Colors"><span class="legend">Colors</span><div>${draft.colors.map((c, i) => `<input type="color" data-color="${i}" value="${c}" aria-label="Color ${i + 1}">`).join('')}</div></div>`, '<div class="row"><span>Colors from a Picture</span><button class="plain" data-borrow>Choose…</button></div>', `<div class="row"><span>Composition</span><button class="plain" data-shuffle>${icon('shuffle', 15)}New Variation</button></div>`)}`}
        ${group(slider('bg.dim', 'Darken', draft.dim, 0, 1, .02, percent), slider('bg.blur', 'Blur', draft.blur, 0, 1, .02, percent), slider('bg.grain', 'Grain', draft.grain, 0, 1, .02, percent))}
        ${group(toggle('bg.bar', 'Black Menu Bar', !!draft.bar, 'Hides the notch'), toggle('everySpace', 'Show on All Spaces', S.everySpace), isPhoto ? '' : row('Refresh It', `<select class="field" data-set="fresh">${[['off', 'Never'], ['hour', 'Every hour'], ['day', 'Every day']].map(([v, t]) => `<option value="${v}"${v === S.fresh ? ' selected' : ''}>${t}</option>`).join('')}</select>`))}
        ${action('data-setbg', busy ? 'Setting…' : 'Set Background', busy)}`;
    },
    gadgets() {
      const g = S.gadgets[chosen];
      return `<h1>${GADGETS[chosen].name}</h1>${group(toggle(`on:${chosen}`, 'Show on Desktop', g.on), slider('size', 'Size', g.size, .7, 1.8, .05, percent), toggle(`card:${chosen}`, 'Background', !g.bare), ...(gadgetControls[chosen]?.() || []))}
        <h2>All Gadgets</h2>${group(toggle('makeRoom', 'Make Room for Apple Widgets', S.makeRoom, 'Gadgets under one move beside it'))}${styleControls()}${chosen === 'weather' ? '<p class="note">Forecasts by Open-Meteo</p>' : ''}`;
    },
    folders() {
      return `<h1>Folder Colors</h1>${group(`<div class="row"><span>Color</span><input type="color" data-folder-pick value="${folder.color}" aria-label="Folder color"></div>`, row('Symbol', `<input type="text" class="field short" data-folder-mark maxlength="4" value="${esc(folder.mark)}" placeholder="None">`, 'A letter or an emoji'))}
        <button class="plain wide" data-folder-reset>Restore Original Icons…</button>${action('data-folder-apply', 'Choose Folders…')}`;
    },
    daynight() {
      const d = S.dayNight, options = part => `<select class="field" data-set="dayNight.${part}" aria-label="Look for the ${part}">${Object.entries(allLooks()).map(([id, l]) => `<option value="${esc(id)}"${id === d[part] ? ' selected' : ''}>${esc(l.name)}</option>`).join('')}</select>`;
      const time = (id, label) => row(label, `<input type="time" class="field" data-set="dayNight.${id}" value="${esc(d[id])}">`);
      return `<h1>Day & Night</h1><p class="lead">Changes the background, gadget colors and light or dark mode at the times you choose.</p>${group(row('Day', options('day')), time('dayAt', 'Starts at'))}${group(row('Night', options('night')), time('nightAt', 'Starts at'))}
        ${d.on ? '<button class="link" data-daynight-off>Turn Off</button>' : ''}${action('data-daynight', busy ? 'Preparing…' : d.on ? 'Update' : 'Turn On', busy)}`;
    },
    island() {
      const a = S.island.alerts, i = S.island, notch = Sill.screens.some(s => s.notch), about = { all: 'Drag its tiles to arrange them, and add more below.', panel: 'A panel holds only what one job needs. Arrange it the same way.', app: 'The whole island belongs to one app. Pick it below, and choose its buttons under Apps.' };
      return `<h1>Island</h1><p class="lead">Move the pointer ${notch ? 'into the camera notch' : 'to the top middle of the screen'} and it opens. ${about[i.show]}</p>
        ${group(choice('island.show', 'Shows', i.show, [['all', 'Everything'], ['panel', 'Panel'], ['app', 'App']]), i.show === 'panel' ? row('Panel', `<select class="field" data-set="island.panel">${Object.entries(Island.PANELS).map(([id, p]) => `<option value="${id}"${id === i.panel ? ' selected' : ''}>${p.name}</option>`).join('')}</select>`) : '', i.show === 'panel' && i.panels[i.panel] ? '<div class="row"><span>Your Changes</span><button class="plain" data-panel-reset>Start Over</button></div>' : '', toggle('island.search', 'Search Bar', i.search, 'Always in the same place'))}
        ${group(toggle('island.on', notch ? 'Open at the Notch' : 'Open at the Top Edge', S.island.on), choice('island.wait', 'Opens', S.island.wait, [['quick', 'At Once'], ['slow', 'After a Rest']]), `<div class="row"><span>Shortcut</span>${keyButton('island')}</div>`)}
        <h2>While Closed</h2>${group(toggle('island.beside', 'Music beside the Notch', i.beside, 'Hides for full screen and LyricBar’s top bar'), toggle('island.keys', 'Volume and Brightness', i.keys, Sill.mac.windowsAllowed ? 'In the notch when you press the keys' : 'Needs Accessibility, on the Home page'))}
        ${i.show === 'app' ? '' : `<h2>Add an App, Website or Shortcut</h2><div class="group"><div class="row find"><div><input id="tileWords" type="text" value="${esc(tileWords)}" placeholder="LINE, Notes, example.com" aria-label="Find an app or type an address" autocomplete="off" spellcheck="false"></div></div><div id="tileFound">${foundList()}</div><div class="row"><span>Folder</span><button class="plain" data-tile-folder>Choose…</button></div></div>`}
        <h2>Alerts</h2>${group(toggle('alert:badges', 'New Messages', a.badges, Sill.mac.windowsAllowed ? 'From the numbers on Dock icons' : 'Needs Accessibility, on the Home page'), toggle('alert:events', 'Upcoming Events', a.events, 'Ten minutes before'), toggle('alert:power', 'Battery and Charging', a.power), toggle('alert:music', 'Song Changes', a.music))}
        <p class="note">macOS keeps the text of other apps’ notifications private, so Sill shows how many are new.</p>${action('data-island', 'Open the Island')}`;
    },
    apps() {
      const { path, name } = thisApp(), mine = S.apps[path] || {}, c = S.claude, real = path !== 'claude', shown = S.island.items.some(t => t.path === path), only = S.island.show === 'app' && S.island.app?.path === path;
      const glowRow = (id, colorId, label, on, color, note) => `<div class="row"><span>${label}<small>${note}</small></span><span class="pair"><input type="color" data-set="${colorId}" value="${esc(color)}" aria-label="Color: ${label}"><input type="checkbox" class="switch" data-set="${id}" aria-label="${label}"${on ? ' checked' : ''}></span></div>`;
      const place = `<h2>In the Island</h2>${group(real ? `<div class="row"><span>${shown ? 'On the Full Board' : 'Not on the Full Board'}</span><button class="plain" data-app-tile>${shown ? 'Remove' : 'Add'}</button></div>` : '', `<div class="row"><span>${only ? 'The Island Shows Only This' : 'Make the Island Only This'}</span><button class="plain" data-app-only>${only ? 'Undo' : 'Use'}</button></div>`, real ? row('While Using It', `<select class="field" data-set="app.show"><option value="">Island as Always</option><option value="app"${mine.show === 'app' ? ' selected' : ''}>Only ${esc(name)}</option>${Object.entries(Island.PANELS).filter(([id]) => id !== 'own').map(([id, p]) => `<option value="${id}"${mine.show === id ? ' selected' : ''}>${p.name}</option>`).join('')}</select>`) : '')}`;
      const buttons = !real ? '' : `<h2>Buttons</h2>${!Sill.mac.windowsAllowed ? `<div class="ask"><p>Any command in ${esc(name)}’s menus can be a button. macOS needs your permission for that first.</p><button class="plain" data-allow>Allow…</button></div>` : `${mine.commands?.length ? group(...mine.commands.map((m, i) => `<div class="row"><span>${esc(m.at(-1))}<small>${esc(m.slice(0, -1).join(', '))}</small></span><button class="plain square" data-drop-menu="${i}" aria-label="Remove ${esc(m.at(-1))}">${icon('x', 14)}</button></div>`)) : ''}<div class="group"><div class="row find"><div><input id="menuWords" type="text" value="${esc(menuWords)}" placeholder="Find a command" aria-label="Find a command in the menus of ${esc(name)}" autocomplete="off" spellcheck="false"></div></div><div id="menuFound">${menuList()}</div></div>`}`;
      const another = `<h2>Another App</h2><div class="group"><div class="row find"><div><input id="tileWords" type="text" value="${esc(tileWords)}" placeholder="Find an app" aria-label="Find an app" autocomplete="off" spellcheck="false"></div></div><div id="tileFound">${foundList()}</div></div>`;
      if (isClaude(path)) { const on = c.on || c.chats, meters = Island.claudeNow().meters, at = Sill.claude.usageAt, m = at ? Math.round((Date.now() - at) / 6e4) : -1;
        return `<h1>Claude</h1><p class="lead">The notch shows when Claude is working, done or needs you, on every screen and over full-screen apps.</p>
        ${group(toggle('claude.chats', 'Chats in the Claude App', c.chats, c.chats ? esc(claudeWord()) : 'Every chat in its sidebar'), c.on ? `<div class="row"><span>Claude Code<small>${esc(codeWord())}</small></span><button class="plain" data-claude-off>Disconnect</button></div>` : '<div class="row"><span>Claude Code<small>In the terminal and the Code tab</small></span><button class="plain" data-claude-on>Connect</button></div>')}
        ${on ? `<h2>Your Limits</h2>${group(...meters.slice(0, 2).map(meter))}<p class="note">${Sill.claude.usageProblem ? esc(Sill.claude.usageProblem) : m < 0 ? 'Asking Claude Code…' : `Checked ${m < 1 ? 'just now' : `${m} min ago`}. Asking uses none of your limit.`}</p>
        <h2>At the Notch</h2>${group(toggle('claude.beside', 'Live beside the Camera', c.beside, 'Working, done or needs you, with your 5-hour limit'), glowRow('claude.doneGlow', 'claude.doneColor', 'Glow When Done', c.doneGlow, c.doneColor, 'Finished your prompt'), glowRow('claude.askGlow', 'claude.askColor', 'Glow When It Needs You', c.askGlow, c.askColor, 'Until you answer'), choice('claude.stay', 'Done Stays', c.stay, [['seen', 'Until I Look'], ['brief', '15 Sec']]), toggle('claude.words', 'Say It in Words Too', c.words, 'A line under the notch'), row('Sound', `<select class="field" data-set="claude.sound"><option value="">None</option>${['Glass', 'Ping', 'Pop', 'Purr', 'Submarine', 'Tink'].map(n => `<option${c.sound === n ? ' selected' : ''}>${n}</option>`).join('')}</select>`), ...(c.on ? [toggle('claude.answer', 'Answer from the Island', c.answer, 'See the exact command, then Allow or Deny')] : []), '<div class="row tries"><span>Try It</span><span class="pair"><button class="plain" data-try="working">Working</button><button class="plain" data-try="doneColor">Done</button><button class="plain" data-try="askColor">Needs You</button></span></div>')}` : ''}
        ${place}<p class="note">Sill reads the names of your chats, whether each is running, and the names of a few buttons, never your messages. Connecting Claude Code adds a few lines to its settings, and Disconnect takes them out again.</p>`; }
      return `<h1>${esc(name)}</h1><p class="lead">Choose what ${esc(name)} gets in your island.</p>
        ${group(glowRow('app.glow', 'app.color', 'Glow for Something New', !!mine.glow, mine.color || NEWS, Sill.mac.windowsAllowed ? 'From the number on its Dock icon' : 'Needs Accessibility, on the Home page'), '<div class="row"><span>Try It</span><button class="plain" data-try="app">Show</button></div>')}
        ${place}${buttons}${another}`;
    },
    panel() {
      return `<h1>Side Panel</h1>${group(choice('panelSide', 'Edge', S.panelSide, [['left', 'Left'], ['right', 'Right']]), toggle('panelEdge', 'Open at Screen Edge', S.panelEdge, 'Rest the pointer on the edge'), toggle('panelKey', 'Open with a Shortcut', S.panelKey), S.panelKey ? `<div class="row"><span>Shortcut</span>${keyButton('panel')}</div>` : '')}
        <h2>Web Search</h2>${group(row('Search With', `<select class="field" data-set="engine">${Object.entries(ENGINES).map(([id, [name]]) => `<option value="${id}"${id === S.engine ? ' selected' : ''}>${name}</option>`).join('')}</select>`), ...S.links.map((l, i) => `<div class="row workspace"><span>${esc(l.name)}<small>${l.url.includes('%s') ? `Type “${esc(l.name.toLowerCase().split(' ')[0])} words”` : esc(l.url.replace(/^https?:\/\/(www\.)?/, '').replace(/\/$/, ''))}</small></span><button class="plain square" data-unlink="${i}" aria-label="Remove ${esc(l.name)}">${icon('x', 14)}</button></div>`))}
        ${S.links.length < 20 ? `<form id="linkForm" class="group"><div class="row find"><div><input id="linkName" type="text" maxlength="24" placeholder="Name" aria-label="Name of the link" autocomplete="off"></div></div><div class="row find"><div><input id="linkUrl" type="text" maxlength="500" placeholder="example.com" aria-label="Address" autocomplete="off" spellcheck="false"><button class="plain">Add Link</button></div></div></form><p class="note">Put %s in the address where the words to search for go.</p>` : ''}
        <h2>Clipboard</h2>${group(toggle('clipboard', 'Remember Copied Text', S.clipboard, 'Kept until you quit Sill, never on disk'))}`;
    },
    windows() {
      return `<h1>Windows</h1>${Sill.mac.windowsAllowed ? '' : `<div class="ask"><p>macOS needs your permission before Sill can move windows. Click Allow, then turn on Sill in the list. After an update, macOS asks again.</p><button class="plain" data-allow>Allow…</button></div>`}
        <h2>Workspaces</h2>${group(...S.workspaces.map(w => `<div class="row workspace" data-arrangement="${esc(w.id)}"><span>${esc(w.name)}<small>${w.windows.length} ${w.windows.length === 1 ? 'window' : 'windows'}</small></span><span class="pair">${keyButton(`workspace-${w.id}`)}<button class="plain" data-bring="${esc(w.id)}">Open</button><button class="plain square" data-unsave="${esc(w.id)}" aria-label="Delete ${esc(w.name)}">${icon('x', 14)}</button></span></div>`), S.workspaces.length < 9 ? `<form id="workspaceForm" class="row find"><div><input id="workspaceName" type="text" maxlength="24" placeholder="Save open windows as…" aria-label="Name for these windows" autocomplete="off"><button class="plain">Save</button></div></form>` : '')}
        <h2>Snapping</h2>${group(toggle('windowKeys', 'Shortcuts', S.windowKeys), choice('windowModifier', 'Keys', S.windowModifier, [['ctrl-opt', '⌃⌥'], ['ctrl-opt-cmd', '⌃⌥⌘']]), slider('windowGap', 'Gaps', S.windowGap, 0, 40, 2, v => `${v}`))}`;
    },
    focus() {
      const f = S.focus, m = Sill.mac, left = m.focusEnds ? Math.max(1, Math.round((m.focusEnds - Date.now()) / 6e4)) : 0;
      return `<h1>Focus</h1>${group(toggle('focus.hide', 'One App at a Time', f.hide, 'Others step back when you switch'), toggle('focus.dim', 'Dim Everything Else', f.dim), f.dim ? slider('focus.level', 'Shade', f.level, .1, .85, .05, percent) : '', toggle('focus.clean', 'Clean Desktop Too', f.clean), `<div class="row"><span>Shortcut</span>${keyButton('focus')}</div>`)}
        <h2>Background Apps</h2>${group(row('Hide When Not Used For', `<select class="field" data-set="focus.idle">${[[0, 'Never'], [5, '5 min'], [10, '10 min'], [30, '30 min'], [60, '1 hour']].map(([v, t]) => `<option value="${v}"${v === f.idle ? ' selected' : ''}>${t}</option>`).join('')}</select>`), `<div class="row"><span>Hide Others Now</span><span class="pair">${keyButton('hideOthers')}<button class="plain" data-hide-others>Hide</button></span></div>`)}
        ${m.focus ? '' : group(choice('minutes', 'Session', minutes, [[25, '25 min'], [50, '50 min'], [0, 'No end']]))}
        ${action('data-focus', m.focus ? `End Focus${left ? ` (${left} min left)` : ''}` : 'Start Focus')}`;
    },
    breaks() {
      const b = S.breaks;
      return `<h1>Breaks</h1><p class="lead">A calm screen comes by so you can rest your eyes. It waits for a timed Focus session to end, and starts over when you have been away.</p>${group(toggle('breaks.on', 'Remind Me', b.on), row('Every', `<select class="field" data-set="breaks.every">${[20, 30, 45, 60, 90].map(v => `<option value="${v}"${v === b.every ? ' selected' : ''}>${v} min</option>`).join('')}</select>`), row('For', `<select class="field" data-set="breaks.length">${[[20, '20 seconds'], [30, '30 seconds'], [60, '1 minute'], [120, '2 minutes'], [300, '5 minutes']].map(([v, t]) => `<option value="${v}"${v === b.length ? ' selected' : ''}>${t}</option>`).join('')}</select>`), toggle('breaks.wait', 'Wait During Calls and Videos', b.wait !== false, Sill.mac.displayHolder ? `${esc(Sill.mac.displayHolder)} is keeping the display on now, so breaks wait` : 'Whenever an app keeps the display on'), `<div class="row"><span>Shortcut</span>${keyButton('break')}</div>`)}<p class="note">Press Esc to skip one.</p>${action('data-break', 'Take a Break Now')}`;
    },
    standby() {
      const f = [[0, 'Never'], [2, '2 min'], [5, '5 min'], [10, '10 min'], [20, '20 min']];
      return `<h1>Stand By</h1><p class="lead">A large clock over your background, with the weather and what is next. Move the mouse or press a key to go back.</p>${group(row('Start After', `<select class="field" data-set="standBy.after">${f.map(([v, t]) => `<option value="${v}"${v === S.standBy.after ? ' selected' : ''}>${t}</option>`).join('')}</select>`, 'When nobody is using the Mac'), `<div class="row"><span>Shortcut</span>${keyButton('standBy')}</div>`)}
        ${group(choice('style.face', 'Lettering', S.style.face, Object.entries(FACES).map(([id, f]) => [id, '12', `font-family:${f.css};font-weight:${f.weight}`])), choice('clock.kind', 'Time', S.clock.kind === 'words' ? 'words' : 'digital', [['digital', 'Digits'], ['words', 'Words']]), toggle('clock.day24', '24-Hour Time', S.clock.day24))}<p class="note">Your desktop clock uses the same choices. If your Mac turns its display off sooner, change that in System Settings.</p>${action('data-stand', 'Start Now')}`;
    },
    desktop() {
      const m = Sill.mac, folder = String(m.shotFolder || '').replace(/\/$/, '').split('/').pop();
      return `<h1>Desktop</h1>${group(`<div class="row"><span>Clean Desktop<small>Hides files and gadgets</small></span><span class="pair">${keyButton('clean')}<button class="plain" data-clean>${m.clean ? 'Show' : 'Hide'}</button></span></div>`)}
        <h2>Color Picker</h2>${group(`<div class="row"><span>Pick a Color<small>Copies its code, like #ffb062</small></span><span class="pair">${keyButton('color')}<button class="plain" data-pick>Pick</button></span></div>`, S.swatches.length ? `<div class="row colors" role="group" aria-label="Picked colors"><div>${S.swatches.map(c => `<button class="dot" data-swatch="${esc(c)}" style="--c:${esc(c)}" aria-label="Copy ${esc(c)}" title="${esc(c)}"></button>`).join('')}</div></div>` : '')}
        <h2>Screenshots</h2>${group(`<div class="row"><span>Save to<small>${esc(folder)}</small></span><span class="pair">${folder === 'Desktop' ? '' : '<button class="plain" data-shots-reset>Desktop</button>'}<button class="plain" data-shots>Choose…</button></span></div>`, choice('mac.shotFormat', 'Format', m.shotFormat, [['png', 'PNG'], ['jpg', 'JPG'], ['heic', 'HEIC']]), toggle('mac.shotShadow', 'No Shadow Around Windows', m.shotShadow), toggle('mac.shotPreview', 'Floating Preview', m.shotPreview))}`;
    },
    dock() {
      const m = Sill.mac;
      return `<h1>Dock & Finder</h1>${group(choice('mac.dockPosition', 'Position', m.dockPosition, [['left', 'Left'], ['bottom', 'Bottom'], ['right', 'Right']]), slider('mac.dockSize', 'Size', m.dockSize, 24, 96, 2, v => `${v}`), toggle('mac.dockHide', 'Hide Automatically', m.dockHide), toggle('mac.dockFast', 'Reveal Without Delay', m.dockFast), toggle('mac.dockMagnify', 'Magnification', m.dockMagnify), toggle('mac.dockRecents', 'Recent Apps', m.dockRecents))}
        <h2>Appearance</h2>${group(toggle('mac.dark', 'Dark Mode', m.dark), `<div class="row colors stacked" role="group" aria-label="Accent"><span class="legend">Accent</span><div>${ACCENTS.map(([v, name, css]) => `<button class="dot" data-macaccent="${v}" style="--c:${css}" aria-label="${name}" title="${name}" aria-pressed="${v === m.accent}"></button>`).join('')}</div></div>`)}<p class="note">Open apps show a new accent after you reopen them.</p>
        <h2>Finder</h2>${group(toggle('mac.desktopIcons', 'Files on Desktop', m.desktopIcons), toggle('mac.pathBar', 'Path Bar', m.pathBar), toggle('mac.statusBar', 'Status Bar', m.statusBar), toggle('mac.foldersFirst', 'Folders on Top', m.foldersFirst), toggle('mac.extensions', 'File Extensions', m.extensions), toggle('mac.hiddenFiles', 'Hidden Files', m.hiddenFiles))}
        <h2>Sill</h2>${group(toggle('login', 'Open at Login', m.loginItem), `<div class="row"><span>Version ${esc(Sill.version)}${update ? `<small>${esc(update)}</small>` : ''}</span><button class="plain" data-update>${fresh ? 'Download…' : 'Check for Updates'}</button></div>`)}`;
    },
    restore() {
      return `<h1>Restore Mac</h1><p class="lead">Returns the Dock, Finder, colors, app icons and background to how they were before Sill, and hides the gadgets. Notes, to-dos and saved looks stay.</p>${action('data-restore', Sill.mac.canRestore ? 'Restore Mac' : 'Nothing to Restore', !Sill.mac.canRestore)}`;
    },
  };
  function controls() {
    const box = $('#inspector'), html = tabs() + inspect[section](), active = document.activeElement, key = active?.dataset?.set, value = active?.value, typing = active?.matches?.('input[type=text]') && box.contains(active);
    if (box._html === html || typing) return;
    const top = box.scrollTop; box._html = html; box.innerHTML = html; box.scrollTop = top;
    // Keep the keyboard where it was after a redraw.
    if (key) $$('[data-set]', box).find(e => e.dataset.set === key && (e.type !== 'radio' || e.value === value))?.focus({ preventScroll: true });
  }
  function nav() {
    const now = pageOf(section)[0];
    $('#nav').innerHTML = NAV.map(([title, ...pages]) => `${title ? `<h2>${title}</h2>` : ''}${pages.map(([id]) => `<button data-section="${id}"${id === now ? ' aria-current="page"' : ''}>${icon(GLYPHS[id] || id)}<span>${NAMES[id] || SECTIONS[id]}</span></button>`).join('')}`).join('');
  }
  const tabs = () => { const page = pageOf(section); return page.length < 2 ? '' : `<div class="tabs" role="tablist">${page.map(id => `<button role="tab" data-section="${id}" aria-selected="${id === section}">${SECTIONS[id]}</button>`).join('')}</div>`; };
  function go(id) {
    section = id; nav(); $('#inspector')._html = ''; $('#inspector').scrollTop = 0; document.body.dataset.section = section; all();
    if (section === 'focus') loadRunning(); if (inApps()) loadMenus();
    if (['icons', 'dockorder', 'groups'].includes(section)) loadIconApps();
    if (section === 'files') scan();
    if (section === 'claude') Sill.call('askUsage').catch(() => {});
    if (section === 'island' || inApps()) attempt(async () => { Sill.call('shortcuts').then(v => { if (v?.length) Sill.shortcuts = v; }).catch(() => {}); everyApp = await Sill.call('apps'); await Promise.allSettled([Gadgets.loadStats(), Gadgets.loadAgenda(), Gadgets.loadWeather(S)]); if (section === 'island' || inApps()) stage(); });
  }
  function all() { strip(); stage(); controls(); }

  // ---- Doing things ----
  const drawImages = async bg => Studio.images(bg);
  async function sendBackground(bg) { await Studio.setBackground(bg); draft = copy(bg); await followIcons(); }
  async function working(run) {
    if (busy) return; busy = true; controls(); await new Promise(r => setTimeout(r, 30));
    await attempt(run); busy = false; all();
  }
  async function useLook() { await Studio.apply(lookId, include); if (include.background) { draft = copy(currentLook().background); await followIcons(); } }
  async function startDayNight() {
    const phase = async part => { const l = copy(chosenLook(part)); return { images: await drawImages(l.background), look: S.dayNight[part], background: l.background, style: l.style, mac: l.mac }; };
    const { dayAt, nightAt } = S.dayNight; if (!dayAt || !nightAt || dayAt === nightAt) throw new Error('Choose two different times');
    await Sill.call('dayNight', { on: true, dayAt, nightAt, day: await phase('day'), night: await phase('night') });
    Sill.patch({ dayNight: { ...S.dayNight, on: true } });
  }

  let macTimer;
  function set(id, raw, final) {
    const [a, b] = id.split('.'), text = a === 'countdown' || a === 'dayNight' || a === 'engine', number = !text && typeof raw === 'string' && raw !== '' && !isNaN(raw) ? +raw : raw;
    if (id.startsWith('on:')) { const g = id.slice(3); chosen = g; Sill.patch({ gadgets: { ...S.gadgets, [g]: { ...S.gadgets[g], on: raw } }, ...(raw ? { gadgetsHidden: false } : {}) }); return; }
    if (id.startsWith('card:')) { const g = id.slice(5); Sill.patch({ gadgets: { ...S.gadgets, [g]: { ...S.gadgets[g], bare: !raw } } }); return; }
    if (id === 'size') { const next = { ...S.gadgets, [chosen]: { ...S.gadgets[chosen], size: number } }; if (final) Sill.patch({ gadgets: next }); else { S.gadgets = next; stage(); } return; }
    if (a === 'inc') { include[b] = raw; return; }
    if (a === 'bg') { draft[b] = number; stage(); if (final) strip(); return; }
    if (a === 'mac') { Sill.mac[b] = number; stage(); if (final) { clearTimeout(macTimer); attempt(() => Sill.call('mac', { changes: { [b]: number } })); } return; }
    if (id === 'minutes') { minutes = number; return; }
    if (id === 'claude.chats' && raw && !S.island.items.some(t => t.k === 'claude')) Sill.patch({ island: { ...S.island, items: [{ k: 'claude' }, ...S.island.items] } });
    if (id === 'claude.doneColor' || id === 'claude.askColor') sampled = raw;
    if (id === 'claude.sound' && raw && final) Sill.call('playSound', { name: raw });
    if (id === 'app.glow' || id === 'app.color' || id === 'app.show') { if (final) setApp({ [b]: raw }); return; }
    if (a === 'way') { way = { ...way, [b]: number }; plan = null; if (final) scan(); return; }
    if (id === 'order') { order = raw; return; }
    if (id === 'icons.scope' && raw === 'some') Object.assign(S.icons, { tone: S.icons.tone === 'light' ? 'light' : 'dark' });
    if (id === 'island.show' && raw === 'app' && !S.island.app) { Sill.patch({ island: { ...S.island, show: 'app', app: appsHere()[Sill.lyricBar ? 1 : 0] } }); return; }
    if (id.startsWith('alert:')) { Sill.patch({ island: { ...S.island, alerts: { ...S.island.alerts, [id.slice(6)]: raw } } }); return; }
    if (id.startsWith('kind:')) { raw ? skipped.delete(id.slice(5)) : skipped.add(id.slice(5)); return; }
    if (id === 'login') { attempt(() => Sill.call('loginItem', { on: raw })).then(() => controls()); return; }
    const change = b ? { [a]: { ...S[a], [b]: number } } : { [a]: number };
    if (sampled === raw) sample(raw);
    if (final) { Sill.patch(change); if (id === 'weather.unit') weather(); } else { Object.assign(S, change); stage(); }
  }
  // Start with the city of this Mac's time zone, so the forecast works before anyone sets it up.
  async function guessCity() {
    if (S.weather.place || Sill.saved.weather) return;
    const city = Intl.DateTimeFormat().resolvedOptions().timeZone.split('/').pop().replace(/_/g, ' ');
    const [place] = await Gadgets.findPlaces(city).catch(() => []);
    if (place) await Sill.patch({ weather: { ...S.weather, place } });
  }
  const weather = async () => { await Gadgets.loadWeather(S); stage(); };

  document.addEventListener('input', e => {
    const t = e.target;
    if (t.id === 'homeWords') { words = t.value; $('#homeFound').innerHTML = hitList(); return; }
    if (t.id === 'menuWords') { menuWords = t.value; $('#menuFound').innerHTML = menuList(); return; }
    if (t.id === 'tileWords') { tileWords = t.value; $('#tileFound').innerHTML = foundList(); return; }
    if ('folderPick' in t.dataset) { folder.color = t.value; drawFolder(); return; }
    if ('folderMark' in t.dataset) { folder.mark = [...t.value.trim()].slice(0, 2).join(''); drawFolder(); return; }
    if (t.dataset.color != null) { draft.colors = draft.colors.with(+t.dataset.color, t.value); stage(); return; }
    if (t.type === 'range') { t.style.setProperty('--fill', (t.value - t.min) / (t.max - t.min)); $('output', t.parentElement).textContent = +t.max > 2 ? t.value : percent(+t.value); set(t.dataset.set, t.value, false); }
    else if (t.type === 'color') set(t.dataset.set, t.value, false);
  });
  document.addEventListener('change', e => {
    const t = e.target; if (t.dataset.color != null) { strip(); controls(); return; }
    if (t.dataset.set) { set(t.dataset.set, t.type === 'checkbox' ? t.checked : t.value, true); all(); }
  });
  document.addEventListener('submit', async e => {
    if (e.target.closest('dialog')) return;
    e.preventDefault();
    if (e.target.id === 'placeForm') {
      const name = $('#place').value.trim(); if (!name) return;
      const found = await attempt(() => Gadgets.findPlaces(name)); if (!found) return;
      places = found; document.activeElement.blur(); controls();
    }
    if (e.target.id === 'workspaceForm') {
      const name = $('#workspaceName').value.trim(); if (!name) { $('#workspaceName').focus(); return; }
      const windows = await attempt(() => Sill.call('captureWorkspace')); if (!windows) return;
      const w = { id: Date.now().toString(36), name, windows }; document.activeElement.blur(); arrangement = w.id; await Sill.patch({ workspaces: [...S.workspaces, w] }); all();
    }
    if (e.target.id === 'findForm') { const h = words.trim() && hits()[0]; if (h) { words = ''; document.activeElement.blur(); go(h[1]); } return; }
    if (e.target.id === 'groupForm') {
      const name = $('#groupName').value.trim(); if (!name) { $('#groupName').focus(); return; }
      document.activeElement.blur(); groupId = `g${Date.now().toString(36)}`; await saveGroups([...S.groups, { id: groupId, name, apps: [] }]); all();
    }
    if (e.target.id === 'habitForm') {
      const name = $('#habitName').value.trim(); if (!name) { $('#habitName').focus(); return; }
      document.activeElement.blur(); await Sill.patch({ habits: [...S.habits, { name, days: [] }] }); all();
    }
    if (e.target.id === 'linkForm') {
      const name = $('#linkName').value.trim(), url = webAddress($('#linkUrl').value.trim());
      if (!name) { $('#linkName').focus(); return; } if (!url) { toast('That is not a web address'); $('#linkUrl').focus(); return; }
      document.activeElement.blur(); await Sill.patch({ links: [...S.links, { name, url }] }); all();
    }
    if (e.target.id === 'saveForm') {
      const name = $('#lookName').value.trim(); if (!name) { $('#lookName').focus(); return; }
      const mine = { id: `mine-${Date.now()}`, name, background: copy(S.background || draft), style: copy(S.style), clock: S.clock.kind, layout: { gadgets: copy(S.gadgets), positions: copy(S.positions) }, mac: { dark: Sill.mac.dark, accent: Sill.mac.accent } };
      document.activeElement.blur(); lookId = mine.id; await Sill.patch({ myLooks: [...S.myLooks, mine] }); all(); $('#strip').scrollLeft = 1e5;
    }
  });
  document.addEventListener('click', async e => {
    const b = e.target.closest('button'); if (!b || b.closest('[inert]')) return; const d = b.dataset;
    if (d.section) go(d.section);
    else if (d.untile) setTiles(tilesNow().filter(t => Island.key(t) !== d.untile));
    else if (d.tool) setTiles(tilesNow().some(t => Island.key(t) === d.tool) ? tilesNow().filter(t => Island.key(t) !== d.tool) : [...tilesNow(), tileOf(d.tool)]);
    else if (d.app) { appPath = d.app; menuWords = tileWords = ''; $('#inspector').scrollTop = 0; all(); loadMenus(); }
    else if (d.only) Sill.patch({ island: { ...S.island, app: appsHere().find(a => a.path === d.only) } });
    else if ('panelReset' in d) { const panels = { ...S.island.panels }; delete panels[S.island.panel]; Sill.patch({ island: { ...S.island, panels } }); }
    else if ('appTile' in d) { const a = thisApp(), items = S.island.items; Sill.patch({ island: { ...S.island, items: items.some(t => t.path === a.path) ? items.filter(t => t.path !== a.path) : [...items, { k: 'app', name: a.name, path: a.path }] } }); }
    else if ('appOnly' in d) { const a = thisApp(), only = S.island.show === 'app' && S.island.app?.path === a.path; Sill.patch({ island: { ...S.island, show: only ? 'all' : 'app', app: a } }); }
    else if ('menus' in d) { menusOf.delete(thisApp().path); $('#menuFound').innerHTML = menuList(); loadMenus(); }
    else if (d.addMenu) { const m = foundMenus()[d.addMenu]; menuWords = ''; document.activeElement.blur(); $('#inspector')._html = ''; setApp({ commands: [...(S.apps[thisApp().path]?.commands || []), m] }); toast(`${m.at(-1)} added`); }
    else if (d.dropMenu) setApp({ commands: S.apps[thisApp().path].commands.filter((_, i) => i !== +d.dropMenu) });
    else if (d.try === 'working') attempt(() => Sill.call('tryGlow', { color: '', state: 'working' }));
    else if (d.try) { if (d.try !== 'app') sample(S.claude[d.try]); attempt(() => Sill.call('tryGlow', { color: d.try === 'app' ? S.apps[thisApp().path]?.color || NEWS : S.claude[d.try], ...(d.try === 'app' ? {} : { state: d.try === 'doneColor' ? 'done' : 'asking' }) })); }
    else if ('claudeOn' in d) attempt(async () => {
      await Sill.call('claudeConnect', { on: true }); toast('Claude Code is connected');
      if (!S.island.items.some(t => t.k === 'claude')) Sill.patch({ island: { ...S.island, items: [{ k: 'claude' }, ...S.island.items] } });
    });
    else if ('claudeOff' in d) attempt(async () => { await Sill.call('claudeConnect', { on: false }); toast('Claude Code is disconnected'); });
    else if (d.addTile && inApps()) { const a = foundTiles()[d.addTile]; tileWords = menuWords = ''; document.activeElement.blur(); $('#inspector')._html = ''; appPath = a.path; if (!appsHere().some(x => x.path === a.path)) Sill.patch({ apps: { ...S.apps, [a.path]: { name: a.name } } }); $('#inspector').scrollTop = 0; all(); loadMenus(); }
    else if (d.addTile) { const t = foundTiles()[d.addTile]; tileWords = ''; document.activeElement.blur(); $('#inspector')._html = ''; setTiles([...tilesNow(), t]); toast(`${t.name} added`); }
    else if ('tileFolder' in d) { const f = await attempt(() => Sill.call('pickFolder')); if (f) setTiles([...tilesNow().filter(t => t.path !== f.path), { k: 'folder', name: f.name, path: f.path }]); }
    else if ('island' in d) attempt(() => Sill.call('island', { focus: true }));
    else if ('icons' in d) attempt(() => applyIcons());
    else if (d.iconColor) Sill.patch({ icons: { ...S.icons, color: d.iconColor } });
    else if ('allowIcons' in d) Sill.call('allowIcons');
    else if (d.tick && section === 'icons') { wanted.has(d.tick) ? wanted.delete(d.tick) : wanted.add(d.tick); all(); }
    else if (d.tick) { const g = group_(), has = g.apps.some(a => a.path === d.tick), a = factsOf(d.tick); saveGroups(S.groups.map(x => x.id === g.id ? { ...x, apps: has ? x.apps.filter(p => p.path !== d.tick) : [...x.apps, { name: a.name, path: a.path }].slice(0, 23) } : x)); }
    else if (d.group) { groupId = d.group; all(); }
    else if (d.ungroup) saveGroups(S.groups.filter(g => g.id !== d.ungroup));
    else if ('suggest' in d) { const made = suggestGroups(); await saveGroups([...S.groups, ...made]); groupId = made[0]?.id || ''; toast(`${made.length === 1 ? '1 group is' : `${made.length} groups are`} in your island`); all(); }
    else if ('arrange' in d) attempt(async () => { await Sill.call('arrangeDock', { order: ordered().map(a => a.path) }); toast('Your Dock is in order'); });
    else if ('dockBack' in d) attempt(async () => { await Sill.call('dockBack'); toast('Your Dock is as it was'); });
    else if (d.look) { lookId = d.look; all(); }
    else if ('use' in d) working(useLook);
    else if ('forget' in d) { const id = lookId; lookId = 'sea'; await Sill.patch({ myLooks: S.myLooks.filter(l => l.id !== id) }); all(); }
    else if (d.kind) { const k = Backgrounds.kinds[d.kind]; draft = { ...draft, kind: d.kind, colors: d.kind === 'photo' ? Backgrounds.photoColors() : [...k.palettes[0]], seed: k.seed, grain: draft.grain }; all(); }
    else if ('photo' in d) { const data = await attempt(() => Sill.call('pickPhoto')); if (data && await Backgrounds.setPhoto(data)) { thumbs.clear(); painted = ''; draft = { ...draft, kind: 'photo', colors: Backgrounds.photoColors(), grain: 0, seed: Date.now() % 1e6 }; all(); } }
    else if (d.palette) { draft.colors = [...Backgrounds.kinds[draft.kind].palettes[d.palette]]; all(); }
    else if ('borrow' in d) { const data = await attempt(() => Sill.call('pickColors')); if (data) await attempt(async () => { draft.colors = await Backgrounds.borrow(data, draft.kind); all(); }); }
    else if ('shuffle' in d) { draft.seed = 1 + Math.floor(Math.random() * 1e6); all(); }
    else if ('setbg' in d) working(() => sendBackground(copy(draft)));
    else if (d.folderColor) { folder.color = d.folderColor; all(); }
    else if ('folderApply' in d) { const big = document.createElement('canvas'); big.width = big.height = 512; tint(big, folder.color, folder.mark); const n = await attempt(() => Sill.call('setFolderIcons', { data: big.toDataURL().split(',')[1] })); if (n) toast(n === 1 ? 'Folder updated' : `${n} folders updated`); }
    else if ('folderReset' in d) { const n = await attempt(() => Sill.call('resetFolderIcons')); if (n) toast(n === 1 ? 'Folder restored' : `${n} folders restored`); }
    else if ('daynight' in d) working(startDayNight);
    else if ('daynightOff' in d) { await attempt(() => Sill.call('dayNight', { on: false })); Sill.patch({ dayNight: { ...S.dayNight, on: false } }); }
    else if ('frame' in d) { if (await attempt(() => Sill.call('pickFrame'))) { await Gadgets.loadFrame(); Sill.patch({ frame: Date.now() }); } }
    else if (d.dropCity) Sill.patch({ world: S.world.filter((_, i) => i !== +d.dropCity) });
    else if (d.dropHabit) { await Sill.patch({ habits: S.habits.filter((_, i) => i !== +d.dropHabit) }); all(); }
    else if (d.unlink) { await Sill.patch({ links: S.links.filter((_, i) => i !== +d.unlink) }); all(); }
    else if ('pick' in d) attempt(() => Sill.call('pickColor'));
    else if (d.swatch) attempt(async () => { await Sill.call('copy', { text: d.swatch }); toast(`${d.swatch} copied`); });
    else if ('stand' in d) attempt(() => Sill.call('standBy'));
    else if ('update' in d) checkUpdate();
    else if ('break' in d) attempt(() => Sill.call('breakNow'));
    else if ('export' in d) attempt(() => { const l = currentLook(); return Sill.call('saveLook', { name: l.name, text: LookFile.write(l, parts(l)) }); });
    else if ('import' in d) attempt(async () => {
      const text = await Sill.call('openLook'); if (!text) return;
      let raw; try { raw = JSON.parse(text); } catch { throw new Error('That file is not a look'); }
      const l = { ...LookFile.clean(raw), id: `mine-${Date.now()}` }; lookId = l.id; await Sill.patch({ myLooks: [...S.myLooks, l] }); all();
    });
    else if (d.gadget) { places = null; chosen = d.gadget; all(); }
    else if (d.accent) { Sill.patch({ style: { ...S.style, accent: d.accent } }); }
    else if (d.macaccent) { set('mac.accent', +d.macaccent, true); all(); }
    else if (d.place && chosen === 'world') { const c = places[d.place]; places = null; Sill.patch({ world: [...S.world, { name: c.name, tz: c.tz }].slice(0, 5) }); }
    else if (d.place) { const place = places[d.place]; places = null; Sill.patch({ weather: { ...S.weather, place } }); weather(); }
    else if (d.zone) { zone = d.zone; all(); attempt(() => Sill.call('tile', { zone: d.zone })); }
    else if (d.keep) Sill.patch({ focus: { ...S.focus, keep: [...S.focus.keep, d.keep] } });
    else if (d.unkeep) Sill.patch({ focus: { ...S.focus, keep: S.focus.keep.filter(b => b !== d.unkeep) } });
    else if (d.act) { await attempt(() => Sill.call('appAct', { action: d.act, pid: +d.pid })); setTimeout(loadRunning, 300); }
    else if ('hideOthers' in d) { const n = await attempt(() => Sill.call('hideOthers')); if (n != null) toast(n ? `${n} ${n === 1 ? 'app' : 'apps'} hidden` : 'Nothing else to hide'); setTimeout(loadRunning, 300); }
    else if ('focus' in d) attempt(() => Sill.call('focus', { on: !Sill.mac.focus, minutes }));
    else if (d.bring) { const w = S.workspaces.find(w => w.id === d.bring); attempt(() => Sill.call('restoreWorkspace', { windows: w.windows })); }
    else if (d.unsave) { const keys = { ...S.keys }; delete keys[`workspace-${d.unsave}`]; arrangement = null; Sill.patch({ workspaces: S.workspaces.filter(w => w.id !== d.unsave), keys }); }
    else if (d.record) record(d.record);
    else if ('clean' in d) attempt(() => Sill.call('clean'));
    else if ('shots' in d) attempt(() => Sill.call('pickShots'));
    else if ('shotsReset' in d) set('mac.shotFolder', '~/Desktop', true);
    else if ('tidy' in d) { const kinds = Object.keys(plan.counts).filter(k => !skipped.has(k)), n = await attempt(() => Sill.call('tidy', { kinds, ...way })); if (n != null) toast(`${n} ${n === 1 ? 'file' : 'files'} sorted`); scan(); }
    else if ('untidy' in d) { const n = await attempt(() => Sill.call('untidy')); if (n != null) toast(`${n} ${n === 1 ? 'file is' : 'files are'} back where ${n === 1 ? 'it was' : 'they were'}`); scan(); }
    else if ('allow' in d) Sill.call('askWindows');
    else if ('restore' in d) attempt(() => Sill.call('restore'));
  });
  // Asks GitHub only when the button is pressed.
  async function checkUpdate() {
    if (fresh) { attempt(() => Sill.call('web', { url: 'https://github.com/ethanyen-nthu/sill/releases/latest' })); return; }
    update = 'Checking…'; controls();
    try {
      const reply = await fetch('https://api.github.com/repos/ethanyen-nthu/sill/releases/latest');
      if (reply.status !== 404 && !reply.ok) throw new Error();
      const latest = reply.ok ? (await reply.json()).tag_name : ''; fresh = !!latest && newer(Sill.version, latest);
      update = fresh ? `${String(latest).replace(/^v/, '')} is available` : 'This is the newest version';
    } catch { update = 'GitHub did not answer. Try again later.'; }
    controls();
  }
  async function loadRunning() { running = await Sill.call('running').catch(() => []); if (section === 'focus') { strip(); controls(); } }

  // ---- Recording a shortcut ----
  function record(name) { recording = recording === name ? null : name; Sill.call('recording', { on: !!recording }); all(); }
  document.addEventListener('keydown', e => {
    if (!recording) return;
    e.preventDefault(); e.stopImmediatePropagation();
    if (e.key === 'Escape') { record(recording); return; }
    let made = null;
    if (!((e.key === 'Backspace' || e.key === 'Delete') && !e.metaKey && !e.ctrlKey && !e.altKey)) { made = Keys.read(e); if (!made) return; if (made.reason) { toast(made.reason); return; } }
    const name = recording, keys = { ...S.keys, [name]: made };
    // One set of keys does one thing: whatever had it before gives it up.
    if (made) for (const other of ['panel', 'island', 'clean', 'focus', 'hideOthers', 'color', 'break', 'standBy', ...Object.keys(ZONES), ...S.workspaces.map(w => `workspace-${w.id}`)]) if (other !== name && Keys.label(other, S) === made.label) { keys[other] = null; toast(`${made.label} now belongs to this shortcut only`); }
    recording = null; Sill.patch({ keys }); Sill.call('recording', { on: false }); all();
  }, true);
  window.addEventListener('blur', () => { if (recording) record(recording); });

  // Command Z steps back through changes, except while typing.
  const past = [], patch = Sill.patch; let undoing = false;
  Sill.patch = changes => { if (!undoing) { past.push(Object.fromEntries(Object.keys(changes).map(k => [k, copy(S[k] ?? null)]))); if (past.length > 60) past.shift(); } return patch(changes); };
  document.addEventListener('keydown', e => {
    if (e.metaKey && !e.shiftKey && e.key === 'z' && !e.target.matches('input[type=text]')) {
      e.preventDefault(); const last = past.pop(); if (!last) return;
      undoing = true; Sill.patch(last); undoing = false;
      if (last.background) sendBackground(last.background);
    }
    if (!$('#news').open && e.metaKey && +e.key >= 1 && +e.key <= 9) { e.preventDefault(); $$('#nav button')[e.key - 1].click(); }
  });
  // Pointing at a layout shows it. Clicking moves the window you were last working in.
  $('#strip').addEventListener('pointerover', e => { const z = e.target.closest('[data-over]'); if (z && (z.dataset.over !== zone || arrangement)) { zone = z.dataset.over; arrangement = null; $$('[data-over]', $('#strip')).forEach(b => b.classList.toggle('on', b === z)); $('#strip')._html = ''; stage(); } });
  $('#inspector').addEventListener('pointerover', e => { const w = e.target.closest('[data-arrangement]'); if (w && w.dataset.arrangement !== arrangement) { arrangement = w.dataset.arrangement; stage(); } });
  let could = Sill.mac.windowsAllowed;
  Sill.on('mac', mac => { if (mac.windowsAllowed && !could) { toast('Sill can move windows now'); if (inApps()) loadMenus(); } could = mac.windowsAllowed; });
  Sill.on('state', all); Sill.on('icons', () => { dockPictures.clear(); if (section !== 'icons') { $('#strip')._html = ''; const x = $('.extras'); if (x) x._html = ''; all(); } }); Sill.on('dock', all);
  Sill.on('claude', () => { if (section === 'home') { if (!document.activeElement?.matches('input[type=text]')) controls(); } if (inApps() || section === 'island') { stage(); if (inApps()) strip(); if (inApps() && !document.activeElement?.matches('input[type=text]')) controls(); } }); Sill.on('mac', all); Sill.on('screens', all);
  new ResizeObserver(stage).observe($('#stageArea'));
  const playing = () => S.gadgets.music.on ? Gadgets.loadTrack().catch(() => {}) : null;
  setInterval(async () => { if (document.hidden) return; await playing(); stage(); if (section === 'focus') loadRunning(); }, 5000);
  await document.fonts.ready;
  document.body.dataset.section = section; document.body.dataset.sections = Object.keys(SECTIONS).join(); nav(); all();
  if (S.seen !== '3.0') {
    const first = !Object.keys(Sill.saved).length;
    const lines = first ? [['looks', 'Start with a look', 'It changes the background, gadgets and colors together.'], ['island', 'Move the pointer into the camera', 'The island has music, timers, your apps and more.'], ['appicons', 'Match your app icons', 'In the color of your background, all of them or only some.'], ['restore', 'Changed your mind?', 'Restore, under Mac, puts your original settings back.']]
      : [['island', 'Now over full-screen apps too', 'The island, the glow and the side panel are on every screen.'], ['claude', 'Claude beside the camera', 'Working, done or needs you, with your real 5-hour and weekly limits.'], ['appicons', 'App icons that match', 'Every app, or only the ones you tick, in your background’s color.'], ['files', 'Get organized', 'Tidy Desktop and Downloads, arrange the Dock, and group your apps.']];
    const box = $('#news'); box.innerHTML = `<h1>${first ? 'Welcome to Sill' : 'New in Sill 3.0'}</h1><ul>${lines.map(([g, title, text]) => `<li>${icon(g, 22)}<div><b>${title}</b><p>${text}</p></div></li>`).join('')}</ul><form method="dialog"><button class="main">${first ? 'Choose a Look' : 'Continue'}</button></form>`;
    box.addEventListener('close', () => Sill.patch({ seen: '3.0' })); box.showModal();
  } guessCity().then(weather);
  Gadgets.loadStats().then(stage).catch(() => {});
  // Opened with --look: apply it straight away.
  if (Sill.wanted) { const id = Object.keys(allLooks()).find(k => [k, allLooks()[k].name.toLowerCase()].includes(Sill.wanted.toLowerCase())); if (id) { lookId = id; all(); working(useLook); } else toast(`There is no look called ${Sill.wanted}`); }
})();
