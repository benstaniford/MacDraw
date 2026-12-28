# MacDraw

A small, native macOS drawing app made for graphics tablets. Written in Swift and AppKit with no dependencies.

- Runs on **Apple Silicon and Intel** (universal binary), **macOS 13 Ventura and later**
- Pressure-sensitive **pen**, **pencil** and **spray can**, a **highlighter** for marking up, plus an eraser
- Paint-style tools: **line**, **arrow**, **shapes** (including flowchart shapes), **fill**, **eye dropper**, **text** with any installed font, and **crop**
- A **ruler** for marking real distances on photos: give it one known length and it works out the rest
- A **colour picker**: one-click swatches, plus a colour wheel, hex entry and the full macOS colour panel
- **Hold a pen button to erase**, and let go to go back to drawing
- **⌘S saves instantly** to `~/GraphicsTab` as `drawing-0001.png`, `drawing-0002.png`, … (the folder is created if it's missing)
- **Drag the thumbnail** in the toolbar into Microsoft Teams, OneNote or Finder, or press **⌘C** and paste
- **Mark up a screenshot**: paste it with **⌘V**, drop a PNG/JPEG on the window, or open one with **⌘O**

## Install

Download `MacDraw-x.y.z.dmg` (or `.zip`) from [Releases](../../releases) and drag MacDraw into Applications.

The app is ad-hoc signed but not notarised, so the first time you open it, right-click it and choose **Open**. You can also clear the quarantine flag:

```bash
xattr -dr com.apple.quarantine /Applications/MacDraw.app
```

## Tools

Pick a tool from the palette on the left, or press its key. The bar at the top holds the colour, the line thickness, the opacity and the options for the current tool.

| Key | Tool | Notes |
|---|---|---|
| `B` | Pen | Pressure changes the width |
| `N` | Pencil | Pressure changes the darkness |
| `E` | Eraser | Press again to go back to the last tool |
| `S` | Spray can | Keeps spraying while you hold still. Press harder for more paint |
| `H` | Highlighter | See-through flat tip that doesn't darken where it overlaps and leaves ink under it dark. Keeps its own colour (yellow to start). Hold ⇧ for a straight line |
| `F` | Fill | Fills the area you click. Tolerance is in the top bar |
| `I` | Eye dropper | Picks a colour, then goes back to the last tool. ⌥-click does the same with any tool |
| `L` | Line | Hold ⇧ to snap to 45° |
| `A` | Arrow | One head or both ends. Hold ⇧ to snap to 45° |
| `D` | Ruler | Drag along something and type its length in mm, cm, m or km. The first ruler sets the scale, and later ones suggest their distance: press ↩ to accept it or type another. Tick *Set scale from this* to change the scale. Clearing the canvas or opening another image resets it. Click the last ruler to retype its distance. Hold ⇧ to snap to 45° |
| `R` | Shapes | Rectangle, rounded rectangle, terminator, ellipse, diamond, parallelogram, document, cylinder, hexagon, triangle. Outline, filled, or outline on white (good for flowcharts drawn over lines). Hold ⇧ for a square or circle |
| `T` | Text | Click and type. Pick the font, size, bold and italic in the top bar. ⌘↩ or click away to finish, Esc to cancel |
| `C` | Crop | Drag around the part to keep. ⌘Z undoes it |

Esc cancels a shape or crop while you're dragging.

The last line, arrow, ruler, shape or text you place stays editable until you do something else: drag it to move it, drag its handles to resize it (or the ends of a line or ruler to move them), nudge it with the arrow keys, or change the colour, thickness, fill, shape or font and it changes too. Click text with the Text tool to retype it. Each change is one undo step. It becomes part of the picture when you pick another tool, draw somewhere else, or press Esc. Holding a pen button erases whatever tool is selected.

## Shortcuts

| Key | Action |
|---|---|
| `X` | Swap pen ↔ pencil |
| `[` / `]` | Thinner / thicker (smaller / larger font with the Text tool) |
| `1`–`9` / `0` | Opacity 10–90% / solid (painting tools; not the eraser) |
| `⌘+` / `⌘−` | Zoom in / out (or pinch) |
| `⌘0` / `⌘9` | Actual size / zoom to fit |
| Space-drag | Scroll the view (or scroll with two fingers) |
| `⌘Z` / `⇧⌘Z` | Undo / redo |
| `⌘⌫` | Clear canvas (can be undone) |
| `⌘S` | Quick save to `~/GraphicsTab` |
| `⇧⌘S` | Save As… (dialog opens in `~/GraphicsTab`) |
| `⌘C` | Copy the drawing as an image |
| `⌘V` | Paste an image onto the drawing (can be undone) |
| `⌘O` | Open an image as a new drawing (starts in `~/GraphicsTab`) |
| `⇧⌘O` | Open the `~/GraphicsTab` folder |

Each tool remembers its own thickness. Your tool, colour, opacity, thicknesses, shape and font choices are kept between launches. After a crop, saving, copying and dragging all use the cropped picture.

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
