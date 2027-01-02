// Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
// The island behind the camera notch: a small board of tiles that each person fills themselves.
const Island = (() => {
  const pictures = new Map();
  let badges = {}, level = .5, clips = [], sum = '', error = '', held = null, query = '', picked = 0, everyApp = [], windows = [], files = [], running = [];

  // ---- What can go on it ----
  // Width and height count columns and rows. The board is eight columns wide.
  const TOOLS = {
    sessions: { name: 'Sessions', icon: 'claude', w: 4, h: 2 },
    claude: { name: 'Claude', w: 8, h: 1, tall: 3 },
    music: { name: 'Music', w: 4, h: 1 }, volume: { name: 'Volume', w: 2, h: 1 }, timer: { name: 'Timer', w: 2, h: 1 }, calc: { name: 'Calculator', w: 3, h: 2 },
    lyrics: { name: 'LyricBar', w: 3, h: 1 }, shelf: { name: 'File Shelf', w: 4, h: 1 }, todo: { name: 'To-do', w: 3, h: 2 }, notes: { name: 'Notes', w: 3, h: 2 }, clips: { name: 'Clipboard', w: 3, h: 2, icon: 'clipboard' }, recent: { name: 'Newest Files', w: 4, h: 2 },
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
    copytext: { name: 'Copy Text', cmd: 'readScreen' },
    mode: { name: () => Sill.state.mode === 'free' ? 'Free Time' : 'Work', on: () => Sill.state.auto === 'modes' && Sill.state.mode === 'work', cmd: 'switchMode', stay: true },
    match: { name: 'Match All', cmd: 'studio', args: () => ({ job: 'everything' }) }, newbg: { name: 'Shuffle', cmd: 'studio', args: () => ({ job: 'fresh' }) },
    panel: { name: 'Side Panel', cmd: 'sidePanel' }, mirror: { name: 'Mirror', cmd: 'mirror' },
  };
  // Tiles that only appear when the island belongs to one app.
  const INNER = { about: { w: 4, h: 1 }, menu: { w: 2, h: 1 }, wins: { w: 4, h: 2 } };
  const does = (...ids) => ids.map(id => ({ k: 'do', id })), tools = (...ks) => ks.map(k => ({ k }));
  const PANELS = {
    music: { name: 'Music', items: () => [...tools('music', 'volume', 'lyrics', 'timer'), ...does('standby')] },
    claude: { name: 'Claude and Code', items: () => [...tools('claude', 'sessions', 'notes'), ...does('focus', 'awake')] },
    study: { name: 'Study', icon: 'todo', items: () => [...tools('todo', 'notes', 'timer'), ...does('focus', 'breaks'), ...tools('calc', 'events'), ...does('copytext', 'hideOthers', 'color'), ...tools('music'), ...does('awake')] },
    mac: { name: 'Mac Controls', icon: 'dock', items: () => [...tools('volume', 'stats'), ...does('dark', 'awake', 'focus', 'clean', 'hideOthers', 'showAll', 'gadgets', 'color')] },
    routines: { name: 'Routines', items: () => Sill.state.routines.map(r => ({ k: 'routine', id: r.id })) },
    look: { name: 'Look', icon: 'looks', items: () => does('mode', 'newbg', 'match', 'dark', 'gadgets', 'clean', 'color', 'standby') },
    windows: { name: 'Windows', items: () => [...tools('windows'), ...does('hideOthers', 'showAll', 'clean', 'focus', 'awake', 'dark')] },
    files: { name: 'Files', items: () => [...tools('shelf', 'recent', 'clips'), ...Sill.state.folders.slice(0, 4).map(f => ({ k: 'folder', name: f.name, path: f.path })), ...does('copytext', 'clean')] },
    own: { name: 'Empty', items: () => [] },
  };
  // Sill already has a tile for what these apps do.
  const helpers = path => path === Sill.lyricBar ? ['lyrics', 'music', 'volume'] : path === Sill.claude.path || path === 'claude' ? ['claude', 'sessions'] : ({ 'Spotify.app': ['music', 'volume'], 'Music.app': ['music', 'volume'], 'Calculator.app': ['calc'], 'Calendar.app': ['events'], 'Finder.app': ['shelf'], 'Weather.app': ['weather'] })[path.split('/').pop()] || [];
  /// The tiles someone arranged: the whole board, or the control panel they picked.
  const items = state => { const i = state.island; return i.show === 'panel' ? i.panels[i.panel] || (PANELS[i.panel] || PANELS.music).items() : i.items; };
  const withItems = (state, list) => { const i = state.island; return i.show === 'panel' ? { ...i, panels: { ...i.panels, [i.panel]: list } } : { ...i, items: list }; };
  /// What someone chose for the app in front: its own island, or a panel. Otherwise the island is as always.
  function suited(state, front, name) {
    const show = state.apps[front]?.show; if (!show) return state;
    if (show === 'app') return { ...state, island: { ...state.island, show: 'app', app: { path: front, name: state.apps[front].name || name } } };
    return PANELS[show] ? { ...state, island: { ...state.island, show: 'panel', panel: show } } : state;
  }
  /// Everything on show now, one app's own controls included.
  function showing(state, real) {
    const inside = real && groupOf(openGroup); if (inside) return [{ k: 'back', id: inside.id, name: inside.name }, ...inside.apps.map(a => ({ k: 'app', name: a.name, path: a.path }))];
    const { show, app } = state.island; if (show !== 'app') return items(state).filter(known); if (!app) return [];
    return [{ k: 'about', path: app.path, name: app.name }, ...(state.apps[app.path]?.commands || []).map(c => ({ k: 'menu', id: c.join(' › '), path: app.path, steps: c })), ...tools(...helpers(app.path)).filter(known).map(t => ({ ...t, wide: true })), ...(windows.some(w => w.path === app.path) ? [{ k: 'wins', path: app.path }] : [])];
  }
  // As wide as its tiles need, so a small panel is a small island.
  const columns = tiles => { if (tiles[0]?.k === 'about') return 4; const each = tiles.map(size); return Math.max(4, Math.min(8, Math.max(Math.ceil(Math.sqrt(each.reduce((n, t) => n + t.w * t.h, 0) * 2.4)), ...each.map(t => t.w)))); };
  /// The group that is open. Its apps take the place of the tiles until someone goes back.
  let openGroup = '';
  const groupOf = id => (Sill.state.groups || []).find(g => g.id === id);
  const key = t => [t.k, t.id || t.path || t.url || ''].join(':');
  const claudeOn = s => s.claude.on || s.claude.chats;
  const isTall = t => !!t.wide && !!TOOLS[t.k].tall && claudeOn(Sill.state);
  const size = t => t.wide ? { w: 4, h: isTall(t) ? TOOLS[t.k].tall : TOOLS[t.k].h } : TOOLS[t.k] || INNER[t.k] || { w: 1, h: 1 };
  const label = t => { const n = TOOLS[t.k]?.name || DOES[t.id]?.name || t.name; return typeof n === 'function' ? n() : n; };
  const glyph = t => t.k === 'do' ? DOES[t.id]?.icon || t.id : t.k === 'link' ? 'web' : t.k === 'shortcut' ? 'zap' : t.k === 'folder' || t.k === 'group' ? 'folder' : t.k === 'app' ? 'app' : TOOLS[t.k]?.icon || t.k;
  const known = t => t && ((TOOLS[t.k] && (t.k !== 'lyrics' || Sill.lyricBar)) || (t.k === 'do' && DOES[t.id]) || (['app', 'folder'].includes(t.k) && t.path) || (t.k === 'link' && t.url) || (t.k === 'shortcut' && t.id) || (t.k === 'group' && groupOf(t.id)) || (t.k === 'routine' && Sill.state.routines.some(r => r.id === t.id)));

  // ---- Drawing ----
  const picture = path => `<span class="i-pic" data-icon="${esc(path)}">${pictures.has(path) ? `<img src="${pictures.get(path)}" alt="" draggable="false">` : ''}${badges[path] ? `<span class="i-badge">${esc(badges[path])}</span>` : ''}</span>`;
  const words = (title, note) => `<span class="i-text"><b>${esc(title)}</b>${note ? `<small>${esc(note)}</small>` : ''}</span>`;
  const PAD = ['7', '8', '9', '÷', 'C', '4', '5', '6', '×', '(', '1', '2', '3', '−', ')', '0', '.', '%', '+', '='];
  const answer = () => sum.trim() ? calculate(sum.replace(/−/g, '-')) ?? Units(sum) : null;
  const left = end => { const s = Math.max(0, Math.ceil((end - Date.now()) / 1000)), two = n => String(n).padStart(2, '0'); return s >= 3600 ? `${Math.floor(s / 3600)}:${two(Math.floor(s / 60) % 60)}:${two(s % 60)}` : `${Math.floor(s / 60)}:${two(s % 60)}`; };
  // Claude's limits come with the time they start over, which also says how far along the 5 hours or 7 days are.
  const span = ms => { const m = Math.max(0, Math.round(ms / 6e4)), d = Math.floor(m / 1440), h = Math.floor(m / 60) % 24; return d ? `${d}d ${h}h` : h ? `${h}h ${m % 60}m` : `${m}m`; };
  const short = n => n >= 1e6 ? `${+(n / 1e6).toFixed(1)}M` : n >= 1e3 ? `${+(n / 1e3).toFixed(n < 1e5 ? 1 : 0)}k` : `${n}`;
  function limit(name, data, count, unit, each) {
    const ends = data?.resets_at * 1000, now = Date.now(); if (typeof data?.used_percentage !== 'number') return { name, value: '–', note: Sill.claude.usageProblem || 'Asking Claude Code' };
    if (ends && ends <= now) return { name, value: '–', note: `Started over ${span(now - ends)} ago` };
    return { name, value: `${Math.round(data.used_percentage)}%`, part: data.used_percentage / 100, note: ends ? `${unit} ${Math.max(1, Math.min(count, count - Math.ceil((ends - now) / each) + 1))}/${count}, ${span(ends - now)} left` : '' };
  }
  const dotColor = (s, state) => state === 'done' ? ` style="background:${esc(s.claude.doneColor)}"` : ['asking', 'stopped'].includes(state) ? ` style="background:${esc(s.claude.askColor)}"` : '';
  const STATES = { asking: 'Needs you', working: 'Working', done: 'Done', stopped: 'Stopped', idle: 'Ready' };
  function claudeNow() {
    const c = Sill.claude, all = c.sessions || [], s = ['asking', 'stopped', 'done', 'working'].map(k => all.find(x => x.state === k)).find(Boolean) || all[0], last = [...all].sort((a, b) => b.since - a.since).find(x => x.tokens);
    return { s, busy: all.filter(x => x.state === 'working').length, old: c.usageAt && Date.now() - c.usageAt > 9e5 ? `Limits from ${span(Date.now() - c.usageAt)} ago` : '',
      meters: [limit('5-hour', c.usage?.five_hour, 5, 'hour', 36e5), limit('Weekly', c.usage?.seven_day, 7, 'day', 864e5), last ? { name: 'Context', value: short(last.tokens) + (last.size ? `/${short(last.size)}` : ''), part: last.size ? last.tokens / last.size : 0, note: last.project || 'This session' } : { name: 'Context', value: '–', note: 'Not known yet' }] };
  }
  let recent = []; const ago = at => { const m = Math.round((Date.now() - at) / 6e4); return m < 1 ? 'now' : m < 60 ? `${m} min` : m < 1440 ? `${Math.round(m / 60)} h` : new Date(at).toLocaleDateString('en-GB', { day: 'numeric', month: 'short' }); };
  const draw = {
    sessions(s) {
      const all = (Sill.claude.sessions || []).slice(0, 12);
      return `<div class="i-list i-sessions">${all.length ? `<ul>${all.map(x => `<li><button data-claude title="Go to Claude"><i class="i-dot ${x.state}"${dotColor(s, x.state)}></i><span>${esc(x.project || 'Session')}</span><small>${x.wants && x.state === 'asking' ? esc(x.wants) : STATES[x.state] || ''}${x.since ? `, ${span(Date.now() - x.since)}` : ''}</small></button></li>`).join('')}</ul>` : `<p class="i-empty">${claudeOn(s) ? 'Sessions from the last 12 hours show here' : 'Turn it on under Claude in Sill'}</p>`}</div>`;
    },
    claude(s) {
      if (!claudeOn(s)) return `<div class="i-line">${icon('claude', 22)}${words('Claude', 'Turn it on under Claude in Sill')}<button class="i-word" data-settings>Set Up</button></div>`;
      const { s: now, meters, old, busy } = claudeNow(), state = now?.state || '';
      return `<div class="i-claude"><button data-claude title="Go to Claude"><i class="i-dot ${state}"${dotColor(s, state)}></i><span class="i-text"><b>${STATES[state] || 'Claude'}</b><small>${esc(old || (busy > 1 ? `${busy} working` : (now?.state === 'asking' && now.wants) || now?.project) || 'Send Claude Code a message')}</small></span></button>${meters.map(m => `<span class="i-meter"><span><b>${m.name}</b><em>${m.value}</em></span><i class="i-bar${m.part >= .9 ? ' full' : m.part >= .75 ? ' high' : ''}"><i style="transform:scaleX(${Math.min(1, m.part || 0)})"></i></i><small>${esc(m.note)}</small></span>`).join('')}</div>`;
    },
    about(s, f, t) {
      const a = running.find(a => a.path === t.path), b = (act, name) => `<button class="i-word" data-act="${act}" data-pid="${a.pid}">${name}</button>`;
      return `<div class="i-line">${picture(t.path)}${words(t.name, a ? a.hidden ? 'Hidden' : a.front ? 'In front' : 'Open' : '')}<span class="i-keys" style="gap:6px">${a ? `${a.front && !a.hidden ? b('hide', 'Hide') : b('show', 'Show')}${a.bundle === 'com.apple.finder' ? '' : b('quit', 'Quit')}` : `<button class="i-word" data-open="${esc(t.path)}">Open</button>`}</span></div>`;
    },
    menu: (s, f, t) => `<button class="i-command" data-menu="${esc(JSON.stringify(t.steps))}" data-app-path="${esc(t.path)}" title="${esc(t.id)}"><span>${esc(t.steps.at(-1))}</span></button>`,
    wins(s, f, t) { const mine = windows.filter(w => w.path === t.path); return `<div class="i-list">${mine.length ? `<ul>${mine.map(w => `<li><button data-jump="${w.id}"><span>${esc(w.title)}</span></button></li>`).join('')}</ul>` : '<p class="i-empty">No open windows</p>'}</div>`; },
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
    recent: () => `<div class="i-list">${recent.length ? `<ul>${recent.map(f => `<li><button data-open="${esc(f.path)}" title="${esc(f.name)}"><span>${esc(f.name)}</span><small>${ago(f.at)}</small></button></li>`).join('')}</ul>` : '<p class="i-empty">New downloads and screenshots show up here.</p>'}</div>`,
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
    if (t.k === 'back') return `<button class="i-small" data-back title="Back"><span class="i-pic glyph">${icon('back2', 19)}</span><span>${esc(t.name)}</span></button>`;
    if (t.k === 'group') { const g = groupOf(t.id); return `<button class="i-small" data-group="${esc(t.id)}" title="${esc(g.name)}"><span class="i-pic i-group">${g.apps.slice(0, 4).map(a => `<i data-icon="${esc(a.path)}">${pictures.has(a.path) ? `<img src="${pictures.get(a.path)}" alt="">` : ''}</i>`).join('')}</span><span>${esc(g.name)}</span></button>`; }
    if (t.k === 'routine') { const r = Sill.state.routines.find(r => r.id === t.id); return `<button class="i-small" data-routine="${esc(r.id)}" aria-pressed="${Routines.now()?.id === r.id}" title="${esc(Routines.says(r))}"><span class="i-pic glyph">${icon(r.glyph, 19)}</span><span>${esc(r.name)}</span></button>`; }
    if (t.k === 'do') { const d = DOES[t.id], on = d.on?.(); return `<button class="i-small" data-do="${t.id}"${d.on ? ` aria-pressed="${!!on}"` : ''}><span class="i-pic glyph">${icon(glyph(t), 19)}</span><span>${label(t)}</span></button>`; }
    if (t.k === 'shortcut') return `<button class="i-small" data-shortcut="${esc(t.id)}" title="${esc(t.name)}"><span class="i-pic glyph">${icon('zap', 19)}</span><span>${esc(t.name)}</span></button>`;
    const pic = t.k === 'link' ? `<span class="i-pic glyph">${icon('web', 19)}</span>` : picture(t.path);
    return `<button class="i-small" data-${t.k === 'link' ? 'link' : 'open'}="${esc(t.url || t.path)}" title="${esc(t.name)}">${pic}<span>${esc(t.name)}</span></button>`;
  }
  const inside = (t, state, facts) => draw[t.k] ? draw[t.k](state, facts, t) : small(t);

  // Redraws only the tiles that changed, and never one that is being typed in.
  function render(root, state, facts, shape) {
    if (!root.firstChild) root.innerHTML = `<div class="i-shape"></div><header class="i-top"><span class="i-day"></span><span class="i-power"></span></header><div class="i-find" role="search">${icon('search', 17)}<input id="i-query" placeholder="Search or type a command" aria-label="Search apps, windows and files, or type a command" role="combobox" aria-expanded="false" aria-controls="i-found" spellcheck="false" autocomplete="off"><button class="i-round" data-settings aria-label="Customize" title="Customize">${icon('sliders', 17)}</button></div><nav class="i-tabs" role="tablist" aria-label="Panels" hidden></nav><div class="i-asks"></div><div class="i-tiles"></div><ul class="i-found" id="i-found" role="listbox" hidden></ul><p class="i-error" role="status"></p>`;
    const list = showing(state, !root.closest('.mini-island')), cols = columns(list);
    root.classList.add('isle'); root.classList.toggle('no-search', !state.island.search); root.style.setProperty('--cols', cols); root.style.setProperty('--wide', `${Math.max(cols, shape.min || 0) * 82 + 28}px`); root.style.setProperty('--top', `${shape.top || 30}px`); root.style.setProperty('--room', `${shape.room || 900}px`);
    const colors = themeVars(state.style, state.background); root.style.setProperty('--accent', colors['--g-accent']); root.style.setProperty('--on-accent', colors['--g-on-accent']);
    const battery = facts.stats?.battery, put = (node, html) => { if (node._html !== html) { node._html = html; node.innerHTML = html; } };
    put($('.i-day', root), new Date().toLocaleDateString('en-GB', { weekday: 'short', day: 'numeric', month: 'short' }));
    put($('.i-power', root), battery == null ? '' : `${icon(facts.stats.charging ? 'charge' : 'battery', 17)}${Math.round(battery * 100)}%`);
    // Every panel, one click away. The one that is open says its name.
    const tabs = $('.i-tabs', root), has = state.island.tabs && !root.closest('.mini-island'), now = state.island.show === 'panel' ? state.island.panel : state.island.show; tabs.hidden = !has;
    if (has) put(tabs, [['all', 'Everything', 'all'], ...Object.entries(PANELS).filter(([id]) => id !== 'own' && (id !== 'routines' || Sill.state.routines.length) && (id !== 'claude' || claudeOn(Sill.state))).map(([id, p]) => [id, p.name, p.icon || id]), ...(shape.app ? [['app', shape.app, 'app']] : [])].map(([id, name, g]) => `<button role="tab" data-panel="${id}" aria-selected="${id === now}" title="${esc(name)}" aria-label="${esc(name)}">${icon(g, 17)}${id === now ? `<span>${esc(name)}</span>` : ''}</button>`).join(''));
    const box = $('.i-tiles', root), items = list, wanted = items.map(key);
    if (items.length ? box.querySelector('.i-none') : !box.querySelector('.i-none')) box.innerHTML = items.length ? '' : `<p class="i-none" style="grid-column:1/-1">${state.island.show === 'app' ? 'Choose an app' : 'Nothing here yet. Add tiles'} under Island in Sill.</p>`;
    for (const old of $$('[data-tile]', box)) if (!wanted.includes(old.dataset.tile)) old.remove();
    const there = new Map($$('[data-tile]', box).map(n => [n.dataset.tile, n]));
    items.forEach((t, i) => {
      let node = there.get(wanted[i]); const { w, h } = size(t), html = inside(t, state, facts);
      if (!node) { node = document.createElement('div'); node.dataset.tile = wanted[i]; node.className = `i-tile${draw[t.k] ? '' : ' small'}${t.k === 'shelf' ? ' i-shelf-tile' : ''}`; } node.classList.toggle('tall', isTall(t)); node.style.setProperty('--w', w); node.style.setProperty('--h', h);
      if (box.children[i] !== node) box.insertBefore(node, box.children[i] || null);
      if (node._html === html || (node.contains(document.activeElement) && document.activeElement.matches('input, textarea')) || node === held) return;
      node._html = html; const scroll = $('.i-files, ul', node)?.scrollLeft; node.innerHTML = html; if (scroll) $('.i-files', node).scrollLeft = scroll;
    });
    asks(root, state);
    const told = $('.i-error', root); if (told.textContent !== error) told.textContent = error;
    loadPictures(root);
  }
  // What Claude Code wants to do, in full, with a yes and a no. Without a hook there is only the way back to Claude.
  function asks(root, s) {
    const box = $('.i-asks', root), c = Sill.claude, on = claudeOn(s) && !root.closest('.mini-island'), list = on ? c.asks || [] : [], silent = on ? (c.sessions || []).filter(x => x.state === 'asking' && x.wants && !list.some(a => a.session === x.id)) : [];
    const html = list.slice(0, 2).map(a => `<article data-ask="${esc(a.id)}"><h3>${icon('ask', 18)}<span>Claude wants to use ${esc(a.tool)}</span><small>${esc(a.project)}</small></h3><pre tabindex="0">${esc(a.detail)}</pre>${a.whole ? '' : '<p>This is too long to check here. Read all of it in Claude.</p>'}<div><button data-claude>Open Claude</button><span></span><button data-answer="no">Deny</button>${a.whole ? '<button class="yes" data-answer="yes">Allow</button>' : ''}</div></article>`).join('')
      + (list.length > 2 ? `<p class="i-more">${list.length - 2} more after this</p>` : '')
      + silent.slice(0, 2).map(x => `<article class="short"><h3>${icon('ask', 18)}<span>${esc(x.wants)}</span><small>${esc(x.project)}</small></h3><button data-claude>Open Claude</button></article>`).join('');
    if (box._html !== html) { const seen = new Set($$('[data-ask]', box).map(n => n.dataset.ask)); box._html = html; box.innerHTML = html; for (const n of $$('[data-ask]', box)) n._at = seen.has(n.dataset.ask) ? 0 : performance.now(); }
  }
  // Results take the place of the tiles and keep their height, so nothing moves while someone types.
  const found = () => Find.matches(query, { apps: everyApp, windows, files }).slice(0, 12);
  function search(root) {
    const on = !!query.trim(), list = $('.i-found', root), tiles = $('.i-tiles', root), field = $('#i-query', root);
    if (on && list.hidden) list.style.height = `${Math.max(tiles.offsetHeight, 236)}px`;
    list.hidden = !on; tiles.hidden = on; field.setAttribute('aria-expanded', on);
    const all = on ? found() : [], html = all.map((r, i) => `<li role="option" id="i-r${i}" aria-selected="${i === picked}"><button data-result="${i}" tabindex="-1">${r.path ? picture(r.path) : `<span class="i-pic glyph">${icon(r.glyph || 'workspace', 18)}</span>`}<span>${esc(r.text)}</span>${r.note ? `<small>${esc(r.note)}</small>` : ''}</button></li>`).join('');
    if (list._html !== html) { list._html = html; list.innerHTML = html; }
    all.length ? field.setAttribute('aria-activedescendant', `i-r${picked}`) : field.removeAttribute('aria-activedescendant');
    $('[aria-selected=true]', list)?.scrollIntoView({ block: 'nearest' }); loadPictures(root);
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
    root.innerHTML = '<section id="i-board" aria-label="Island"></section><div id="i-ears"><i></i><span class="i-cover"></span><span class="i-mark"></span><span class="i-bars"><i></i><i></i><i></i><i></i></span><span class="i-say"></span></div><div id="i-tab"></div><div id="i-glow"></div><aside class="isle i-notice" id="i-notice" role="status"><div class="i-shape"></div><p></p></aside>';
    const board = $('#i-board'), note = $('#i-notice'); let shape = { top: 32, notch: 186, room: 900 }, open = false, told = '', beat = 0, saving, before = .5;
    let front = '', frontName = '', tab = '';
    const given = () => suited(s, front, frontName);
    const view = () => { const g = given(); if (!tab) return g; return { ...s, island: { ...s.island, ...(tab === 'all' ? { show: 'all' } : tab === 'app' ? g.island : { show: 'panel', panel: tab }) } }; };
    const has = k => showing(view()).some(t => t.k === k); let asking;
    const draw = () => { const g = given(); shape.app = g.island.show === 'app' ? g.island.app?.name || '' : ''; if (s.island.tabs) shape.min = Math.max(shape.min || 0, columns(showing(view(), true))); render(board, view(), Gadgets.facts(), shape); const h = Math.ceil(board.offsetHeight) + 26, w = board.offsetWidth + 56; if (`${w} ${h}` !== told) { told = `${w} ${h}`; Sill.call('islandSize', { height: h, width: w }); } fold(board); };
    // How small the shape has to be to hide in the notch.
    function fold(node) { const wide = shape.notch || 120; node.style.setProperty('--sx', Math.min(1, wide / node.offsetWidth)); node.style.setProperty('--sy', shape.notch ? Math.min(1, shape.top / Math.max(1, node.offsetHeight)) : .02); }
    const ask = async (cmd, args) => { try { const v = await Sill.call(cmd, args); if (error) { error = ''; draw(); } return v; } catch (e) { error = e.message; draw(); } };
    const look = () => { search(board); draw(); };
    const clear = () => { query = ''; picked = 0; files = []; $('#i-query', board).value = ''; look(); };
    function choose(r) { if (!r) return; const w = Find.action(r); if (w.patch) Sill.patch(w.patch); else ask(w.cmd, w.args); if (r.kind === 'sum') { $('[aria-selected=true] small', board).textContent = 'Copied'; return; } Sill.call('hideIsland'); }
    async function facts() {
      const jobs = [Gadgets.loadStats()]; beat++;
      if (has('about')) jobs.push(Sill.call('running').then(v => { running = v || []; }));
      if (Sill.mac.windowsAllowed && (has('about') || query)) jobs.push(Sill.call('windows').then(v => { windows = v || []; }));
      if (has('music')) jobs.push(Gadgets.loadTrack().then(() => new Promise(r => setTimeout(r, 450))).then(Gadgets.loadTrack));
      if (has('volume') && !board.querySelector('[data-level]:active')) jobs.push(Sill.call('volume').then(v => { level = v; }));
      if (has('events')) jobs.push(Gadgets.loadAgenda());
      if (has('weather')) jobs.push(Gadgets.loadWeather(s));
      if (has('recent')) jobs.push(Sill.call('newest').then(v => { recent = v || []; }));
      if (has('clips') && s.clipboard) jobs.push(Sill.call('clips').then(c => { clips = c; }));
      await Promise.allSettled(jobs.map(j => j.then(() => { if (open) draw(); })));
    }
    draw();
    setInterval(() => { if (!open) return; const c = $('[data-clock]', board); if (c && s.timer) { c.textContent = left(s.timer.end); if (s.timer.end <= Date.now()) draw(); } }, 250);
    setInterval(() => { if (open) facts(); }, 2500);
    const shut = node => { if (!node.classList.contains('open')) return; node.classList.remove('open'); node.classList.add('closing'); setTimeout(() => node.classList.remove('closing'), 260); };
    Sill.on('island', e => {
      if (e.top) shape = { ...shape, ...e }; held = null; if (e.mode !== 'rest') root.classList.remove('rest', 'playing', 'live', 'below');
      if (e.mode === 'open') { open = true; openGroup = ''; tab = PANELS[e.tab] && s.island.tabs ? e.tab : ''; shape.min = 0; if ('front' in e) { front = e.front; frontName = e.frontName || ''; } board.classList.toggle('covered', !!e.covered); error = ''; clear(); note.classList.remove('open', 'closing'); draw(); for (const n of $$('[data-ask]', board)) n._at = performance.now(); void board.offsetHeight; board.classList.add('open'); if (e.focus) $(s.island.search ? '#i-query' : '.i-tiles button', board)?.focus({ preventScroll: true }); facts(); }
      else if (e.mode === 'rest') { root.style.setProperty('--notch', `${shape.notch || 180}px`); root.style.setProperty('--nib', `${shape.notch ? shape.top : 4}px`); root.classList.toggle('rest', !open); root.classList.toggle('under', !!e.covered); root.style.setProperty('--ear', `${e.ear || 0}px`); root.classList.toggle('playing', !!e.ear && !open && !e.live); besides(!open ? e.live : '', e.used, e.below); }
      else if (e.mode === 'cover') { board.classList.toggle('covered', e.covered); }
      else if (e.mode === 'meter') {
        const v = Math.max(0, Math.min(1, e.value)), bar = $('.i-level i', note), glyph = e.kind === 'brightness' ? 'sun' : v ? 'volume' : 'mute';
        board.classList.remove('open', 'closing'); open = false; note.style.setProperty('--top', `${shape.top}px`);
        if (!bar || note._glyph !== glyph) { $('p', note).innerHTML = `${icon(glyph, 18)}<span class="i-level" role="meter" aria-label="${e.kind === 'brightness' ? 'Brightness' : 'Volume'}" aria-valuemin="0" aria-valuemax="100"><i></i></span>`; note._glyph = glyph; }
        const level = $('.i-level', note); level.setAttribute('aria-valuenow', Math.round(v * 100)); level.firstChild.style.transform = `scaleX(${v})`;
        if (!note.classList.contains('open')) { fold(note); void note.offsetHeight; note.classList.add('open'); }
      } else if (e.mode === 'notice') {
        board.classList.remove('open', 'closing'); open = false; note.style.setProperty('--top', `${shape.top}px`); $('p', note).innerHTML = `${e.path && pictures.has(e.path) ? `<img src="${pictures.get(e.path)}" alt="">` : icon(e.glyph, 18)}<span>${esc(e.text)}</span>`; fold(note);
        if (e.path && !pictures.has(e.path)) Sill.call('icon', { path: e.path }).then(d => { if (d) { pictures.set(e.path, d); const g = $('p svg', note); if (g) g.outerHTML = `<img src="${d}" alt="">`; } }).catch(() => {});
        void note.offsetHeight; note.classList.add('open');
      } else { open = false; shut(board); shut(note); if (board.contains(document.activeElement)) document.activeElement.blur(); }
    });
    // The timer counts on beside the closed notch.
    let shown = null; const brief = end => end - Date.now() >= 36e5 ? `${Math.ceil((end - Date.now()) / 6e4)}m` : left(end);
    setInterval(() => { if (!open && shown?.state === 'timer' && (root.classList.contains('live') || root.classList.contains('below'))) besides(shown.state, '', shown.below); }, 1000);
    // Claude beside the closed notch: working with the 5-hour limit, done, or waiting for you.
    function besides(state, used, below) {
      root.classList.toggle('live', !!state && !below); root.classList.toggle('below', !!state && !!below); if (!state) return; const box = $('#i-ears'), ask = state === 'asking' || state === 'stopped', plain = { timer: 'timer', event: 'events', focus: 'focus', routine: Routines.now()?.glyph || 'routines' }[state]; shown = { state, used, below };
      if (state === 'timer') used = s.timer?.end > Date.now() ? brief(s.timer.end) : '0:00';
      box.dataset.live = ask ? 'ask' : state; box.style.setProperty('--say', ask ? s.claude.askColor : state === 'done' ? s.claude.doneColor : '#fff');
      const mark = $('.i-mark', box), say = $('.i-say', box), html = ask ? icon('ask', 19) : state === 'done' ? icon('check', 19) : used ? esc(used) : '<i></i><i></i><i></i>';
      if (mark._name !== (plain || 'claude')) { mark._name = plain || 'claude'; mark.innerHTML = icon(mark._name, 19); } if (say._html !== html) { say._html = html; say.innerHTML = html; }
      const flag = $('#i-tab'), words = ask ? 'Needs you' : state === 'done' ? 'Done' : plain ? used : ''; flag.dataset.live = ask ? 'ask' : state; flag.style.setProperty('--say', ask ? s.claude.askColor : state === 'done' ? s.claude.doneColor : '#fff'); if (flag.textContent !== words) flag.innerHTML = words ? `${icon(ask ? 'ask' : plain || 'check', 15)}<span>${words}</span>` : '';
    }
    Sill.on('glow', g => { root.classList.toggle('glowing', !!g.color); if (g.color) root.style.setProperty('--glow', g.color); });
    Sill.on('claude', () => { if (open) draw(); });
    Sill.on('meter', m => { if (m.kind === 'volume') { level = m.value; if (open) draw(); } });
    const wear = t => { const art = $('.i-cover'), src = /^(https:\/\/|data:image\/)/.test(t?.art || '') ? t.art : ''; const html = src ? `<img src="${esc(src)}" alt="">` : icon('music', 16); if (art._html !== html) { art._html = html; art.innerHTML = html; } };
    Sill.on('song', wear); wear();
    // Whatever was said before now was missed, so the app is told that this page listens.
    root.dataset.ready = 1; Sill.call('islandReady').catch(() => {});
    Sill.on('badges', b => { badges = b; for (const t of $$('[data-tile]', board)) if (t.querySelector('[data-icon]')) t._html = ''; if (open) draw(); });
    // A tile is left alone while it is pressed. A drag to another app ends without telling the page.
    board.addEventListener('pointerdown', e => { held = e.target.closest('[data-tile]'); });
    for (const event of ['pointerup', 'pointercancel', 'blur']) window.addEventListener(event, () => { held = null; });
    Sill.on('icons', () => { pictures.clear(); for (const n of $$('[data-tile]', board)) n._html = ''; if (open) draw(); });
    Sill.on('state', c => { if (c.shelf) held = null; if (open || c.island) draw(); }); Sill.on('mac', () => { if (open) draw(); });
    const redrawTile = k => { const n = $(`[data-tile^="${k}:"]`, board); if (n) { n._html = ''; n.innerHTML = draws(k); n._html = n.innerHTML; } };
    const draws = k => inside({ k }, s, Gadgets.facts());
    function press(k) {
      const box = $('#i-sum', board), at = box === document.activeElement ? box.selectionStart : sum.length;
      if (k === 'C') sum = ''; else if (k === '=') { const a = answer(); if (a !== null) sum = a; } else sum = sum.slice(0, at) + k + sum.slice(at);
      const typing = box === document.activeElement; if (typing) box.blur(); redrawTile('calc'); if (typing) { const n = $('#i-sum', board); n.focus(); const p = k === 'C' || k === '=' ? sum.length : at + 1; n.setSelectionRange(p, p); }
    }
    board.addEventListener('focusin', e => { if (e.target.id === 'i-query') { Sill.call('apps').then(v => { everyApp = v || []; if (query) search(board); }); if (Sill.mac.windowsAllowed) Sill.call('windows').then(v => { windows = v || []; if (query) search(board); }).catch(() => {}); } if (e.target.matches('input:not([type=range]), textarea')) Sill.call('islandHold', { on: true }); });
    board.addEventListener('focusout', e => { if (e.target.matches('input:not([type=range]), textarea')) Sill.call('islandHold', { on: false }); });
    window.addEventListener('blur', () => { if (document.activeElement !== document.body) document.activeElement?.blur(); });
    board.addEventListener('input', e => {
      const t = e.target;
      if (t.id === 'i-query') {
        query = t.value; picked = 0; files = []; look(); clearTimeout(asking); const words = query.trim(); if (words.length < 3 || calculate(words) !== null) return;
        asking = setTimeout(async () => { const v = await Sill.call('find', { words }).catch(() => []); if (query.trim() === words) { files = v; look(); } }, 200);
      }
      if ('level' in t.dataset) { level = +t.value; t.style.setProperty('--fill', level); Sill.call('setVolume', { level }); }
      if (t.id === 'i-sum') { sum = t.value; const a = answer(), row = t.parentElement; $('[data-answer]', row)?.remove(); if (a !== null) row.insertAdjacentHTML('beforeend', `<button data-answer title="Copy">${esc(a)}</button>`); }
      if (t.id === 'i-notes') { clearTimeout(saving); const notes = t.value; saving = setTimeout(() => Sill.patch({ notes }), 350); }
    });
    board.addEventListener('submit', e => { e.preventDefault(); const box = $('#i-todo', board), text = box.value.trim(); if (!text) return; box.value = ''; box.blur(); Sill.patch({ todos: [...s.todos, { text, done: false }] }); const n = $('#i-todo', board); n.focus(); $('ul', n.closest('.i-list')).scrollTop = 1e5; });
    document.addEventListener('keydown', e => {
      if (e.isComposing) return;
      if (e.key === 'Escape') { e.preventDefault(); if (query) clear(); else if (openGroup) { openGroup = ''; draw(); } else Sill.call('hideIsland'); }
      if (e.target.id === 'i-query' && query.trim()) {
        const all = found(), step = { ArrowDown: 1, ArrowUp: -1 }[e.key];
        if (step) { e.preventDefault(); picked = Math.max(0, Math.min(all.length - 1, picked + step)); search(board); } else if (e.key === 'Enter') { e.preventDefault(); choose(all[picked]); }
      }
      if (e.target.id === 'i-sum' && e.key === 'Enter') { e.preventDefault(); press('='); }
    });
    // The app is told which file is under the pointer, so a drag from there carries the real file.
    board.addEventListener('pointerover', e => { const f = e.target.closest('[data-file]'); Sill.call('dragFile', { path: f?.dataset.file ?? null }); });
    board.addEventListener('click', async e => {
      const b = e.target.closest('button'); if (!b) return; const d = b.dataset;
      if (d.result) { picked = +d.result; search(board); choose(found()[picked]); }
      else if (d.act) { await ask('appAct', { action: d.act, pid: +d.pid }); setTimeout(facts, d.act === 'quit' ? 900 : 300); }
      else if (d.menu) ask('pressMenu', { path: d.appPath, steps: JSON.parse(d.menu) });
      else if (d.answer) {
        const card = e.target.closest('[data-ask]');
        // A card that has only just appeared under the pointer is not answered by accident.
        if (performance.now() - card._at > 600) await ask('claudeAnswer', { id: card.dataset.ask, allow: d.answer === 'yes' });
      }
      else if (d.panel) { tab = d.panel; openGroup = ''; $('.i-tiles', board).scrollTop = 0; draw(); facts(); }
      else if (d.group) { openGroup = d.group; draw(); }
      else if ('back' in d) { openGroup = ''; draw(); }
      else if ('claude' in d) ask('claudeOpen');
      else if (d.shortcut) ask('runShortcut', { name: d.shortcut });
      else if (d.jump) ask('jump', { id: +d.jump });
      else if (d.open || d.file) ask('open', { path: d.open || d.file });
      else if (d.link) ask('web', { url: d.link });
      else if (d.routine) { const r = Routines.press(d.routine); ask(r.cmd, r.args || {}); }
      else if (d.do) { const x = DOES[d.do]; if (x.patch) Sill.patch(x.patch()); else ask(x.cmd, x.args?.() || {}); if (!x.on && !x.patch && !x.stay) Sill.call('hideIsland'); }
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
      else if ('settings' in d) ask('settings');
    });
  }
  return { live, render, TOOLS, DOES, PANELS, suited, limit, claudeNow, items, withItems, key, label, glyph, known };
})();
