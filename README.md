<p align="center"><img src="docs/icon.png" width="128" alt="Sill's icon: a sunset over the sea through an arched window"></p>
<h1 align="center">Sill</h1>
<p align="center">Make your Mac yours. Rendered backgrounds, glass gadgets, a side panel and one-click looks.<br>Free and open source, with no account and no tracking.</p>

![Sill's main window with the Late Bus look: city lights through a rainy window](docs/late-bus.webp)

## What it does

- **Looks.** Fifteen complete setups that change the background, gadgets, light or dark mode and accent color together. Save your own and share it as a small file. A fresh variation of your background can appear every day.
- **Backgrounds.** Snowy peaks, clouds, rain on glass, dunes, sea, silk, canyon and contours, drawn for your screen's exact size. Recolor them, take the colors from one of your pictures, or make a new variation. Your own photos work too.
- **Gadgets.** Clock, calendar, weather, next events, music, photo, world clock, countdown, to-do, habits, notes, timer, Mac stats and calming sounds, in real Mac glass on your desktop. They line up as you drag them.
- **App icons that match.** Give your apps the color of your background: every app with macOS's own tint (macOS 26 and later), or only the ones you tick. It can follow your background by itself, and the old icons come back with one click.
- **Routines.** One press opens your apps and websites, hides the rest, changes the look and starts a Focus. They can start by hand, at a time, with an app or with another display, and when one ends everything goes back.
- **On now.** Whatever is running is in one list, each with a Stop.
- **Copy text from the screen.** Mark an area and its text is copied, from pictures, videos and QR codes too. It is read on your Mac.
- **Match everything.** One button gives your background, app icons and folders the same color, and one Undo takes all three back. They can keep following by themselves.
- **Folder colors.** Color every folder on the desktop, in Documents and in Downloads at once, or only the ones you choose, with a letter or emoji if you like. Code projects and folders with an icon of their own are left alone.
- **Work and free time, day and night.** Two looks that swap at the times you choose, or with one click.
- **Backgrounds in one place.** Keep the ones you like, show them in turn, or get a new variation every hour or day. Only one thing ever changes your background, and a picture you choose in System Settings is left alone.
- **Island.** Move the pointer into the camera notch and your own control center opens: search, apps, a calculator, music, volume, timers, notes, a shelf for files and more. Show everything, a panel for one job, or a single app. Without a notch, it opens at the top edge.
- **Apps.** Every app gets its own page. Turn any command from its menus into a button in the island, choose a glow for when it has something new, and pick what the island shows while you use it.
- **Claude.** While the notch is closed, it shows when Claude is working, with your 5-hour limit, and glows green when it is done and orange when it needs you, over full-screen apps too. It follows every chat in the Claude app's sidebar, and Claude Code if you connect it: read the exact command it wants to run, then allow or deny it right there. The 5-hour and weekly limits come from Claude Code itself, which uses none of them.
- **Apple Shortcuts and Mirror.** Run any of your shortcuts from the island, or check how you look before a call.
- **While the island is closed.** Music plays beside the notch, and the volume and brightness keys show in it.
- **Side panel.** Press <kbd>⌥ Space</kbd> or rest the pointer on the screen edge. One search finds apps, open windows and files, does sums, converts units (`10 km to mi`) and searches the web or your own links (`youtube lofi`). It also lists your open windows and can remember what you copied.
- **Focus.** One app at a time: others step back when you switch, and everything behind the front window dims. Run it for 25 or 50 minutes, or until you end it.
- **Breaks.** A calm screen with a breathing circle, as often as you like. It waits during calls, videos and timed Focus sessions, and starts over when you have been away.
- **Stand By.** Step away and your Mac becomes a large clock over your background, with the weather and your next event.
- **Color picker.** Pick a color from anywhere on the screen. Its code is copied, and the last twelve are kept.
- **Background apps.** See what is open, then hide or quit it. Apps you have not used for a while can hide themselves.
- **Commands.** Type `dark mode`, `timer 10`, `todo buy milk`, `left half` or the name of a look, and press Return.
- **Workspaces.** Save where your windows sit, then bring the whole arrangement back, opening apps that are closed.
- **Window snapping.** <kbd>⌃⌥</kbd> with the arrow keys for halves, and, if you turn them on, letters for quarters and thirds. Press a half again for a third, put a window back, or arrange them all.
- **Files in order.** Sort loose files on the desktop or in Downloads into folders, by kind or by month, and only old ones if you like. It can also tidy by itself once a week, and leaves new files alone. Undo puts every file back. Or hide everything at once for a call or a screenshot.
- **Apps in order.** Arrange the Dock by color, kind or name, and keep groups of apps as folders in the island. Sill can make the groups for you.
- **Your own shortcuts.** Click any shortcut in Sill to change it.
- **Dock and Finder.** Position, size, hiding, desktop files, and where screenshots go.
- **A way back.** **Restore Mac** returns the Dock, Finder, colors, app icons and background to how they were.

![Eight of Sill's rendered backgrounds](docs/backgrounds.webp)

| Day and night | Folder colors |
| --- | --- |
| ![A preview split between a dune look by day and a sea look by night](docs/day-and-night.webp) | ![A green folder with twelve colors to choose from](docs/folder-colors.webp) |
| **First Light, one of the Peaks looks** | **Stand By** |
| ![Snowy mountains in morning haze with a clock, weather and habits on top](docs/first-light.webp) | ![A large clock over snowy mountains at dawn](docs/stand-by.webp) |

Pictures are drawn from the app's own screens with sample data.

![The island open under the notch, with music, volume, a timer, a calculator, a file shelf and apps](docs/island.webp)

## Install

Sill needs macOS 13 or later, on Apple silicon or Intel.

1. Download `Sill.dmg` from [Releases](https://github.com/ethanyen-nthu/sill/releases) and drag Sill to Applications.
2. Open it. macOS will say it can't check the app, because Sill is not signed with a paid Apple developer account.
3. Go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**. You do this once per version.

If you would rather not trust a download, build it yourself in about a minute:

```
git clone https://github.com/ethanyen-nthu/sill
cd sill
./build.sh install
```

This needs Apple's free Command Line Tools (`xcode-select --install`), not Xcode.

## Permissions

Each one is asked for only when you use the feature.

| macOS asks about | For |
| --- | --- |
| App Management | Changing the icons of only the apps you tick |
| Camera | Mirror. Nothing is recorded |
| Accessibility | Listing and moving other apps' windows, and the numbers on Dock icons |
| Desktop, Documents and Downloads | Finding files there, and tidying your desktop |
| Calendar | The Up Next gadget |
| System Events | Switching light and dark mode |
| Spotify or Music | Showing and controlling what is playing |

**Window snapping stopped after an update?** macOS ties the Accessibility permission to one exact version. Open **Home** in Sill, click **Allow…** and turn it on again.

## Your data

Everything stays in `~/Library/Application Support/Sill`. The clipboard list is off until you turn it on, is kept in memory only, and skips passwords that password managers mark as private. Sill itself goes online only for these:

- **Weather and city search:** [Open-Meteo](https://open-meteo.com) receives the location of the city, or the name you search for. The first time, it looks up the city your time zone is named after.
- **Updates:** only when you press **Check for Updates**, Sill asks GitHub for the newest version number.
- **Web search:** your words go to the search engine you chose, in your browser, only when you pick a web result.
- **Album art:** if you use the Music gadget with Spotify, the cover loads from Spotify.

## Scripts and Shortcuts

Apply a look from Terminal or a Shortcut. Quit Sill first if it is open.

```
open -a Sill --args --look "Late Bus"
```

## Add something

The easiest way to help is to [share a look](CONTRIBUTING.md#share-a-look-no-code), which takes no code. [CONTRIBUTING.md](CONTRIBUTING.md) also explains how to add a background or a gadget. Ideas and bug reports are welcome in [Issues](https://github.com/ethanyen-nthu/sill/issues).

## Testing

`Sill --selftest <folder>` tries Sill on a real Mac: it draws every screen and gadget, hides and quits a background app (Calculator), dims the screen for a moment, shows the break and Stand By screens for a second, sorts test files and puts them back. It writes a report and pictures to the folder and leaves your settings, background, files and clipboard alone. Every change on GitHub runs it too.

## Remove it

Choose **Restore Mac**, quit Sill from its menu bar icon, then delete the app and `~/Library/Application Support/Sill`. Restore Mac also gives folders their own icons back.

## Limits

- macOS sets a background for one Space at a time, so Sill applies it to each Space as you visit it.
- Apple's moving and time-of-day wallpapers may need choosing again after **Restore Mac**.
- Dimming takes a rest while an app is in full screen, because macOS lets nothing sit behind it there.
- The Claude Code glow uses its official hooks and the session files in `~/.claude/projects`. For ordinary chats, Sill reads what the Claude app tells screen readers: the names of your chats in the sidebar and whether each is running or awaiting an answer, and the names of a few buttons (such as Stop), never a message. The Claude app stops updating while none of its window is visible, so news about these chats waits until some of it is. Everything stays on your Mac. Connecting adds lines to `~/.claude/settings.json`. The 5-hour and weekly limits come from Claude Code's status line, or from a file another tool writes.
- macOS keeps other apps' notifications private. The island can tell you how many are new, from the numbers on Dock icons, but not what they say.
- Gadgets stay on the main display.
- macOS shows Sill only the windows on the current Space.

## License

Copyright (C) 2026 ethanyen-nthu and contributors. Sill is free software under the [GNU General Public License](LICENSE), version 3 or later: use it, change it and share it, and keep your version open too.

Also included: [Big Shoulders](licenses/big-shoulders-display.txt) (SIL Open Font License) and [Lucide](licenses/lucide-static.txt) icons (ISC). Weather data from Open-Meteo (CC BY 4.0).
