# TillSync UI handoff for Cursor

## Setup (once)

1. Unzip this folder into your repo so it sits at `till-sync/design/tillsync-ui/`.
2. Copy `cursor-rules/tillsync-ui.mdc` to `till-sync/.cursor/rules/tillsync-ui.mdc`.
3. Open `index.html` in a browser to browse every screen.
4. Commit: `git add design .cursor && git commit -m "Add TillSync UI design handoff"`.

## Build

Follow `CURSOR_PROMPTS.md` step by step, one prompt per Cursor chat, and drag the screen's PNG into each chat.

## What's inside

| Path | What |
|---|---|
| `DESIGN_SPEC.md` | Tokens, widget kit, screen to file map, behaviour rules |
| `CURSOR_PROMPTS.md` | Ordered prompts to paste into Cursor |
| `cursor-rules/tillsync-ui.mdc` | Rules Cursor applies to every Flutter UI file |
| `screens/<app>/*.png` | Target look for each screen |
| `screens/<app>/*.html` | Same screen as HTML with exact values |
| `fonts/` | Inter and Space Grotesk TTF files (SIL Open Font License) |
| `index.html` | Gallery of all screens |

Apps: `desktop` (counter PC), `waiter-tablet`, `kitchen-display`, `rider-app`, `customer-app`, `portal-web` (reference only, React).
