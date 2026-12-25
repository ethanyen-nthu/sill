// Run with: node --test tests/*.test.js
const test = require('node:test'), assert = require('node:assert'), fs = require('node:fs'), path = require('node:path');
const LookFile = require('../ui/looks.js');
const folder = path.join(__dirname, '..', 'looks');
const good = () => JSON.parse(fs.readFileSync(path.join(folder, 'late-bus.json'), 'utf8'));

for (const file of fs.readdirSync(folder)) test(`looks/${file} is valid`, () => {
  assert.match(file, /^[a-z0-9-]+\.json$/, 'use lowercase letters, digits and dashes in the file name');
  const raw = JSON.parse(fs.readFileSync(path.join(folder, file), 'utf8')), look = LookFile.clean(raw);
  assert.ok(look.author, 'add your name or handle as "author"');
  assert.deepStrictEqual(look.background, { ...raw.background, bar: raw.background.bar === true }, 'a background value is out of range');
  assert.deepStrictEqual(Object.keys(look.layout.gadgets).sort(), Object.keys(raw.gadgets).sort(), 'a gadget name is not known');
});
test('no two looks share a name', () => {
  const names = fs.readdirSync(folder).map(f => JSON.parse(fs.readFileSync(path.join(folder, f), 'utf8')).name.toLowerCase());
  assert.strictEqual(new Set(names).size, names.length);
});
test('unsafe values from a shared file never get through', () => {
  const raw = good(); raw.style.accent = 'red;background:url(//x)'; raw.style.face = '"><script>'; raw.gadgets = { clock: { x: 9, y: -9, size: 99 }, evil: { x: 0 } };
  const look = LookFile.clean(raw);
  assert.strictEqual(look.style.accent, raw.background.colors[4]); assert.strictEqual(look.style.face, 'sf');
  assert.deepStrictEqual(look.layout.gadgets, { clock: { on: true, size: 1.8, bare: false } }); assert.deepStrictEqual(look.layout.positions.clock, { x: 1, y: 0 });
});
test('broken files are refused with a reason', () => {
  assert.throws(() => LookFile.clean([]), /not a look/);
  assert.throws(() => LookFile.clean({ ...good(), name: '' }), /no name/);
  assert.throws(() => LookFile.clean({ ...good(), background: { kind: 'lava' } }), /does not have/);
  assert.throws(() => { const r = good(); r.background.colors[0] = 'red'; LookFile.clean(r); }, /five colors/);
});
