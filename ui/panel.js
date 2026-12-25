// Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
// The panel at the edge of the screen: search, apps, open windows, the clipboard and switches.
const Panel = (() => {
  const icons = new Map();
  let apps = [], running = [], windows = [], clips = [], files = [], query = '', picked = 0, error = '', tab = 'home', asking;
  const PANEL_ZONES = ['left', 'right', 'leftThird', 'middleThird', 'rightThird', 'fill', 'arrange', 'topLeft', 'topRight', 'bottomLeft', 'bottomRight', 'center', 'nextDisplay', 'putBack'];

  const rank = (name, q) => { const n = name.toLowerCase(); return n.startsWith(q) ? 0 : n.split(/[\s-]+/).some(w => w.startsWith(q)) ? 1 : n.includes(q) ? 2 : 9; };
  const best = (list, q, name, most) => list.map(x => [Math.min(...name(x).map(n => rank(n, q))), x]).filter(r => r[0] < 9).sort((x, y) => x[0] - y[0]).slice(0, most).map(r => r[1]);
  // Things Sill can do, found by typing. Each one says what it will do now.
  function commands() {
    const m = Sill.mac, s = Sill.state, mac = (id, on, off) => ({ text: m[id] ? off : on, words: [on, off], run: () => ({ cmd: 'mac', args: { changes: { [id]: !m[id] } } }) });
    return [
      { text: m.focus ? 'End Focus' : 'Start Focus', words: ['focus', 'dim'], glyph: 'focus', run: () => ({ cmd: 'focus', args: { on: !m.focus } }) },
      { text: 'Hide Other Apps', words: ['hide other apps', 'background apps'], glyph: 'clean', run: () => ({ cmd: 'hideOthers' }) },
      { text: 'Show Hidden Apps', words: ['show hidden apps'], glyph: 'eye', run: () => ({ cmd: 'showAll' }) },
      { text: 'Pick a Color', words: ['pick a color', 'color picker', 'colour picker'], note: 'Copies its code', glyph: 'picker', run: () => ({ cmd: 'pickColor' }) },
      { text: 'Stand By', words: ['stand by', 'standby', 'big clock'], note: 'A full-screen clock', glyph: 'standby', run: () => ({ cmd: 'standBy' }) },
      { text: 'Take a Break', words: ['take a break', 'breathe'], glyph: 'breaks', run: () => ({ cmd: 'breakNow' }) },
      { text: m.clean ? 'Show Desktop Files' : 'Clean Desktop', words: ['clean desktop', 'show desktop files'], glyph: 'clean', run: () => ({ cmd: 'clean' }) },
      { ...mac('dark', 'Turn On Dark Mode', 'Turn On Light Mode'), words: ['dark mode', 'light mode'], glyph: 'dark' },
      { ...mac('dockHide', 'Hide the Dock', 'Show the Dock'), words: ['hide the dock', 'show the dock'], glyph: 'dock' },
      { text: m.awake ? 'Let the Mac Sleep' : 'Keep Awake', words: ['keep awake', 'let the mac sleep'], glyph: 'awake', run: () => ({ cmd: 'awake', args: { on: !m.awake } }) },
      { text: s.gadgetsHidden ? 'Show Gadgets' : 'Hide Gadgets', words: ['show gadgets', 'hide gadgets'], glyph: 'gadgets', run: () => ({ patch: { gadgetsHidden: !s.gadgetsHidden } }) },
      ...Object.entries(Studio.looks()).map(([id, l]) => ({ text: `Apply ${l.name}`, words: [l.name, 'look'], note: 'Look', glyph: 'looks', run: () => ({ cmd: 'applyLook', args: { id } }) })),
      ...Object.entries(ZONES).map(([id, z]) => ({ text: z[0], words: [z[0]], note: 'Move window', glyph: 'windows', run: () => ({ cmd: 'tile', args: { zone: id } }) })),
    ];
  }
  // Short sentences: "timer 10", "todo buy milk", "note call back on Monday".
  function sentence(text) {
    const timer = text.match(/^(?:timer|focus)\s+(\d{1,3})(?:\s*m(?:in(?:utes?)?)?)?$/i), item = text.match(/^(todo|to-do|note)\s+(.+)$/i);
    if (timer && +timer[1] > 0) { const n = +timer[1], focus = /^focus/i.test(text); return { kind: 'do', text: `${focus ? 'Focus' : 'Timer'} for ${n} ${n === 1 ? 'Minute' : 'Minutes'}`, glyph: focus ? 'focus' : 'timer', run: () => focus ? { cmd: 'focus', args: { on: true, minutes: n } } : { cmd: 'timer', args: { minutes: n } } }; }
    if (item) return { kind: 'do', text: item[2], note: /^note/i.test(item[1]) ? 'Add to Notes' : 'Add to To-do', glyph: /^note/i.test(item[1]) ? 'notes' : 'todo', run: () => ({ patch: /^note/i.test(item[1]) ? { notes: [Sill.state.notes.trimEnd(), item[2]].filter(Boolean).join('\n') } : { todos: [...Sill.state.todos, { text: item[2].slice(0, 140), done: false }] } }) };
    return null;
  }
  // The web comes last, so your own things always win.
  function online(text) {
    const q = text.toLowerCase(), [first, ...rest] = text.split(/\s+/), out = [], fill = (url, words) => url.replaceAll('%s', encodeURIComponent(words));
    for (const l of Sill.state.links) {
      const own = l.url.includes('%s'), name = l.name.toLowerCase();
      if (own && rest.length && first.toLowerCase() === name.split(' ')[0]) out.push({ kind: 'web', text: rest.join(' '), note: `Search ${l.name}`, glyph: 'search', url: fill(l.url, rest.join(' ')) });
      else if (rank(l.name, q) < 9) out.push({ kind: 'web', text: l.name, note: 'Link', glyph: 'link', url: own ? new URL(l.url.replaceAll('%s', '')).origin : l.url });
    }
    const address = webAddress(text), engine = ENGINES[Sill.state.engine] || ENGINES.google;
    return { links: out.slice(0, 4), last: [...(address ? [{ kind: 'web', text, note: 'Open website', glyph: 'web', url: address }] : []), { kind: 'web', text, note: `Search ${engine[0]}`, glyph: 'web', url: fill(engine[1], text) }] };
  }
  // Everything a search can find, in one list, so the arrow keys and Return work the same for all of it.
  function matches() {
    const q = query.trim().toLowerCase(); if (!q) return [];
    const sum = calculate(q) ?? Units(q), said = sentence(query.trim()), web = online(query.trim());
    return [...(sum === null ? [] : [{ kind: 'sum', text: sum, note: 'Copy', glyph: Units(q) ? 'units' : 'sum' }]),
      ...best(apps, q, a => [a.name], 5).map(a => ({ kind: 'app', text: a.name, path: a.path })),
      ...(said ? [said] : []),
      ...best(commands(), q, c => c.words, 4).map(c => ({ kind: 'do', ...c })),
      ...best(windows, q, w => [w.title, w.app], 4).filter(w => w.title !== w.app).map(w => ({ kind: 'window', text: w.title, note: w.app, path: w.path, id: w.id })), ...web.links,
      ...best(Sill.state.workspaces, q, w => [w.name], 3).map(w => ({ kind: 'workspace', text: w.name, note: 'Workspace', id: w.id })),
      ...files.map(f => ({ kind: 'file', text: f.name, note: f.folder, path: f.path })), ...(sum === null ? web.last : [])];
  }
  const picture = path => `<span class="p-icon" data-icon="${esc(path)}">${icons.has(path) ? `<img src="${icons.get(path)}" alt="">` : ''}</span>`;
  const glyph = name => `<span class="p-icon p-glyph">${icon(name, 18)}</span>`;
  const pinned = path => Sill.state.pins.some(p => p.path === path);

  const tabs = {
    home() {
      const s = Sill.state, m = Sill.mac, sw = (id, name, on, g) => `<button class="p-switch" data-switch="${id}" aria-pressed="${on}">${icon(g, 18)}<span>${name}</span></button>`;
      return `<section><h2>Apps</h2>${s.pins.length ? `<div class="p-apps">${s.pins.map(p => `<button data-open="${esc(p.path)}" title="${esc(p.name)}">${picture(p.path)}<span>${esc(p.name)}</span></button>`).join('')}</div>` : '<p class="p-empty">Search for an app and pin it here.</p>'}</section>
      <section><h2>Move Window</h2><div class="p-zones">${PANEL_ZONES.map(z => `<button data-zone="${z}" title="${ZONES[z][0]}" aria-label="${ZONES[z][0]}">${zoneIcon(z)}</button>`).join('')}</div></section>
      <section><h2>Controls</h2><div class="p-switches">${sw('dark', 'Dark Mode', !!m.dark, 'dark')}${sw('awake', 'Keep Awake', !!m.awake, 'awake')}${sw('clean', 'Clean Desktop', !!m.clean, 'clean')}${sw('focus', 'Focus', !!m.focus, 'focus')}${sw('hideOthers', 'Hide Others', false, 'layers')}${sw('gadgets', 'Gadgets', !s.gadgetsHidden, 'gadgets')}</div></section>
      <section><h2>Folders</h2><ul class="p-folders">${s.folders.map((f, i) => `<li><button data-open="${esc(f.path)}">${icon('folder')}<span>${esc(f.name)}</span></button><button class="p-drop" data-drop="${i}" aria-label="Remove ${esc(f.name)}">${icon('x', 14)}</button></li>`).join('')}<li><button data-folder>${icon('plus')}<span>Add Folder</span></button></li></ul></section>`;
    },
    windows() {
      const s = Sill.state;
      const behind = running.filter(a => !a.front), list = behind.length ? `<section><h2>In the Background<button class="p-link" data-hide-all>Hide All</button></h2><ul class="p-results">${behind.map(a => `<li class="p-app"><button data-app="show" data-pid="${a.pid}">${picture(a.path)}<span><b>${esc(a.name)}</b><small>${a.hidden ? 'Hidden' : a.idle >= 1 ? `Not used for ${a.idle >= 60 ? `${Math.floor(a.idle / 60)} h` : `${a.idle} min`}` : 'Open'}</small></span></button>${a.hidden ? '' : `<button class="p-pin" data-app="hide" data-pid="${a.pid}">Hide</button>`}${a.bundle === 'com.apple.finder' ? '' : `<button class="p-pin" data-app="quit" data-pid="${a.pid}" aria-label="Quit ${esc(a.name)}">Quit</button>`}</li>`).join('')}</ul></section>` : '';
      if (!Sill.mac.windowsAllowed) return `${list}<section><h2>Open Windows</h2><p class="p-empty">To list and move windows, turn on Sill in Accessibility.</p><button class="p-action" data-allow>Allow…</button></section>`;
      return `${list}<section><h2>Open Windows</h2>${windows.length ? `<ul class="p-results">${windows.map(w => `<li><button data-jump="${w.id}">${picture(w.path)}<span><b>${esc(w.title)}</b><small>${esc(w.app)}${w.small ? ', in the Dock' : ''}</small></span></button></li>`).join('')}</ul>` : '<p class="p-empty">No windows are open on this desktop.</p>'}</section>
      <section><h2>Workspaces</h2>${s.workspaces.length ? `<ul class="p-folders">${s.workspaces.map(w => `<li><button data-workspace="${esc(w.id)}">${icon('workspace')}<span>${esc(w.name)}</span></button></li>`).join('')}</ul>` : '<p class="p-empty">Save an arrangement of windows under Windows in Sill, then bring it back here.</p>'}</section>`;
    },
    clips() {
      const kept = Sill.state.swatches, colors = `<section><h2>Colors<button class="p-link" data-pick>Pick…</button></h2>${kept.length ? `<div class="p-swatches">${kept.map(c => `<button data-swatch="${c}" title="Copy ${c}" aria-label="Copy ${c}" style="--c:${c}"></button>`).join('')}</div>` : '<p class="p-empty">Pick a color from anywhere on the screen.</p>'}</section>`;
      if (!Sill.state.clipboard) return `${colors}<section><h2>Copied</h2><p class="p-empty">Keeps the last 40 pieces of text you copy, until you quit Sill. Nothing is saved to disk, and passwords from password managers are skipped.</p><button class="p-action" data-clips-on>Turn On</button></section>`;
      return `${colors}<section><h2>Copied<button class="p-link" data-clips-clear${clips.length ? '' : ' hidden'}>Clear</button></h2>${clips.length ? `<ul class="p-clips">${clips.map((c, i) => `<li><button data-clip="${i}">${esc(c.trim().slice(0, 220))}</button></li>`).join('')}</ul>` : '<p class="p-empty">Text you copy from now on shows up here.</p>'}</section>`;
    },
  };
  function body() {
    if (query.trim()) {
      const found = matches();
      return `<ul class="p-results" role="listbox" id="p-results">${found.map((r, i) => `<li role="option" id="p-r${i}" aria-selected="${i === picked}"><button data-result="${i}">${r.path ? picture(r.path) : glyph(r.glyph || (r.kind === 'sum' ? 'sum' : 'workspace'))}<span><b>${esc(r.text)}</b>${r.note && r.kind !== 'sum' ? `<small>${esc(r.note)}</small>` : ''}</span></button>${r.kind === 'app' ? `<button class="p-pin" data-pin="${esc(r.path)}" aria-pressed="${pinned(r.path)}">${pinned(r.path) ? 'Unpin' : 'Pin'}</button>` : r.kind === 'sum' ? '<span class="p-pin">Copy</span>' : ''}</li>`).join('')}</ul>${!Sill.state.filesAsked && query.trim().length > 2 && calculate(query) === null ? `<button class="p-ask" data-files>${icon('folder', 16)}<span>Include Desktop, Documents and Downloads</span></button>` : ''}${found.length ? '' : `<p class="p-empty">Nothing found for “${esc(query.trim())}”.</p>`}`;
    }
    return tabs[tab]();
  }
  const bar = () => Object.entries({ home: 'Home', windows: 'Open', clips: 'Clipboard' }).map(([id, name]) => `<button role="tab" data-tab="${id}" aria-selected="${id === tab}">${name}</button>`).join('');
  function render(root) {
    applyTheme(root, { ...Sill.state.style, card: 'glass' }, Sill.state.background);
    root.innerHTML = `<div class="p-search">${icon('search')}<input id="p-query" placeholder="Search or type a command" aria-label="Search apps, windows and files, or calculate" role="combobox" aria-expanded="${!!query}" aria-controls="p-results" spellcheck="false" autocomplete="off"></div><div class="p-tabs" role="tablist">${bar()}</div><div class="p-body">${body()}</div><p class="p-error" role="status"></p><button class="p-more" data-settings>${icon('sliders', 16)}Customize…</button>`;
    loadIcons(root);
  }
  function redraw(root) {
    $('.p-body', root).innerHTML = body(); $('.p-error', root).textContent = error; $('.p-tabs', root).innerHTML = bar(); $('.p-tabs', root).hidden = !!query.trim();
    const q = $('#p-query', root); q.setAttribute('aria-expanded', !!query.trim()); query.trim() && matches().length ? q.setAttribute('aria-activedescendant', `p-r${picked}`) : q.removeAttribute('aria-activedescendant');
    $('[aria-selected=true][role=option]', root)?.scrollIntoView({ block: 'nearest' }); loadIcons(root);
  }
  async function loadIcons(root) {
    for (const spot of $$('[data-icon]:empty', root)) {
      const path = spot.dataset.icon;
      if (!icons.has(path)) { const data = await Sill.call('icon', { path }).catch(() => null); if (!data) continue; icons.set(path, data); }
      if (!spot.firstChild) spot.innerHTML = `<img src="${icons.get(path)}" alt="">`;
    }
  }

  async function live(root) {
    await Sill.start();
    // The first time, start from the apps already in the Dock.
    if (!Sill.saved.pins && Sill.dock.length) Sill.patch({ pins: Sill.dock.slice(0, 8) });
    render(root);
    const setSide = () => { document.body.dataset.side = Sill.state.panelSide; Sill.call('panelTone', { dark: Sill.state.style.tone !== 'light' }); };
    const ask = (cmd, args) => { error = ''; return Sill.call(cmd, args).catch(e => { error = e.message; redraw(root); }); };
    const refresh = async () => {
      running = await Sill.call('running').catch(() => []);
      if (Sill.mac.windowsAllowed) windows = await Sill.call('windows').catch(() => []);
      if (Sill.state.clipboard) clips = await Sill.call('clips');
      redraw(root);
    };
    function choose(r) {
      if (!r) return;
      if (r.kind === 'do') { const w = r.run(); if (w.patch) { Sill.patch(w.patch); Sill.call('hidePanel'); } else { ask(w.cmd, w.args); if (!['tile'].includes(w.cmd)) Sill.call('hidePanel'); } }
      else if (r.kind === 'sum') ask('copy', { text: r.text });
      else if (r.kind === 'web') ask('web', { url: r.url });
      else if (r.kind === 'window') ask('jump', { id: r.id });
      else if (r.kind === 'workspace') bring(r.id);
      else ask('open', { path: r.path });
    }
    const bring = id => { const w = Sill.state.workspaces.find(w => w.id === id); if (w) ask('restoreWorkspace', { windows: w.windows }); };
    setSide(); apps = await Sill.call('apps');
    root.addEventListener('input', e => {
      if (e.target.id !== 'p-query') return;
      query = e.target.value; picked = 0; error = ''; files = []; redraw(root);
      clearTimeout(asking); const words = query.trim(); if (words.length < 3 || calculate(words) !== null) return;
      asking = setTimeout(async () => { const found = await Sill.call('find', { words }).catch(() => []); if (query.trim() === words) { files = found; redraw(root); } }, 200);
    });
    root.addEventListener('keydown', e => {
      if (e.isComposing) return;
      if (e.key === 'Escape') { e.preventDefault(); if (query) { query = $('#p-query').value = ''; redraw(root); } else Sill.call('hidePanel'); }
      if (e.target.id !== 'p-query') return;
      const found = matches();
      if (query.trim() && (e.key === 'ArrowDown' || e.key === 'ArrowUp')) { e.preventDefault(); picked = Math.max(0, Math.min(found.length - 1, picked + (e.key === 'ArrowDown' ? 1 : -1))); redraw(root); }
      if (e.key === 'Enter') choose(found[picked]);
    });
    root.addEventListener('click', async e => {
      const b = e.target.closest('button'); if (!b) return; const d = b.dataset;
      if (d.result) choose(matches()[d.result]);
      else if (d.tab) { tab = d.tab; error = ''; redraw(root); $('.p-body', root).scrollTop = 0; refresh(); $(`[data-tab=${tab}]`, root)?.focus({ preventScroll: true }); }
      else if (d.app) { await ask('appAct', { action: d.app, pid: +d.pid }); if (d.app === 'show') Sill.call('hidePanel'); else setTimeout(refresh, d.app === 'quit' ? 900 : 250); }
      else if ('files' in d) { await Sill.patch({ filesAsked: true }); await ask('allowFiles'); const words = query.trim(); files = await Sill.call('find', { words }).catch(() => []); redraw(root); }
      else if ('hideAll' in d) { await ask('hideOthers'); }
      else if (d.open) ask('open', { path: d.open });
      else if (d.jump) ask('jump', { id: +d.jump });
      else if (d.workspace) bring(d.workspace);
      else if (d.clip) ask('copy', { text: clips[d.clip] });
      else if ('pick' in d) ask('pickColor');
      else if (d.swatch) ask('copy', { text: d.swatch });
      else if ('clipsOn' in d) { await Sill.patch({ clipboard: true }); redraw(root); }
      else if ('clipsClear' in d) { await Sill.call('clearClips'); clips = []; redraw(root); }
      else if ('allow' in d) ask('askWindows');
      else if (d.pin) { const app = apps.find(a => a.path === d.pin); Sill.patch({ pins: pinned(d.pin) ? Sill.state.pins.filter(p => p.path !== d.pin) : [...Sill.state.pins, app] }); }
      else if (d.drop) Sill.patch({ folders: Sill.state.folders.filter((_, i) => i !== +d.drop) });
      else if ('folder' in d) { const f = await ask('pickFolder'); if (f) Sill.patch({ folders: [...Sill.state.folders.filter(x => x.path !== f.path), f] }); }
      else if (d.zone) ask('tile', { zone: d.zone });
      else if ('settings' in d) ask('settings');
      else if (d.switch === 'gadgets') Sill.patch({ gadgetsHidden: !Sill.state.gadgetsHidden });
      else if (d.switch === 'clean') ask('clean');
      else if (d.switch === 'focus') ask('focus', { on: !Sill.mac.focus });
      else if (d.switch === 'hideOthers') ask('hideOthers');
      else if (d.switch === 'awake') ask('awake', { on: !Sill.mac.awake });
      else if (d.switch) ask('mac', { changes: { [d.switch]: !Sill.mac[d.switch] } });
    });
    Sill.on('state', c => { if (c.style || c.background) applyTheme(root, { ...Sill.state.style, card: 'glass' }, Sill.state.background); setSide(); if (['pins', 'folders', 'gadgetsHidden', 'workspaces', 'clipboard', 'swatches'].some(k => k in c)) redraw(root); });
    Sill.on('mac', () => redraw(root));
    Sill.on('panel', async ({ open, focus }) => {
      if (!open) return;
      query = ''; error = ''; files = []; tab = 'home'; $('#p-query').value = ''; redraw(root); $('.p-body', root).scrollTop = 0;
      if (focus) $('#p-query').focus(); else document.activeElement?.blur();
      refresh(); apps = await Sill.call('apps');
    });
  }
  return { live, render };
})();
