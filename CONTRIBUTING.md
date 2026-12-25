# Adding to Sill

Everything here is welcome: looks, backgrounds, gadgets, fixes and ideas. By contributing, you agree to share your work under the GPL, version 3 or later.

## Share a look (no code)

1. In Sill, set things up the way you like. Under **Looks**, save it with a name, then click **Export…**.
2. Open the file and put your name or handle in `"author"`.
3. Add it to the [`looks`](looks) folder and open a pull request. File names use lowercase letters, digits and dashes, such as `late-bus.json`.

Looks with your own photo can't be shared, because the photo is not in the file.

## Add a background

Scenes are fragment shaders in [`ui/scenes.js`](ui/scenes.js). Write a function that takes a position and returns a color, using the five colors in `k[0]` to `k[4]` and `seed` for variation. Then add its name to:

- `look()` and `ids` in `ui/scenes.js`
- `kinds` in `ui/backgrounds.js`, with four color sets
- `KINDS` in `ui/looks.js`

Use `hash()` for randomness. It gives the same picture on every graphics chip.

## Add a gadget

1. Add its drawing function to `draw` in [`ui/gadgets.js`](ui/gadgets.js). It returns HTML. Pass anything a person typed through `esc()`.
2. Add its name in `GADGETS` and a starting place in `DEFAULTS.positions`, both in `ui/core.js`, and an icon in `ui/icons.js`.
3. Add its id to `IDS` in `ui/looks.js` and to `Desk.ids` in `native/Desk.swift`. The self-test then covers it too.

If it needs something from the Mac, add a command in `native/Commands.swift`.

## Build and test

```
./build.sh install     # build for this Mac, install and open
node --test tests/*.test.js     # check the look files
build/Sill.app/Contents/MacOS/Sill --selftest /tmp/sill-test     # try the app itself
```

## House rules

- Real light, real glass, real content. No filler numbers or placeholder art.
- Ask macOS for a permission only when someone uses the feature that needs it.
- Anything Sill changes on a Mac must be easy to put back, with **Restore Mac** or a button of its own.
- No tracking, accounts or ads.
