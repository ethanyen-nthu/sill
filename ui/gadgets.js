// Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
// The gadgets. The same code draws the real ones on the desktop and the small ones in the preview.
const Gadgets = (() => {
  const two = n => String(n).padStart(2, '0');
  const WORDS = ['twelve', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten', 'eleven'];
  const PAST = ['', 'five past', 'ten past', 'quarter past', 'twenty past', 'twenty-five past', 'half past', 'twenty-five to', 'twenty to', 'quarter to', 'ten to', 'five to'];
  const longDate = d => d.toLocaleDateString('en-GB', { weekday: 'long', day: 'numeric', month: 'long' });
  const weatherKinds = code => code === 0 ? ['Clear', 'sun'] : code <= 2 ? ['Some cloud', 'cloudsun'] : code === 3 ? ['Overcast', 'cloud'] : code <= 48 ? ['Fog', 'fog']
    : code <= 67 || (code >= 80 && code <= 82) ? ['Rain', 'rain'] : code <= 86 ? ['Snow', 'snow'] : ['Thunderstorm', 'storm'];
  let agenda = null, track = null, frame = null, playing = null, volume = .5, sound = null;
  let forecast = null, forecastKey = '', forecastAt = 0, stats = null;

  let month = 0;
  function time(kind, day24, now) {
    if (kind === 'words') {
      const step = Math.floor((now.getMinutes() + 2.5) / 5), hour = WORDS[(now.getHours() + (step > 6 ? 1 : 0)) % 12];
      return step === 12 ? `${WORDS[(now.getHours() + 1) % 12]} o’clock` : step === 0 ? `${hour} o’clock` : `${PAST[step]} ${hour}`;
    }
    const h = now.getHours(); return `${day24 ? two(h) : h % 12 || 12}:${two(now.getMinutes())}${day24 ? '' : `<small>${h < 12 ? 'am' : 'pm'}</small>`}`;
  }
  // The few things worth knowing at a glance, for Stand By.
  function glance(s, now) {
    const out = [];
    if (s.weather.place && forecast) { const [name, picture] = weatherKinds(forecast.current.weather_code); out.push([picture, `${Math.round(forecast.current.temperature_2m)}°, ${name.toLowerCase()} in ${s.weather.place.name}`]); }
    const next = agenda?.allowed && agenda.items.find(e => !e.allDay && e.end > now && e.start - now < 864e5);
    if (next) out.push(['events', `${next.title}, ${next.start <= now ? 'now' : new Date(next.start).toLocaleTimeString('en-GB', { hour: s.clock.day24 ? '2-digit' : 'numeric', minute: '2-digit', hour12: !s.clock.day24 })}`]);
    if (track?.title && track.playing) out.push(['music', track.artist ? `${track.title}, ${track.artist}` : track.title]);
    return out;
  }
  const draw = {
    clock(s, now) {
      const { kind, day24 } = s.clock, date = `<p class="g-date">${longDate(now)}</p>`;
      if (kind === 'words') {
        return `<p class="g-words">${time('words', day24, now)}</p>${date}`;
      }
      if (kind === 'analog') {
        const minute = now.getMinutes() * 6, hour = (now.getHours() % 12) * 30 + now.getMinutes() / 2;
        const ticks = Array.from({ length: 60 }, (_, i) => `<line x1="90" y1="7" x2="90" y2="${i % 5 ? 11 : 17}" transform="rotate(${i * 6} 90 90)" stroke-width="${i % 5 ? 1 : 2.5}" opacity="${i % 5 ? .5 : 1}"/>`).join('');
        return `<svg class="g-dial" width="180" height="180" viewBox="0 0 180 180" role="img" aria-label="${two(now.getHours())}:${two(now.getMinutes())}"><g stroke="currentColor" stroke-linecap="round">${ticks}<line x1="90" y1="90" x2="90" y2="48" stroke-width="6" transform="rotate(${hour} 90 90)"/><line x1="90" y1="90" x2="90" y2="22" stroke-width="4" transform="rotate(${minute} 90 90)"/></g><circle cx="90" cy="90" r="6" class="g-pin"/></svg>`;
      }
      return `<p class="g-time">${time('digital', day24, now)}</p>${date}`;
    },
    calendar(s, now) {
      const monday = s.clock.monday ? 1 : 0, first = new Date(now.getFullYear(), now.getMonth() + month, 1), days = new Date(first.getFullYear(), first.getMonth() + 1, 0).getDate();
      const names = ['S', 'M', 'T', 'W', 'T', 'F', 'S'], blank = (first.getDay() - monday + 7) % 7;
      let cells = Array.from({ length: 7 }, (_, i) => `<span class="g-dow">${names[(i + monday) % 7]}</span>`).join('') + '<span></span>'.repeat(blank);
      for (let d = 1; d <= days; d++) cells += `<span${!month && d === now.getDate() ? ' class="g-today"' : ''}>${d}</span>`;
      return `<h2 class="g-title g-turn"><button data-month="0" title="Back to today">${first.toLocaleDateString('en-GB', { month: 'long' })}<small>${first.getFullYear()}</small></button><span><button data-month="-1" aria-label="Previous month">${icon('left', 16)}</button><button data-month="1" aria-label="Next month">${icon('right', 16)}</button></span></h2><div class="g-month">${cells}</div>`;
    },
    weather(s) {
      const place = s.weather.place;
      if (!place) return `<h2 class="g-title">Weather</h2><p class="g-empty">Choose a city in Sill.</p>`;
      if (!forecast) return `<h2 class="g-title">${esc(place.name)}</h2><p class="g-empty">Waiting for the forecast</p>`;
      const [name, picture] = weatherKinds(forecast.current.weather_code), d = forecast.daily;
      const days = d.time.slice(1, 5).map((t, i) => `<li><span>${new Date(t + 'T12:00').toLocaleDateString('en-GB', { weekday: 'short' })}</span>${icon(weatherKinds(d.weather_code[i + 1])[1], 18)}<b>${Math.round(d.temperature_2m_max[i + 1])}°</b><i>${Math.round(d.temperature_2m_min[i + 1])}°</i></li>`).join('');
      return `<div class="g-now"><p class="g-temp">${Math.round(forecast.current.temperature_2m)}°</p>${icon(picture, 34)}</div><p class="g-date">${name} in ${esc(place.name)}</p><ul class="g-days">${days}</ul>`;
    },
    system() {
      const v = stats || {}, round = 2 * Math.PI * 25;
      const ring = (label, value, glyph) => value == null ? '' : `<li><span class="g-ring"><svg width="60" height="60" viewBox="0 0 60 60" aria-hidden="true"><circle cx="30" cy="30" r="25" class="g-track"/><circle cx="30" cy="30" r="25" class="g-arc" stroke-dasharray="${(value * round).toFixed(1)} 999" transform="rotate(-90 30 30)"/></svg>${icon(glyph, 20)}</span><b>${Math.round(value * 100)}%</b><i>${label}</i></li>`;
      return `<ul class="g-rings">${ring('Processor', v.cpu ?? 0, 'cpu')}${ring('Memory', v.memory ?? 0, 'memory')}${ring('Disk', v.disk ?? 0, 'disk')}${ring(v.charging ? 'Charging' : 'Battery', v.battery, v.charging ? 'charge' : 'battery')}</ul>`;
    },
    todo(s) {
      const items = s.todos.map((t, i) => `<li><label><input type="checkbox" data-done="${i}"${t.done ? ' checked' : ''}><span>${esc(t.text)}</span></label><button class="g-x" data-drop="${i}" aria-label="Remove ${esc(t.text)}">${icon('x', 14)}</button></li>`).join('');
      return `<h2 class="g-title">To-do</h2>${items ? `<ul class="g-todos">${items}</ul>` : ''}<input class="g-add" data-add placeholder="New to-do" aria-label="Add a to-do" maxlength="140">`;
    },
    notes(s) { return `<h2 class="g-title">Notes</h2><textarea class="g-notes" data-notes aria-label="Notes" placeholder="Write something" spellcheck="false">${esc(s.notes)}</textarea>`; },
    music() {
      const t = track;
      if (!t?.title) return `<div class="g-player idle"><span class="g-art">${icon('music', 30)}</span><div><p class="g-song">Nothing Playing</p><p class="g-artist">Spotify or Music</p></div></div>`;
      const art = /^(https:\/\/|data:image\/)/.test(t.art || '') ? `<img src="${esc(t.art)}" alt="">` : icon('music', 30);
      const key = (action, label, glyph) => `<button data-music="${action}" aria-label="${label}">${icon(glyph, 20)}</button>`;
      return `<div class="g-player"><span class="g-art">${art}</span><div><p class="g-song">${esc(t.title)}</p><p class="g-artist">${esc(t.artist)}</p><div class="g-keys">${key('previous', 'Previous', 'back')}${key('playpause', t.playing ? 'Pause' : 'Play', t.playing ? 'pause' : 'play')}${key('next', 'Next', 'forward')}</div></div></div>`;
    },
    photo() { return frame ? `<img class="g-picture" src="${frame}" alt="Your photo">` : `<div class="g-picture empty">${icon('image', 34)}</div>`; },
    world(s, now) {
      const day = tz => now.toLocaleDateString('en-GB', { weekday: 'short', timeZone: tz }), here = now.toLocaleDateString('en-GB', { weekday: 'short' });
      return `<ul class="g-world">${s.world.map(c => { const time = now.toLocaleTimeString(s.clock.day24 ? 'en-GB' : 'en-US', { hour: s.clock.day24 ? '2-digit' : 'numeric', minute: '2-digit', timeZone: c.tz }); return `<li><span>${esc(c.name)}${day(c.tz) === here ? '' : `<i>${day(c.tz)}</i>`}</span><b>${time}</b></li>`; }).join('') || '<li><span>No cities yet</span></li>'}</ul>`;
    },
    countdown(s, now) {
      const target = /^\d{4}-\d\d-\d\d$/.test(s.countdown.date) ? new Date(`${s.countdown.date}T00:00`) : new Date(now.getFullYear() + 1, 0, 1);
      const days = Math.round((target - new Date(now.getFullYear(), now.getMonth(), now.getDate())) / 864e5);
      return `<p class="g-left">${Math.abs(days)}</p><p class="g-date">${Math.abs(days) === 1 ? 'day' : 'days'} ${days < 0 ? 'since' : 'until'} ${esc(s.countdown.name) || 'the day'}</p>`;
    },
    events(s, now) {
      if (!agenda) return `<h2 class="g-title">Up Next</h2><p class="g-empty">Looking at your calendar</p>`;
      if (!agenda.allowed) return `<h2 class="g-title">Up Next</h2><p class="g-empty g-narrow">See your next events here. Sill never changes your calendar.</p><button class="g-button g-wide" data-calendar>Show My Calendar</button>`;
      if (!agenda.items.length) return `<h2 class="g-title">Up Next</h2><p class="g-empty">Nothing in the next 7 days</p>`;
      const days = Math.round, clock = { hour: s.clock.day24 ? '2-digit' : 'numeric', minute: '2-digit', hour12: !s.clock.day24 };
      const day = d => { const n = days((new Date(d.getFullYear(), d.getMonth(), d.getDate()) - new Date(now.getFullYear(), now.getMonth(), now.getDate())) / 864e5); return n <= 0 ? '' : n === 1 ? 'Tomorrow' : d.toLocaleDateString('en-GB', { weekday: 'long' }); };
      const when = e => { const start = new Date(e.start), minutes = Math.round((e.start - now) / 6e4); if (e.allDay) return day(start) || 'All day'; if (minutes <= 0) return `Now, until ${new Date(e.end).toLocaleTimeString('en-GB', clock)}`; if (minutes < 60) return `In ${minutes} min`; return `${day(start) ? day(start) + ', ' : ''}${start.toLocaleTimeString('en-GB', clock)}`; };
      return `<h2 class="g-title">Up Next</h2><ul class="g-agenda">${agenda.items.map(e => `<li><i style="background:${/^#[0-9a-f]{6}$/i.test(e.color) ? e.color : '#8c8c8c'}"></i><div><b>${esc(e.title)}</b><span>${when(e)}</span></div></li>`).join('')}</ul>`;
    },
    sound() {
      return `<div class="g-sounds">${[['rain', 'Rain', 'rain'], ['waves', 'Waves', 'waves'], ['wind', 'Wind', 'wind'], ['deep', 'Deep', 'sound']].map(([id, name, glyph]) => `<button class="g-button" data-sound="${id}" aria-pressed="${playing === id}">${icon(glyph, 22)}<small>${name}</small></button>`).join('')}</div><input type="range" class="g-volume" data-volume min="0" max="1" step=".02" value="${volume}" aria-label="Volume" style="--fill:${volume}">`;
    },
    habits(s, now) {
      const week = Array.from({ length: 7 }, (_, i) => new Date(now.getFullYear(), now.getMonth(), now.getDate() - 6 + i, 12)), full = d => d.toLocaleDateString('en-GB', { weekday: 'long' });
      const rows = s.habits.map((h, i) => { const n = streak(h.days, now); return `<li><span class="g-habit">${esc(h.name)}${n > 1 ? `<small>${n} days</small>` : ''}</span>${week.map(d => { const on = h.days.includes(dayKey(d)); return `<button class="g-mark" data-habit="${i}" data-day="${dayKey(d)}" aria-pressed="${on}" aria-label="${esc(h.name)}, ${full(d)}">${on ? icon('check', 13) : ''}</button>`; }).join('')}</li>`; }).join('');
      return `<h2 class="g-title">Habits</h2>${rows ? `<ul class="g-week"><li aria-hidden="true"><span></span>${week.map((d, i) => `<i${i === 6 ? ' class="g-now-day"' : ''}>${full(d)[0]}</i>`).join('')}</li>${rows}</ul>` : '<p class="g-empty">Add a habit in Sill.</p>'}`;
    },
    timer(s, now) {
      if (s.timer) {
        const left = Math.max(0, Math.ceil((s.timer.end - now) / 1000)), part = left / (s.timer.minutes * 60);
        return `<h2 class="g-title">Timer</h2><p class="g-count">${two(Math.floor(left / 60))}:${two(left % 60)}</p><meter-bar style="--v:${part}"></meter-bar><button class="g-button" data-stop>Stop</button>`;
      }
      return `<h2 class="g-title">Timer</h2><div class="g-choices">${[5, 15, 25, 45].map(m => `<button class="g-button" data-minutes="${m}">${m}<small>min</small></button>`).join('')}</div>`;
    },
  };

  function render(id, element, state, now = new Date()) {
    const html = draw[id](state, now);
    if (element._html === html) return;
    // Never redraw a field someone is typing in.
    if (element.contains(document.activeElement) && document.activeElement.matches('textarea, input:not([type=checkbox])') && element._html) return;
    element._html = html; element.innerHTML = html;
  }

  async function loadWeather(state) {
    const place = state.weather.place;
    if (!place) { forecast = null; return; }
    const key = `${place.lat},${place.lon},${state.weather.unit}`;
    if (key === forecastKey && Date.now() - forecastAt < 20 * 60000) return;
    if (key !== forecastKey) forecast = null;
    const query = new URLSearchParams({ latitude: place.lat, longitude: place.lon, current: 'temperature_2m,weather_code', daily: 'weather_code,temperature_2m_max,temperature_2m_min', timezone: 'auto', forecast_days: 5, temperature_unit: state.weather.unit === 'f' ? 'fahrenheit' : 'celsius' });
    try {
      const reply = await fetch(`https://api.open-meteo.com/v1/forecast?${query}`);
      if (!reply.ok) throw new Error(reply.status);
      forecast = await reply.json(); forecastKey = key; forecastAt = Date.now();
    } catch { /* Keep the last forecast. The next minute tries again. */ }
  }
  async function findPlaces(name) {
    const reply = await fetch(`https://geocoding-api.open-meteo.com/v1/search?${new URLSearchParams({ name, count: 5 })}`);
    if (!reply.ok) throw new Error('The city search did not answer');
    return ((await reply.json()).results || []).map(r => ({ name: r.name, region: [r.admin1, r.country].filter(Boolean).join(', '), lat: r.latitude, lon: r.longitude, tz: r.timezone }));
  }
  async function loadAgenda() { agenda = await Sill.call('events'); }
  async function loadTrack() { track = await Sill.call('track'); }
  async function loadFrame() { frame = await Sill.call('framePhoto'); }

  // Sounds are made here, not played from files: filtered noise that never repeats a recognisable loop.
  function noiseLoop(audio, id) {
    const rate = audio.sampleRate, length = rate * 12, buffer = audio.createBuffer(2, length, rate), fade = rate;
    for (let channel = 0; channel < 2; channel++) {
      const out = buffer.getChannelData(channel), raw = new Float32Array(length + fade); let slow = 0, pink = 0, low = 0;
      for (let i = 0; i < raw.length; i++) {
        const white = Math.random() * 2 - 1; slow = (slow + .02 * white) / 1.02; pink = .97 * pink + .11 * white; low += (white - low) * .06;
        const t = i / rate, swell = .5 - .5 * Math.cos(t * Math.PI * 2 / 6 + channel * .5);
        raw[i] = id === 'deep' ? slow * 3.4 : id === 'rain' ? (white - low) * .1 + pink * .16 + (Math.random() < .0009 ? white * .5 : 0) : id === 'waves' ? slow * 2.2 * (.25 + swell) + (white - low) * .12 * swell * swell : low * (.55 + .45 * Math.sin(t * Math.PI / 3 + 1) * Math.sin(t * Math.PI / 2)) * 1.1;
      }
      // The end is blended into the start, so the loop has no click.
      for (let i = 0; i < length; i++) { const m = i < fade ? i / fade : 1; out[i] = m < 1 ? raw[i] * Math.sqrt(m) + raw[length + i] * Math.sqrt(1 - m) : raw[i]; }
    }
    return buffer;
  }
  function toggleSound(id) {
    if (sound) { const { audio, gain } = sound; gain.gain.setTargetAtTime(0, audio.currentTime, .25); setTimeout(() => audio.close(), 1400); sound = null; }
    if (playing === id) { playing = null; return; }
    playing = id;
    const audio = new AudioContext(), source = audio.createBufferSource(), gain = audio.createGain();
    source.buffer = noiseLoop(audio, id); source.loop = true; gain.gain.value = 0; source.connect(gain).connect(audio.destination); source.start();
    gain.gain.setTargetAtTime(volume, audio.currentTime, .5); sound = { audio, gain };
  }
  function setVolume(value) { volume = value; if (sound) sound.gain.gain.setTargetAtTime(value, sound.audio.currentTime, .05); }
  async function loadStats() { stats = await Sill.call('stats'); }
  function turnMonth(by) { month = by ? month + by : 0; }
  return { render, time, glance, turnMonth, loadWeather, loadStats, loadAgenda, loadTrack, loadFrame, toggleSound, setVolume, findPlaces, kinds: weatherKinds, facts: () => ({ forecast, agenda, track, stats }) };
})();
