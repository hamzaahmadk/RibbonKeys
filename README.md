# RibbonKeys

Finishes the job Office for Mac's KeyTips start. Press Option (Alt), follow the letters
on the ribbon, and when a dropdown opens RibbonKeys labels its items and runs the one
you press, as on Windows: `Alt W F F` freezes panes.

Works in Excel, Word and PowerPoint.

## Setup

1. In Excel: Settings > Accessibility > KeyTips, set the activation keystroke to ⌥.
2. Build with `./scripts/build-app.sh`, then open `dist/RibbonKeys.app`.
3. Allow it in System Settings > Privacy & Security > Accessibility.

## Behavior

- Option pressed and released alone shows KeyTips, even while editing a cell.
  Option with another key (Option+Return for a line break) never does.
- Esc closes a submenu first, then the menu.
- Office for Mac sometimes wants a digit Windows doesn't (`A V 1` for `A V`).
  RibbonKeys adds it.
- Items with no known Windows letter get a free one, usually from their name.
  Galleries of more than 20 choices, such as colors, get none.

## Changing letters

⌥ menu bar icon > Customize Shortcuts, edit the file, then Reload Shortcuts:

    { "excel": { "WF": { "Freeze Top Row": "R" } } }

That is app > keys that open the menu > item name > letter. Your file wins over
`Resources/keymaps.json`. The special menu `"*"` lists paths that need an extra digit.

## Rebuilding

The app has no permanent signature, so macOS treats each build as a new app.
**Quit RibbonKeys first**, then remove its Accessibility entry, rebuild, open it, and
allow it again.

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
