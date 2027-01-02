// Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
// Search, shared by the side panel and the island.
const Find = (() => {
  const rank = (name, q) => { const n = name.toLowerCase(); return n.startsWith(q) ? 0 : n.split(/[\s-]+/).some(w => w.startsWith(q)) ? 1 : n.includes(q) ? 2 : 9; };
  const best = (list, q, name, most) => list.map(x => [Math.min(...name(x).map(n => rank(n, q))), x]).filter(r => r[0] < 9).sort((x, y) => x[0] - y[0]).slice(0, most).map(r => r[1]);
  // Things Sill can do, found by typing. Each one says what it will do now.
  function commands() {
    const m = Sill.mac, s = Sill.state, mac = (id, on, off) => ({ text: m[id] ? off : on, words: [on, off], run: () => ({ cmd: 'mac', args: { changes: { [id]: !m[id] } } }) });
    const modes = s.auto === 'modes', studio = job => () => ({ cmd: 'studio', args: { job } });
    return [
      ...(modes ? [{ text: s.mode === 'work' ? 'Switch to Free Time' : 'Switch to Work', words: ['work', 'free time', 'switch look'], note: 'Look', glyph: 'mode', run: () => ({ cmd: 'switchMode' }) }] : []),
      ...s.routines.map(r => ({ text: `${Routines.now()?.id === r.id ? 'End' : 'Start'} ${r.name}`, words: [r.name, 'routine', 'start', 'end'], note: 'Routine', glyph: r.glyph, run: () => Routines.press(r.id) })),
      { text: 'Match Everything', words: ['match everything', 'icons and folders'], note: 'Background, icons and folders', glyph: 'match', run: studio('everything') },
      { text: 'New Background', words: ['new background', 'next wallpaper', 'shuffle background'], glyph: 'newbg', run: studio('fresh') },
      { text: m.focus ? 'End Focus' : 'Start Focus', words: ['focus', 'dim'], glyph: 'focus', run: () => ({ cmd: 'focus', args: { on: !m.focus } }) },
      { text: 'Hide Other Apps', words: ['hide other apps', 'background apps'], glyph: 'clean', run: () => ({ cmd: 'hideOthers' }) },
      { text: 'Show Hidden Apps', words: ['show hidden apps'], glyph: 'eye', run: () => ({ cmd: 'showAll' }) },
      { text: 'Copy Text from Screen', words: ['copy text from screen', 'ocr', 'scan text', 'qr code'], note: 'Mark an area', glyph: 'copytext', run: () => ({ cmd: 'readScreen' }) },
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
  function matches(query, { apps = [], windows = [], files = [] } = {}) {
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
  // What choosing one of them sends to the app: a command, or a change to the settings.
  function action(r) {
    if (r.kind === 'do') return r.run();
    if (r.kind === 'sum') return { cmd: 'copy', args: { text: r.text } };
    if (r.kind === 'web') return { cmd: 'web', args: { url: r.url } };
    if (r.kind === 'window') return { cmd: 'jump', args: { id: r.id } };
    if (r.kind === 'workspace') return { cmd: 'restoreWorkspace', args: { windows: Sill.state.workspaces.find(w => w.id === r.id)?.windows || [] } };
    return { cmd: 'open', args: { path: r.path } };
  }
  return { matches, action };
})();
