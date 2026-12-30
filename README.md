<img src="Resources/icon.png" width="128" alt="RibbonKeys icon">

# RibbonKeys

Finishes the job Office for Mac's KeyTips start. Press Option (Alt), follow the letters
on the ribbon, and when a dropdown opens RibbonKeys labels its items and runs the one
you press, as on Windows: `Alt W F F` freezes panes.

Works in Excel, Word and PowerPoint.

## Install

Needs macOS 14 or later, and a version of Office for Mac that has KeyTips.

1. Download the zip from [Releases](https://github.com/hamzaahmadk/RibbonKeys/releases/latest),
   unzip it, and move RibbonKeys to your Applications folder.
2. Open it. The app isn't notarized by Apple, so macOS blocks it the first time. Go to
   System Settings > Privacy & Security, scroll down, and click **Open Anyway**.
3. Allow RibbonKeys in System Settings > Privacy & Security > Accessibility.
4. In Excel: Settings > Accessibility > KeyTips, set the activation keystroke to ⌥.

To build it yourself instead, run `./scripts/build-app.sh` and open `dist/RibbonKeys.app`.

**Quit RibbonKeys before turning off its Accessibility access.**

## Behavior

- Option pressed and released alone shows KeyTips, even while editing a cell.
  Option with another key (Option+Return for a line break) never does.
- Esc closes a submenu first, then the menu.
- Office for Mac sometimes wants a digit Windows doesn't (`A V 1` for `A V`).
  RibbonKeys adds it.
- Items with no known Windows letter get a free one, usually from their name.
  Galleries of more than 20 choices, such as colors, get none.

## Settings

Open RibbonKeys again from Spotlight or Finder while it's running, or choose Settings
from the ⌥ menu bar icon. You can hide that icon there.

## Changing letters

In Settings, click Customize next to Shortcuts, edit the file, then click Reload:

    { "excel": { "WF": { "Freeze Top Row": "R" } } }

That is app > keys that open the menu > item name > letter. Your file wins over
`Resources/keymaps.json`. The special menu `"*"` lists paths that need an extra digit.

## Rebuilding

The app has no permanent signature, so macOS treats each build as a new app.
**Quit RibbonKeys first**, then remove its Accessibility entry, rebuild, open it, and
allow it again.

## Icon

`swift scripts/make-icon.swift Resources` redraws it.

## Diagnostics

    defaults write local.ribbonkeys diagnosticLog -bool true

Restart the app. It logs menu item names and the keys that opened them to
`~/Library/Application Support/RibbonKeys/diagnostic.log`, never typed text.
Item names can include file names, for example in Switch Windows.

## Code

- `RibbonKeysCore`: letter maps and the KeyTips state machine, with tests (`swift test`).
- `RibbonKeys`: keyboard tap, Accessibility menu reading, label overlay, menu bar item.

The keyboard tap exists only while an Office app is in front. Keep it that way: a live
tap whose permission is removed freezes all input on the Mac.

## License

[MIT](LICENSE)
