// Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
// The island behind the camera notch: a small board of tiles that each person fills themselves.
const Island = (() => {
  const pictures = new Map();
  let badges = {}, level = .5, clips = [], sum = '', error = '', held = null;

  // ---- What can go on it ----
  // Width and height count columns and rows. The board is eight columns wide.
  const TOOLS = {
    music: { name: 'Music', w: 4, h: 1 }, volume: { name: 'Volume', w: 2, h: 1 }, timer: { name: 'Timer', w: 2, h: 1 }, calc: { name: 'Calculator', w: 3, h: 2 },
    lyrics: { name: 'LyricBar', w: 3, h: 1 }, shelf: { name: 'File Shelf', w: 4, h: 1 }, todo: { name: 'To-do', w: 3, h: 2 }, notes: { name: 'Notes', w: 3, h: 2 }, clips: { name: 'Clipboard', w: 3, h: 2, icon: 'clipboard' },
    weather: { name: 'Weather', w: 2, h: 1 }, events: { name: 'Up Next', w: 3, h: 1 }, stats: { name: 'This Mac', w: 2, h: 1, icon: 'system' }, windows: { name: 'Windows', w: 4, h: 1 },
  };
  const DOES = {
    focus: { name: 'Focus', on: () => Sill.mac.focus, cmd: 'focus', args: () => ({ on: !Sill.mac.focus }) },
    dark: { name: 'Dark Mode', on: () => Sill.mac.dark, cmd: 'mac', args: () => ({ changes: { dark: !Sill.mac.dark } }) },
    awake: { name: 'Awake', on: () => Sill.mac.awake, cmd: 'awake', args: () => ({ on: !Sill.mac.awake }) },
    clean: { name: 'Clean Up', on: () => Sill.mac.clean, cmd: 'clean' },
    color: { name: 'Pick Color', icon: 'picker', cmd: 'pickColor' }, standby: { name: 'Stand By', cmd: 'standBy' }, breaks: { name: 'Break', cmd: 'breakNow' },
    hideOthers: { name: 'Hide Apps', icon: 'layers', cmd: 'hideOthers' }, showAll: { name: 'Show Apps', icon: 'eye', cmd: 'showAll' },
    gadgets: { name: 'Gadgets', on: () => !Sill.state.gadgetsHidden, patch: () => ({ gadgetsHidden: !Sill.state.gadgetsHidden }) },
    panel: { name: 'Side Panel', cmd: 'sidePanel' },
  };
  const key = t => [t.k, t.id || t.path || t.url || ''].join(':');
  const size = t => TOOLS[t.k] || { w: 1, h: 1 };
  const label = t => TOOLS[t.k]?.name || DOES[t.id]?.name || t.name;
  const glyph = t => t.k === 'do' ? DOES[t.id]?.icon || t.id : t.k === 'link' ? 'web' : t.k === 'folder' ? 'folder' : t.k === 'app' ? 'app' : TOOLS[t.k]?.icon || t.k;
  const known = t => t && ((TOOLS[t.k] && (t.k !== 'lyrics' || Sill.lyricBar)) || (t.k === 'do' && DOES[t.id]) || (['app', 'folder'].includes(t.k) && t.path) || (t.k === 'link' && t.url));

  // ---- Drawing ----
  const picture = path => `<span class="i-pic" data-icon="${esc(path)}">${pictures.has(path) ? `<img src="${pictures.get(path)}" alt="" draggable="false">` : ''}${badges[path] ? `<span class="i-badge">${esc(badges[path])}</span>` : ''}</span>`;
  const words = (title, note) => `<span class="i-text"><b>${esc(title)}</b>${note ? `<small>${esc(note)}</small>` : ''}</span>`;
  const PAD = ['7', '8', '9', '÷', 'C', '4', '5', '6', '×', '(', '1', '2', '3', '−', ')', '0', '.', '%', '+', '='];
  const answer = () => sum.trim() ? calculate(sum.replace(/−/g, '-')) ?? Units(sum) : null;
  const left = end => { const s = Math.max(0, Math.ceil((end - Date.now()) / 1000)), two = n => String(n).padStart(2, '0'); return s >= 3600 ? `${Math.floor(s / 3600)}:${two(Math.floor(s / 60) % 60)}:${two(s % 60)}` : `${Math.floor(s / 60)}:${two(s % 60)}`; };
  const draw = {
    music(s, f) {
      const t = f.track, b = (id, name, g, n = 19) => `<button class="i-round" data-music="${id}" aria-label="${name}">${icon(g, n)}</button>`;
      if (!t?.title) return `<div class="i-line"><span class="i-art">${icon('music', 20)}</span>${words('Nothing playing', 'Spotify or Music')}</div>`;
      return `<div class="i-line"><span class="i-art"${t.art ? ` style="background-image:url('${esc(t.art)}')"` : ''}>${t.art ? '' : icon('music', 20)}</span>${words(t.title, t.artist)}<span class="i-keys">${b('previous', 'Previous', 'back')}${b('playpause', t.playing ? 'Pause' : 'Play', t.playing ? 'pause' : 'play', 22)}${b('next', 'Next', 'forward')}</span></div>`;
    },
    volume: () => level === null ? `<div class="i-line">${words('Volume', 'Fixed on this output')}</div>` : `<div class="i-line" style="gap:6px;padding:0 13px 0 7px"><button class="i-round" data-mute aria-label="${level ? 'Mute' : 'Sound on'}">${icon(level ? 'volume' : 'mute', 19)}</button><input type="range" min="0" max="1" step=".01" value="${level}" style="--fill:${level}" aria-label="Volume" data-level></div>`,
    timer: s => s.timer?.end > Date.now() ? `<div class="i-line">${icon('timer', 19)}<span class="i-text i-big" data-clock>${left(s.timer.end)}</span><button class="i-round" data-timer="0" aria-label="Stop the timer">${icon('x', 17)}</button></div>` : `<div class="i-pair" role="group" aria-label="Timer, minutes">${[5, 15, 25].map(n => `<button class="i-word" data-timer="${n}" aria-label="${n} minutes">${n}m</button>`).join('')}</div>`,
    calc() { const a = answer(); return `<div class="i-calc"><div class="i-sum"><input id="i-sum" value="${esc(sum)}" placeholder="Calculate" aria-label="Calculate" spellcheck="false" autocomplete="off">${a === null ? '' : `<button data-answer title="Copy">${esc(a)}</button>`}</div><div class="i-pad">${PAD.map(k => `<button data-pad="${k}"${k === '=' ? ' class="eq"' : ''}${k === 'C' ? ' aria-label="Clear"' : ''}>${k}</button>`).join('')}</div></div>`; },
    lyrics: () => `<div class="i-line" style="padding:0 9px 0 11px;gap:8px">${picture(Sill.lyricBar)}<span class="i-text"><b>LyricBar</b></span><span class="i-keys">${[['lyrics', 'Floating lyrics', 'lyrics'], ['topbar', 'Lyrics in the menu bar', 'island'], ['fullscreen', 'Full-screen lyrics', 'maximize']].map(([a, n, g]) => `<button class="i-round" data-lyric="${a}" aria-label="${n}" title="${n}">${icon(g, 18)}</button>`).join('')}</span></div>`,
    shelf: s => `<div class="i-shelf">${s.shelf.length ? `<div class="i-files">${s.shelf.map((f, i) => `<span class="i-file"><button data-file="${esc(f.path)}" title="${esc(f.name)}" aria-label="Open ${esc(f.name)}">${picture(f.path)}</button><button class="i-off" data-unshelf="${i}" aria-label="Take ${esc(f.name)} off the shelf">${icon('x', 11)}</button></span>`).join('')}</div><button class="i-round" data-airdrop aria-label="Send with AirDrop" title="AirDrop">${icon('airdrop', 18)}</button>` : `<div class="i-line" style="padding:0 5px">${icon('shelf', 20)}${words('Drop files here', 'Drag them out again anywhere')}</div>`}</div>`,
    todo: s => `<div class="i-list"><ul>${s.todos.map((t, i) => `<li><button data-todo="${i}" class="${t.done ? 'i-done' : ''}" aria-pressed="${t.done}"><i class="i-box">${t.done ? icon('check', 11) : ''}</i><span>${esc(t.text)}</span></button></li>`).join('')}</ul><form data-form="todo"><input id="i-todo" placeholder="Add a to-do" aria-label="Add a to-do" maxlength="140" autocomplete="off"></form></div>`,
    notes: s => `<textarea class="i-note" id="i-notes" placeholder="Write anything" aria-label="Notes" spellcheck="false">${esc(s.notes)}</textarea>`,
    clips: s => s.clipboard ? `<div class="i-list">${clips.length ? `<ul>${clips.slice(0, 20).map((c, i) => `<li><button data-clip="${i}"><span>${esc(c.trim().slice(0, 90))}</span></button></li>`).join('')}</ul>` : '<p class="i-empty">Text you copy from now on shows up here.</p>'}</div>` : `<div class="i-list" style="justify-content:center;align-items:center;gap:10px"><p class="i-empty">Keep the text you copy here</p><button class="i-word" data-clips-on>Turn On</button></div>`,
    weather(s, f) { if (!s.weather.place || !f.forecast) return `<div class="i-line">${icon('cloudsun', 24)}${words('Weather', s.weather.place ? 'Loading' : 'Choose a city')}</div>`; const [name, g] = Gadgets.kinds(f.forecast.current.weather_code); return `<div class="i-line">${icon(g, 26)}<span class="i-text"><b class="i-big">${Math.round(f.forecast.current.temperature_2m)}°</b><small>${esc(name)}</small></span></div>`; },
    events(s, f) {
      if (f.agenda && !f.agenda.allowed) return `<div class="i-line">${icon('events', 22)}${words('Up Next')}<button class="i-word" data-calendar>Allow…</button></div>`;
      const now = Date.now(), next = f.agenda?.items?.find(e => !e.allDay && e.end > now) || f.agenda?.items?.[0]; if (!next) return `<div class="i-line">${icon('events', 22)}${words('Nothing coming up', 'The next seven days')}</div>`;
      const at = new Date(next.start), day = at.toDateString() === new Date().toDateString() ? '' : `${at.toLocaleDateString('en-GB', { weekday: 'short' })} `;
      return `<div class="i-line">${icon('events', 22)}${words(next.title, next.allDay ? `${day || 'Today '}all day` : next.start <= now ? 'Now' : `${day}${at.toLocaleTimeString('en-GB', { hour: s.clock.day24 ? '2-digit' : 'numeric', minute: '2-digit', hour12: !s.clock.day24 })}`)}</div>`;
    },
    stats: (s, f) => `<div class="i-line" style="justify-content:space-around">${[['cpu', 'Processor'], ['memory', 'Memory'], ['disk', 'Disk']].map(([k, n]) => `<span style="display:grid;justify-items:center;gap:4px" title="${n}">${icon(k, 18)}<span style="font-variant-numeric:tabular-nums">${f.stats ? `${Math.round(f.stats[k] * 100)}%` : '…'}</span></span>`).join('')}</div>`,
    windows: () => Sill.mac.windowsAllowed ? `<div class="i-zones">${['left', 'right', 'leftThird', 'middleThird', 'rightThird', 'fill', 'putBack'].map(z => `<button data-zone="${z}" title="${ZONES[z][0]}" aria-label="${ZONES[z][0]}">${zoneIcon(z)}</button>`).join('')}</div>` : `<div class="i-line">${icon('windows', 22)}${words('Move Window', 'Needs Accessibility')}<button class="i-word" data-allow>Allow…</button></div>`,
  };
  function small(t) {
    if (t.k === 'do') { const d = DOES[t.id], on = d.on?.(); return `<button class="i-small" data-do="${t.id}"${d.on ? ` aria-pressed="${!!on}"` : ''}><span class="i-pic glyph">${icon(glyph(t), 19)}</span><span>${d.name}</span></button>`; }
    const pic = t.k === 'link' ? `<span class="i-pic glyph">${icon('web', 19)}</span>` : picture(t.path);
    return `<button class="i-small" data-${t.k === 'link' ? 'link' : 'open'}="${esc(t.url || t.path)}" title="${esc(t.name)}">${pic}<span>${esc(t.name)}</span></button>`;
  }
  const inside = (t, state, facts) => TOOLS[t.k] ? draw[t.k](state, facts) : small(t);

  // Redraws only the tiles that changed, and never one that is being typed in.
  function render(root, state, facts, shape) {
    if (!root.firstChild) root.innerHTML = '<div class="i-shape"></div><header class="i-top"></header><div class="i-tiles"></div><p class="i-error" role="status"></p>';
    root.classList.add('isle'); root.style.setProperty('--top', `${shape.top || 30}px`); root.style.setProperty('--room', `${shape.room || 900}px`);
    const colors = themeVars(state.style, state.background); root.style.setProperty('--accent', colors['--g-accent']); root.style.setProperty('--on-accent', colors['--g-on-accent']);
    const battery = facts.stats?.battery, top = `<div><button data-panel>${icon('search', 16)}Search</button></div><div>${battery == null ? '' : `<span class="i-power">${icon(facts.stats.charging ? 'charge' : 'battery', 17)}${Math.round(battery * 100)}%</span>`}<button data-settings aria-label="Customize" title="Customize">${icon('sliders', 16)}</button></div>`;
    const head = $('.i-top', root); if (head._html !== top) { head._html = top; head.innerHTML = top; }
    const box = $('.i-tiles', root), items = state.island.items.filter(known), wanted = items.map(key);
    if (items.length ? box.querySelector('.i-none') : !box.querySelector('.i-none')) box.innerHTML = items.length ? '' : '<p class="i-none" style="grid-column:1/-1">Nothing here yet. Add tiles under Island in Sill.</p>';
    for (const old of $$('[data-tile]', box)) if (!wanted.includes(old.dataset.tile)) old.remove();
    const there = new Map($$('[data-tile]', box).map(n => [n.dataset.tile, n]));
    items.forEach((t, i) => {
      let node = there.get(wanted[i]); const { w, h } = size(t), html = inside(t, state, facts);
      if (!node) { node = document.createElement('div'); node.dataset.tile = wanted[i]; node.className = `i-tile${TOOLS[t.k] ? '' : ' small'}${t.k === 'shelf' ? ' i-shelf-tile' : ''}`; node.style.setProperty('--w', w); node.style.setProperty('--h', h); }
      if (box.children[i] !== node) box.insertBefore(node, box.children[i] || null);
      if (node._html === html || (node.contains(document.activeElement) && document.activeElement.matches('input, textarea')) || node === held) return;
      node._html = html; const scroll = $('.i-files, ul', node)?.scrollLeft; node.innerHTML = html; if (scroll) $('.i-files', node).scrollLeft = scroll;
    });
    const told = $('.i-error', root); if (told.textContent !== error) told.textContent = error;
    loadPictures(root);
  }
  async function loadPictures(root) {
    for (const spot of $$('[data-icon]', root)) {
      if ($('img', spot)) continue; const path = spot.dataset.icon; if (!path) continue;
      if (!pictures.has(path)) { const data = await Sill.call('icon', { path }).catch(() => null); if (!data) { spot.dataset.icon = ''; continue; } pictures.set(path, data); }
      if (!$('img', spot)) spot.insertAdjacentHTML('afterbegin', `<img src="${pictures.get(path)}" alt="" draggable="false">`);
    }
  }

  // ---- The real one ----
  async function live(root) {
    await Sill.start();
    const s = Sill.state; if (!Sill.saved.island) Sill.patch({ island: s.island });
    root.innerHTML = '<section id="i-board" aria-label="Island"></section><aside class="isle i-notice" id="i-notice" role="status"><div class="i-shape"></div><p></p></aside>';
    const board = $('#i-board'), note = $('#i-notice'); let shape = { top: 32, notch: 186, room: 900 }, open = false, told = 0, beat = 0, saving, before = .5;
    const has = k => s.island.items.some(t => t.k === k);
    const draw = () => { render(board, s, Gadgets.facts(), shape); const h = Math.ceil(board.offsetHeight) + 26; if (h !== told) { told = h; Sill.call('islandSize', { height: h }); } fold(board); };
    // How small the shape has to be to hide in the notch.
    function fold(node) { const wide = shape.notch || 120; node.style.setProperty('--sx', Math.min(1, wide / node.offsetWidth)); node.style.setProperty('--sy', shape.notch ? Math.min(1, shape.top / Math.max(1, node.offsetHeight)) : .02); }
    const ask = async (cmd, args) => { try { const v = await Sill.call(cmd, args); if (error) { error = ''; draw(); } return v; } catch (e) { error = e.message; draw(); } };
    async function facts() {
      const jobs = [Gadgets.loadStats()]; beat++;
      if (has('music')) jobs.push(Gadgets.loadTrack().then(() => new Promise(r => setTimeout(r, 450))).then(Gadgets.loadTrack));
      if (has('volume') && !board.querySelector('[data-level]:active')) jobs.push(Sill.call('volume').then(v => { level = v; }));
      if (has('events')) jobs.push(Gadgets.loadAgenda());
      if (has('weather')) jobs.push(Gadgets.loadWeather(s));
      if (has('clips') && s.clipboard) jobs.push(Sill.call('clips').then(c => { clips = c; }));
      await Promise.allSettled(jobs.map(j => j.then(() => { if (open) draw(); })));
    }
    draw();
    setInterval(() => { if (!open) return; const c = $('[data-clock]', board); if (c && s.timer) { c.textContent = left(s.timer.end); if (s.timer.end <= Date.now()) draw(); } }, 250);
    setInterval(() => { if (open) facts(); }, 2500);
    const shut = node => { if (!node.classList.contains('open')) return; node.classList.remove('open'); node.classList.add('closing'); setTimeout(() => node.classList.remove('closing'), 260); };
    Sill.on('island', e => {
      if (e.top) shape = { ...shape, ...e }; held = null;
      if (e.mode === 'open') { open = true; board.classList.toggle('covered', !!e.covered); error = ''; note.classList.remove('open', 'closing'); draw(); void board.offsetHeight; board.classList.add('open'); if (e.focus) $('button', board)?.focus({ preventScroll: true }); facts(); }
      else if (e.mode === 'cover') { board.classList.toggle('covered', e.covered); draw(); }
      else if (e.mode === 'notice') {
        board.classList.remove('open', 'closing'); open = false; note.style.setProperty('--top', `${shape.top}px`); $('p', note).innerHTML = `${e.path && pictures.has(e.path) ? `<img src="${pictures.get(e.path)}" alt="">` : icon(e.glyph, 18)}<span>${esc(e.text)}</span>`; fold(note);
        if (e.path && !pictures.has(e.path)) Sill.call('icon', { path: e.path }).then(d => { if (d) { pictures.set(e.path, d); const g = $('p svg', note); if (g) g.outerHTML = `<img src="${d}" alt="">`; } }).catch(() => {});
        void note.offsetHeight; note.classList.add('open');
      } else { open = false; shut(board); shut(note); if (board.contains(document.activeElement)) document.activeElement.blur(); }
    });
    Sill.on('badges', b => { badges = b; for (const t of $$('[data-tile]', board)) if (t.querySelector('[data-icon]')) t._html = ''; if (open) draw(); });
    // A tile is left alone while it is pressed. A drag to another app ends without telling the page.
    board.addEventListener('pointerdown', e => { held = e.target.closest('[data-tile]'); });
    for (const event of ['pointerup', 'pointercancel', 'blur']) window.addEventListener(event, () => { held = null; });
    Sill.on('state', c => { if (c.shelf) held = null; if (open || c.island) draw(); }); Sill.on('mac', () => { if (open) draw(); });
    const redrawTile = k => { const n = $(`[data-tile^="${k}:"]`, board); if (n) { n._html = ''; n.innerHTML = draws(k); n._html = n.innerHTML; } };
    const draws = k => inside({ k }, s, Gadgets.facts());
    function press(k) {
      const box = $('#i-sum', board), at = box === document.activeElement ? box.selectionStart : sum.length;
      if (k === 'C') sum = ''; else if (k === '=') { const a = answer(); if (a !== null) sum = a; } else sum = sum.slice(0, at) + k + sum.slice(at);
      const typing = box === document.activeElement; if (typing) box.blur(); redrawTile('calc'); if (typing) { const n = $('#i-sum', board); n.focus(); const p = k === 'C' || k === '=' ? sum.length : at + 1; n.setSelectionRange(p, p); }
    }
    board.addEventListener('focusin', e => { if (e.target.matches('input:not([type=range]), textarea')) Sill.call('islandHold', { on: true }); });
    board.addEventListener('focusout', e => { if (e.target.matches('input:not([type=range]), textarea')) Sill.call('islandHold', { on: false }); });
    window.addEventListener('blur', () => { if (document.activeElement !== document.body) document.activeElement?.blur(); });
    board.addEventListener('input', e => {
      const t = e.target;
      if ('level' in t.dataset) { level = +t.value; t.style.setProperty('--fill', level); Sill.call('setVolume', { level }); }
      if (t.id === 'i-sum') { sum = t.value; const a = answer(), row = t.parentElement; $('[data-answer]', row)?.remove(); if (a !== null) row.insertAdjacentHTML('beforeend', `<button data-answer title="Copy">${esc(a)}</button>`); }
      if (t.id === 'i-notes') { clearTimeout(saving); const notes = t.value; saving = setTimeout(() => Sill.patch({ notes }), 350); }
    });
    board.addEventListener('submit', e => { e.preventDefault(); const box = $('#i-todo', board), text = box.value.trim(); if (!text) return; box.value = ''; box.blur(); Sill.patch({ todos: [...s.todos, { text, done: false }] }); const n = $('#i-todo', board); n.focus(); $('ul', n.closest('.i-list')).scrollTop = 1e5; });
    document.addEventListener('keydown', e => {
      if (e.isComposing) return;
      if (e.key === 'Escape') { e.preventDefault(); Sill.call('hideIsland'); }
      if (e.target.id === 'i-sum' && e.key === 'Enter') { e.preventDefault(); press('='); }
    });
    // The app is told which file is under the pointer, so a drag from there carries the real file.
    board.addEventListener('pointerover', e => { const f = e.target.closest('[data-file]'); Sill.call('dragFile', { path: f?.dataset.file ?? null }); });
    board.addEventListener('click', async e => {
      const b = e.target.closest('button'); if (!b) return; const d = b.dataset;
      if (d.open || d.file) ask('open', { path: d.open || d.file });
      else if (d.link) ask('web', { url: d.link });
      else if (d.do) { const x = DOES[d.do]; if (x.patch) Sill.patch(x.patch()); else ask(x.cmd, x.args?.() || {}); if (!x.on && !x.patch) Sill.call('hideIsland'); }
      else if (d.music) { await ask('music', { action: d.music }); setTimeout(facts, 350); }
      else if ('mute' in d) { if (level) { before = level; level = 0; } else level = before || .5; Sill.call('setVolume', { level }); redrawTile('volume'); }
      else if (d.timer) ask('timer', { minutes: +d.timer });
      else if (d.pad) press(d.pad);
      else if ('answer' in d) { await ask('copy', { text: b.textContent }); b.textContent = 'Copied'; setTimeout(() => redrawTile('calc'), 900); }
      else if (d.lyric) ask('lyricBar', { action: d.lyric });
      else if (d.unshelf) Sill.patch({ shelf: s.shelf.filter((_, i) => i !== +d.unshelf) });
      else if ('airdrop' in d) ask('airDrop', { paths: s.shelf.map(f => f.path) });
      else if (d.todo) { const todos = copy(s.todos), t = todos[d.todo]; t.done = !t.done; Sill.patch({ todos }); }
      else if (d.clip) { await ask('copy', { text: clips[d.clip] }); const was = $('span', b).textContent; $('span', b).textContent = 'Copied'; setTimeout(() => { if (b.isConnected) $('span', b).textContent = was; }, 900); }
      else if ('clipsOn' in d) Sill.patch({ clipboard: true });
      else if ('calendar' in d) { ask('askCalendar'); }
      else if (d.zone) ask('tile', { zone: d.zone });
      else if ('allow' in d) { ask('askWindows'); Sill.call('hideIsland'); }
      else if ('panel' in d) ask('sidePanel');
      else if ('settings' in d) ask('settings');
    });
  }
  return { live, render, TOOLS, DOES, key, label, glyph, known };
})();
