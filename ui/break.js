// Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
// The screen that covers everything for a short break, and its small copy in the main window.
const Rest = (() => {
  const IDEAS = [['Look out of the window', 'Let your eyes settle on something far away.'], ['Drop your shoulders', 'Unclench your jaw and let your hands rest.'], ['Stand up for a moment', 'Reach up high, then roll your neck slowly.'], ['Close your eyes', 'Breathe in for four, out for five.'], ['Have some water', 'A few sips are enough.']];
  const seconds = n => n >= 60 ? `${Math.floor(n / 60)}:${String(n % 60).padStart(2, '0')}` : `${n} ${n === 1 ? 'second' : 'seconds'}`;
  const breath = at => { const t = at % 10; return t < 4 ? 'Breathe in' : t < 5 ? 'Hold' : 'Breathe out'; };
  function render(root, idea, background) {
    const face = FACES[Sill.state.style.face] || FACES.sf, [title, text] = IDEAS[idea % IDEAS.length];
    root.style.setProperty('--r-face', `${face.css}, -apple-system, 'PingFang TC', sans-serif`); root.style.setProperty('--r-weight', face.weight);
    root.innerHTML = `<canvas width="1200" height="780"></canvas><div class="r-body"><div class="r-breath" aria-hidden="true"><i></i><i></i><span>Breathe in</span></div><h1>${title}</h1><p>${text}</p><p class="r-left">${seconds(Sill.state.breaks.length)}</p><div class="r-keys"><button data-again>In 5 Minutes</button><button data-skip>Skip</button></div></div>`;
    // Soft enough that one middling size suits every screen.
    Backgrounds.paint($('canvas', root), { ...background, blur: .5, dim: .1, grain: 0, bar: false });
  }
  async function live(root) {
    await Sill.start();
    const s = Sill.state, background = s.background || LOOKS.sea.background; if (background.kind === 'photo') await Backgrounds.setPhoto(await Sill.call('photo').catch(() => null));
    render(root, Math.floor(Math.random() * IDEAS.length), background); root.classList.add('live');
    const began = performance.now(); let over = false;
    const done = args => { if (over) return; over = true; clearInterval(tick); Sill.call('breakDone', args); };
    const tick = setInterval(() => {
      const at = (performance.now() - began) / 1000, left = Math.ceil(s.breaks.length - at);
      if (left <= 0) { done({ finished: true }); return; }
      $('.r-left', root).textContent = seconds(left); $('.r-breath span', root).textContent = breath(at);
    }, 250);
    root.addEventListener('click', e => { const b = e.target.closest('button'); if (b) done('again' in b.dataset ? { again: 5 } : {}); });
    document.addEventListener('keydown', e => { if (e.key === 'Escape') { e.preventDefault(); done({}); } });
  }
  return { live, render, seconds, breath };
})();
