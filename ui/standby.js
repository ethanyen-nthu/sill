// Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
// Stand By: a large clock over your background, and its small copy in the main window.
const Stand = (() => {
  function face(state, now = new Date()) {
    const t = Gadgets.time(state.clock.kind === 'words' ? 'words' : 'digital', state.clock.day24, now), extra = Gadgets.glance(state, now);
    return `<p class="s-time ${state.clock.kind === 'words' ? 'words' : ''}">${t}</p><p class="s-date">${now.toLocaleDateString('en-GB', { weekday: 'long', day: 'numeric', month: 'long' })}</p>${extra.length ? `<ul class="s-more">${extra.map(([glyph, text]) => `<li>${icon(glyph, 20)}<span>${esc(text)}</span></li>`).join('')}</ul>` : ''}`;
  }
  function dress(root, style) {
    const f = FACES[style.face] || FACES.sf; root.dataset.face = style.face;
    root.style.setProperty('--s-font', `${f.css}, -apple-system, 'PingFang TC', sans-serif`); root.style.setProperty('--s-weight', f.weight);
  }
  function paint(root, background, width, height) {
    const c = $('canvas', root); c.width = width; c.height = height; Backgrounds.paint(c, { ...background, bar: false });
  }
  function render(root, state, background) {
    if (!root.firstChild) root.innerHTML = '<canvas></canvas><div class="s-face"></div>';
    dress(root, state.style); const box = $('.s-face', root), html = face(state); if (box._html !== html) { box._html = html; box.innerHTML = html; }
    const key = JSON.stringify(background); if (root._key !== key) { root._key = key; paint(root, background, 1100, 714); }
  }
  async function live(root) {
    await Sill.start(); root.classList.add('live');
    const s = Sill.state; let background = s.background;
    // Without one of Sill's backgrounds, use the picture that is on the desktop now.
    if (!background) background = await Backgrounds.setPhoto(await Sill.call('currentPicture').catch(() => null), true) ? { kind: 'desktop', colors: LOOKS.sea.background.colors, dim: 0, blur: 0, grain: 0 } : LOOKS.sea.background;
    if (background.kind === 'photo') await Backgrounds.setPhoto(await Sill.call('photo').catch(() => null));
    root.innerHTML = '<canvas></canvas><div class="s-face"></div>'; dress(root, s.style);
    const d = window.devicePixelRatio || 1; paint(root, background, Math.round(innerWidth * d), Math.round(innerHeight * d));
    const box = $('.s-face', root); let minute = -1;
    async function facts() { await Promise.allSettled([Gadgets.loadWeather(s), Gadgets.loadAgenda(), s.gadgets.music.on ? Gadgets.loadTrack() : null]); tick(true); }
    function tick(again) {
      const now = new Date(), m = now.getMinutes(); if (m === minute && !again) return;
      if (m !== minute) box.style.transform = `translate(${(m * 7 % 11 - 5) * .14}cqh, ${(m * 5 % 9 - 4) * .16}cqh)`;
      minute = m; box.innerHTML = face(s, now);
    }
    tick(); facts(); setInterval(tick, 1000); setInterval(facts, 30000);
    for (const event of ['keydown', 'pointerdown']) document.addEventListener(event, e => { e.preventDefault(); Sill.call('standByDone'); });
  }
  return { live, render };
})();
