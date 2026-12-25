// Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
// The panel at the edge of the screen: apps, folders, window layouts and switches.
const Panel = (() => {
  const icons = new Map();
  let apps = [], query = '', picked = 0, error = '';
  const PANEL_ZONES = ['left', 'right', 'leftThird', 'middleThird', 'rightThird', 'topLeft', 'topRight', 'fill', 'bottomLeft', 'bottomRight', 'center', 'nextDisplay'];

  const matches = () => {
    const q = query.trim().toLowerCase(); if (!q) return [];
    const rank = name => { const n = name.toLowerCase(); return n.startsWith(q) ? 0 : n.split(/[\s-]+/).some(w => w.startsWith(q)) ? 1 : n.includes(q) ? 2 : 9; };
    return apps.map(a => [rank(a.name), a]).filter(r => r[0] < 9).sort((a, b) => a[0] - b[0]).slice(0, 8).map(r => r[1]);
  };
  const picture = path => `<span class="p-icon" data-icon="${esc(path)}">${icons.has(path) ? `<img src="${icons.get(path)}" alt="">` : ''}</span>`;
  const pinned = path => Sill.state.pins.some(p => p.path === path);

  function body() {
    if (query.trim()) {
      const found = matches();
      return `<ul class="p-results" role="listbox" id="p-results">${found.map((a, i) => `<li role="option" id="p-r${i}" aria-selected="${i === picked}"><button data-open="${esc(a.path)}">${picture(a.path)}<span>${esc(a.name)}</span></button><button class="p-pin" data-pin="${esc(a.path)}" aria-pressed="${pinned(a.path)}">${pinned(a.path) ? 'Unpin' : 'Pin'}</button></li>`).join('')}</ul>${found.length ? '' : `<p class="p-empty">No app is called “${esc(query.trim())}”.</p>`}`;
    }
    const s = Sill.state, m = Sill.mac, sw = (id, name, on, glyph) => `<button class="p-switch" data-switch="${id}" aria-pressed="${on}">${icon(glyph, 18)}<span>${name}</span></button>`;
    return `<section><h2>Apps</h2>${s.pins.length ? `<div class="p-apps">${s.pins.map(p => `<button data-open="${esc(p.path)}" title="${esc(p.name)}">${picture(p.path)}<span>${esc(p.name)}</span></button>`).join('')}</div>` : '<p class="p-empty">Search for an app and pin it here.</p>'}</section>
      <section><h2>Folders</h2><ul class="p-folders">${s.folders.map((f, i) => `<li><button data-open="${esc(f.path)}">${icon('folder')}<span>${esc(f.name)}</span></button><button class="p-drop" data-drop="${i}" aria-label="Remove ${esc(f.name)}">${icon('x', 14)}</button></li>`).join('')}<li><button data-folder>${icon('plus')}<span>Add Folder</span></button></li></ul></section>
      <section><h2>Move Window</h2><div class="p-zones">${PANEL_ZONES.map(z => `<button data-zone="${z}" title="${ZONES[z][0]}" aria-label="${ZONES[z][0]}">${zoneIcon(z)}</button>`).join('')}</div></section>
      <section><h2>Controls</h2><div class="p-switches">${sw('dark', 'Dark Mode', !!m.dark, 'dark')}${sw('awake', 'Keep Awake', !!m.awake, 'awake')}${sw('desktopIcons', 'Desktop Files', !!m.desktopIcons, 'icons')}${sw('gadgets', 'Gadgets', !s.gadgetsHidden, 'gadgets')}</div></section>`;
  }
  function render(root) {
    applyTheme(root, { ...Sill.state.style, card: 'glass' }, Sill.state.background);
    root.innerHTML = `<div class="p-search">${icon('search')}<input id="p-query" placeholder="Search apps" aria-label="Open an app" role="combobox" aria-expanded="${!!query}" aria-controls="p-results" spellcheck="false" autocomplete="off"></div><div class="p-body">${body()}</div><p class="p-error" role="status"></p><button class="p-more" data-settings>${icon('sliders', 16)}Customize…</button>`;
    loadIcons(root);
  }
  function redraw(root) { $('.p-body', root).innerHTML = body(); $('.p-error', root).textContent = error; const q = $('#p-query', root); q.setAttribute('aria-expanded', !!query.trim()); query.trim() && matches().length ? q.setAttribute('aria-activedescendant', `p-r${picked}`) : q.removeAttribute('aria-activedescendant'); loadIcons(root); }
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
    setSide(); apps = await Sill.call('apps');
    root.addEventListener('input', e => { if (e.target.id === 'p-query') { query = e.target.value; picked = 0; error = ''; redraw(root); } });
    root.addEventListener('keydown', e => {
      if (e.isComposing) return;
      if (e.key === 'Escape') { e.preventDefault(); if (query) { query = $('#p-query').value = ''; redraw(root); } else Sill.call('hidePanel'); }
      if (e.target.id !== 'p-query') return;
      const found = matches();
      if (e.key === 'ArrowDown' || e.key === 'ArrowUp') { e.preventDefault(); picked = Math.max(0, Math.min(found.length - 1, picked + (e.key === 'ArrowDown' ? 1 : -1))); redraw(root); }
      if (e.key === 'Enter' && found[picked]) ask('open', { path: found[picked].path });
    });
    root.addEventListener('click', async e => {
      const b = e.target.closest('button'); if (!b) return; const d = b.dataset;
      if (d.open) ask('open', { path: d.open });
      else if (d.pin) { const app = apps.find(a => a.path === d.pin); Sill.patch({ pins: pinned(d.pin) ? Sill.state.pins.filter(p => p.path !== d.pin) : [...Sill.state.pins, app] }); }
      else if (d.drop) Sill.patch({ folders: Sill.state.folders.filter((_, i) => i !== +d.drop) });
      else if ('folder' in d) { const f = await ask('pickFolder'); if (f) Sill.patch({ folders: [...Sill.state.folders.filter(x => x.path !== f.path), f] }); }
      else if (d.zone) ask('tile', { zone: d.zone });
      else if ('settings' in d) ask('settings');
      else if (d.switch === 'gadgets') Sill.patch({ gadgetsHidden: !Sill.state.gadgetsHidden });
      else if (d.switch === 'awake') ask('awake', { on: !Sill.mac.awake });
      else if (d.switch) ask('mac', { changes: { [d.switch]: !Sill.mac[d.switch] } });
    });
    Sill.on('state', c => { if (c.style || c.background) applyTheme(root, { ...Sill.state.style, card: 'glass' }, Sill.state.background); setSide(); if (['pins', 'folders', 'gadgetsHidden'].some(k => k in c)) redraw(root); });
    Sill.on('mac', () => redraw(root));
    Sill.on('panel', async ({ open, focus }) => {
      if (!open) return;
      query = ''; error = ''; $('#p-query').value = ''; redraw(root); root.scrollTop = 0;
      if (focus) $('#p-query').focus(); else document.activeElement?.blur();
      apps = await Sill.call('apps');
    });
  }
  return { live, render };
})();
