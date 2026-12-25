// Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
// One gadget in its own small window on the desktop.
(async () => {
  const id = window.SILL_ID, box = $('#gadget');
  await Sill.start();
  box.classList.add(`g-${id}`);
  const paint = () => Gadgets.render(id, box, Sill.state);
  const dress = () => { applyTheme(box, Sill.state.style, Sill.state.background, Sill.state.gadgets[id].bare); box.style.zoom = Sill.state.gadgets[id].size || 1; };
  async function refresh() {
    if (id === 'weather') await Gadgets.loadWeather(Sill.state);
    if (id === 'events') await Gadgets.loadAgenda().catch(() => {});
    if (id === 'music') await Gadgets.loadTrack().catch(() => {});
    if (id === 'system') await Gadgets.loadStats().catch(() => {});
    paint();
  }
  if (id === 'photo') await Gadgets.loadFrame().catch(() => {});
  dress(); await refresh();

  const fit = $('#fit');
  const measure = () => Sill.call('size', { width: fit.offsetWidth + 1, height: fit.offsetHeight + 1, glass: Sill.state.style.card === 'glass' && !Sill.state.gadgets[id].bare, dark: Sill.state.style.tone !== 'light', radius: (Sill.state.style.radius ?? 24) * (Sill.state.gadgets[id].size || 1) });
  new ResizeObserver(measure).observe(fit); measure();
  setInterval(refresh, id === 'clock' || id === 'timer' ? 1000 : id === 'system' ? 4000 : id === 'music' ? 2000 : 30000);
  document.addEventListener('visibilitychange', () => { if (!document.hidden) refresh(); });
  Sill.on('state', async changes => {
    if (id === 'photo' && 'frame' in changes) await Gadgets.loadFrame().catch(() => {}); if (changes.style || changes.background || changes.gadgets) { dress(); measure(); } refresh(); });

  let saving, turning;
  box.addEventListener('input', e => {
    if (e.target.matches('[data-volume]')) { Gadgets.setVolume(+e.target.value); e.target.style.setProperty('--fill', e.target.value); return; }
    if (!e.target.matches('[data-notes]')) return;
    clearTimeout(saving); const text = e.target.value;
    saving = setTimeout(() => Sill.patch({ notes: text }), 400);
  });
  box.addEventListener('change', e => {
    if (e.target.dataset.done == null) return;
    const todos = copy(Sill.state.todos); todos[e.target.dataset.done].done = e.target.checked; Sill.patch({ todos });
  });
  box.addEventListener('keydown', e => {
    if (!e.target.matches('[data-add]') || e.key !== 'Enter' || e.isComposing) return;
    const text = e.target.value.trim(); if (!text) return;
    e.target.blur(); Sill.patch({ todos: [...Sill.state.todos, { text, done: false }] }); $('[data-add]', box).focus();
  });
  box.addEventListener('click', e => {
    const b = e.target.closest('button'); if (!b) return;
    if (b.dataset.drop != null) Sill.patch({ todos: Sill.state.todos.filter((_, i) => i !== +b.dataset.drop) });
    if (b.dataset.minutes) Sill.call('timer', { minutes: +b.dataset.minutes });
    if (b.dataset.habit) { const habits = copy(Sill.state.habits), h = habits[b.dataset.habit], day = b.dataset.day; h.days = h.days.includes(day) ? h.days.filter(d => d !== day) : [...h.days, day].sort().slice(-400); Sill.patch({ habits }); }
    if (b.dataset.month) { Gadgets.turnMonth(+b.dataset.month); paint(); clearTimeout(turning); turning = setTimeout(() => { Gadgets.turnMonth(0); paint(); }, 90000); }
    if (b.dataset.sound) { Gadgets.toggleSound(b.dataset.sound); paint(); }
    if (b.dataset.music) { Sill.call('music', { action: b.dataset.music }); setTimeout(refresh, 500); }
    if ('calendar' in b.dataset) { Sill.call('askCalendar'); let tries = 0; const again = setInterval(() => { refresh(); if (++tries > 30) clearInterval(again); }, 2000); }
    if ('stop' in b.dataset) Sill.call('timer');
  });

  let dragging = false;
  box.addEventListener('pointerdown', e => {
    if (e.button || e.target.closest('button, input, textarea, label')) return;
    dragging = true; box.setPointerCapture(e.pointerId); Sill.call('drag', { phase: 'start' });
  });
  box.addEventListener('pointermove', () => { if (dragging) Sill.call('drag', { phase: 'move' }); });
  const drop = () => { if (dragging) { dragging = false; Sill.call('drag', { phase: 'end' }); } };
  box.addEventListener('pointerup', drop); box.addEventListener('pointercancel', drop);
})();
