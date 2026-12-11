# MacDraw

A small, native macOS drawing app made for graphics tablets. Written in Swift and AppKit with no dependencies.

- Runs on **Apple Silicon and Intel** (universal binary), **macOS 13 Ventura and later**
- Pressure-sensitive **pen** and **pencil**, plus an eraser
- **Hold a pen button to erase**, and let go to go back to drawing
- **⌘S saves instantly** to `~/GraphicsTab` as `drawing-0001.png`, `drawing-0002.png`, … (the folder is created if it's missing)
- **Drag the thumbnail** in the toolbar into Microsoft Teams, OneNote or Finder, or press **⌘C** and paste

## Install

Download `MacDraw-x.y.z.dmg` (or `.zip`) from [Releases](../../releases) and drag MacDraw into Applications.

The app is ad-hoc signed but not notarised, so the first time you open it, right-click it and choose **Open**. You can also clear the quarantine flag:

```bash
xattr -dr com.apple.quarantine /Applications/MacDraw.app
```

## Shortcuts

| Key | Action |
|---|---|
| `B` | Pen |
| `N` | Pencil |
| `E` | Eraser on/off |
| `X` | Swap pen ↔ pencil |
| `[` / `]` | Smaller / larger brush |
| `⌘Z` / `⇧⌘Z` | Undo / redo |
| `⌘⌫` | Clear canvas (can be undone) |
| `⌘S` | Quick save to `~/GraphicsTab` |
| `⇧⌘S` | Save As… (dialog opens in `~/GraphicsTab`) |
| `⌘C` | Copy the drawing as an image |
| `⇧⌘O` | Open the `~/GraphicsTab` folder |

Each tool remembers its own size. Your tool, colour and sizes are kept between launches.

## Setting up a Gaomon S620

Do this in the Gaomon tablet driver app.

**Pen buttons.** Set one barrel button to **Right Click** (the lower button usually is by default). In MacDraw, holding that button while the nib touches the tablet erases, with pressure. A button set to **Middle Click** erases the same way. Hovering with the button held doesn't erase. Only touching down does.

**Express keys.** Map the four keys to keyboard shortcuts. Suggested:

| Key | Shortcut | Does |
|---|---|---|
| K1 | `⌘Z` | Undo |
| K2 | `X` | Swap pen ↔ pencil |
| K3 | `⌘S` | Save |
| K4 | `⌘C` | Copy image (then paste in Teams or OneNote) |

`[` and `]` are also good choices if you'd rather change the brush size from the tablet.

If pressure doesn't work, make sure the Gaomon driver is running and has been allowed under *System Settings → Privacy & Security → Accessibility*. Also check that the tablet is in pen mode rather than mouse mode.

## Building

You need Xcode 15 or later (Swift 5.9+) on macOS.

```bash
scripts/build-app.sh          # → build/MacDraw.app (universal, ad-hoc signed)
open build/MacDraw.app
```

For quick development runs, use `swift run`.

## Releases

GitHub Actions builds every push to `main` (the **Build** workflow, with the app attached as an artifact). To publish a release:

```bash
scripts/make-release
```

The script bumps the patch version of the latest `vX.Y.Z` tag, or starts at `v0.1.0`, and pushes the new tag. The **Release** workflow then builds the universal app and attaches a `.zip` and a `.dmg` to a new GitHub Release.
