import AppKit
import UniformTypeIdentifiers

@main
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) {
            app.run()
        }
    }

    private var window: NSWindow!
    private let canvas = CanvasView()
    private lazy var scrollView = CanvasScrollView(canvas: canvas)
    private let dragTile = DragTile()
    private let palette = ToolPalette()
    private var topBar: TopBar!
    private var statusLabel: NSTextField!
    private var messageLabel: NSTextField!
    private var preferences: PreferencesWindowController?

    private var lastSavedURL: URL?
    private var lastSavedChange = 0
    private let defaults = UserDefaults.standard

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Every tablet sample, not one per screen refresh: smoother fast strokes.
        NSEvent.isMouseCoalescingEnabled = false

        buildMenu()
        buildWindow()
        restoreSettings()
        canvas.onStateChange = { [weak self] in self?.syncControls() }
        canvas.onContentChange = { [weak self] in self?.contentChanged() }
        syncControls()

        // Proximity events don't always reach the view, so pass them on.
        NSEvent.addLocalMonitorForEvents(matching: .tabletProximity) { [weak self] event in
            self?.canvas.tabletProximity(with: event)
            return event
        }

        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(canvas)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard window.isVisible else { return .terminateNow }
        return confirmUnsaved() ? .terminateNow : .terminateCancel
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        confirmUnsaved()
    }

    /// Asks about unsaved work. Returns false if the user cancelled.
    private func confirmUnsaved() -> Bool {
        canvas.commitText()
        canvas.settleRuler()
        guard isUnsaved else { return true }
        let alert = NSAlert()
        alert.messageText = "Save your drawing first?"
        alert.informativeText = "It will be saved in ~/GraphicsTab."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            quickSave(nil)
            return !isUnsaved
        case .alertSecondButtonReturn:
            return true
        default:
            return false
        }
    }

    private var isUnsaved: Bool {
        canvas.hasContent && canvas.changeCount != lastSavedChange
    }

    // MARK: - Window

    private func buildWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 780),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "MacDraw"
        window.minSize = NSSize(width: 980, height: 480)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("MacDrawMainWindow")

        // An earlier build could squash the window and that size got remembered: undo it.
        if window.frame.width < window.minSize.width || window.frame.height < window.minSize.height {
            window.setContentSize(NSSize(width: 1200, height: 780))
            window.center()
        }

        let content = NSView()
        window.contentView = content

        topBar = TopBar(canvas: canvas, dragTile: dragTile, target: self,
                        undo: #selector(undoAction(_:)), clear: #selector(clearAction(_:)),
                        save: #selector(quickSave(_:)), settings: #selector(showPreferences(_:)))
        palette.onSelect = { [weak self] t in self?.choose(t) }
        palette.onSelectPenTip = { [weak self] tip in
            guard let self else { return }
            self.canvas.penTip = tip
            self.choose(.pen)
        }
        palette.onSelectPencilKind = { [weak self] kind in
            guard let self else { return }
            self.canvas.pencilKind = kind
            self.choose(.pencil)
        }
        scrollView.onZoomChange = { [weak self] in self?.syncControls() }
        Self.layOut(content: content, bar: topBar.view, palette: palette, canvas: scrollView, status: makeStatusBar())
    }

    /// Top bar, then palette | canvas, then status bar, with separator lines between.
    static func layOut(content: NSView, bar: NSView, palette: NSView, canvas: NSView, status: NSView) {
        let topLine = NSBox()
        topLine.boxType = .separator
        let bottomLine = NSBox()
        bottomLine.boxType = .separator
        // A separator decides its direction from its frame. Made with a zero frame it counts as
        // horizontal and wants to be 1 point tall, which squashed the whole window. Start it tall
        // and let it stretch.
        let paletteLine = NSBox(frame: NSRect(x: 0, y: 0, width: 1, height: 100))
        paletteLine.boxType = .separator
        paletteLine.setContentHuggingPriority(.init(1), for: .vertical)
        paletteLine.setContentCompressionResistancePriority(.init(1), for: .vertical)

        for v in [bar, topLine, palette, paletteLine, canvas, bottomLine, status] {
            v.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(v)
        }

        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: content.topAnchor),
            bar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            bar.heightAnchor.constraint(equalToConstant: 52),

            topLine.topAnchor.constraint(equalTo: bar.bottomAnchor),
            topLine.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            topLine.trailingAnchor.constraint(equalTo: content.trailingAnchor),

            palette.topAnchor.constraint(equalTo: topLine.bottomAnchor),
            palette.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            palette.bottomAnchor.constraint(equalTo: bottomLine.topAnchor),
            palette.widthAnchor.constraint(equalToConstant: ToolPalette.width),

            paletteLine.topAnchor.constraint(equalTo: topLine.bottomAnchor),
            paletteLine.leadingAnchor.constraint(equalTo: palette.trailingAnchor),
            paletteLine.bottomAnchor.constraint(equalTo: bottomLine.topAnchor),
            paletteLine.widthAnchor.constraint(equalToConstant: 1),

            canvas.topAnchor.constraint(equalTo: topLine.bottomAnchor),
            canvas.leadingAnchor.constraint(equalTo: paletteLine.trailingAnchor),
            canvas.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            canvas.bottomAnchor.constraint(equalTo: bottomLine.topAnchor),

            bottomLine.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            bottomLine.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            bottomLine.bottomAnchor.constraint(equalTo: status.topAnchor),

            status.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            status.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            status.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            status.heightAnchor.constraint(equalToConstant: 24),
        ])
    }

    private func makeStatusBar() -> NSView {
        statusLabel = NSTextField(labelWithString: "")
        statusLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        statusLabel.textColor = .secondaryLabelColor
        messageLabel = NSTextField(labelWithString: "")
        messageLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        messageLabel.alignment = .right
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let stack = NSStackView(views: [statusLabel, spacer, messageLabel])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        return stack
    }

    // MARK: - Menus

    private func buildMenu() {
        let main = NSMenu()

        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About MacDraw",
                        action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(item("Settings…", #selector(showPreferences(_:)), ","))
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide MacDraw", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "Hide Others",
                                         action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit MacDraw", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        addSubmenu(appMenu, title: "MacDraw", to: main)

        let file = NSMenu(title: "File")
        file.addItem(item("Open…", #selector(openImage(_:)), "o"))
        file.addItem(.separator())
        file.addItem(item("Save", #selector(quickSave(_:)), "s"))
        file.addItem(item("Save As…", #selector(saveAs(_:)), "s", [.command, .shift]))
        file.addItem(.separator())
        file.addItem(item("Open GraphicsTab Folder", #selector(openFolder(_:)), "o", [.command, .shift]))
        file.addItem(.separator())
        let close = NSMenuItem(title: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        file.addItem(close)
        addSubmenu(file, title: "File", to: main)

        let edit = NSMenu(title: "Edit")
        edit.addItem(item("Undo", #selector(undoAction(_:)), "z"))
        edit.addItem(item("Redo", #selector(redoAction(_:)), "z", [.command, .shift]))
        edit.addItem(.separator())
        // No target, like Paste: a text box cuts text, otherwise the canvas cuts the selection.
        edit.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        edit.addItem(item("Copy Image", #selector(copyImage(_:)), "c"))
        // No target: a text box being typed in (or the colour panel's hex field) pastes text;
        // otherwise it reaches the canvas, or this delegate, and pastes a picture.
        let paste = NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(paste)
        edit.addItem(item("Clear Canvas", #selector(clearAction(_:)), "\u{8}"))
        addSubmenu(edit, title: "Edit", to: main)

        // Single-key shortcuts are handled by the canvas, not set as menu key equivalents, so they
        // never steal typing from text fields (e.g. the colour panel's hex field).
        let tools = NSMenu(title: "Tools")
        for t in Tool.allCases {
            if t == .spray || t == .line { tools.addItem(.separator()) }
            let mi = item("\(t.name)    \(t.shortcut.uppercased())", #selector(selectToolItem(_:)))
            mi.tag = t.rawValue
            tools.addItem(mi)
        }
        tools.addItem(.separator())
        tools.addItem(item("Swap Pen / Pencil    X", #selector(swapTools(_:))))
        tools.addItem(.separator())
        tools.addItem(item("Thinner    [", #selector(smallerBrush(_:))))
        tools.addItem(item("Thicker    ]", #selector(largerBrush(_:))))
        addSubmenu(tools, title: "Tools", to: main)

        let view = NSMenu(title: "View")
        view.addItem(item("Zoom In", #selector(zoomIn(_:)), "+"))
        // ⌘= as well, so zooming in doesn't need shift on most keyboards.
        let zoomInAlt = item("Zoom In", #selector(zoomIn(_:)), "=")
        zoomInAlt.isHidden = true
        zoomInAlt.allowsKeyEquivalentWhenHidden = true
        view.addItem(zoomInAlt)
        view.addItem(item("Zoom Out", #selector(zoomOut(_:)), "-"))
        view.addItem(item("Actual Size", #selector(actualSize(_:)), "0"))
        view.addItem(item("Zoom to Fit", #selector(zoomToFit(_:)), "9"))
        addSubmenu(view, title: "View", to: main)

        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        addSubmenu(windowMenu, title: "Window", to: main)
        NSApp.windowsMenu = windowMenu

        NSApp.mainMenu = main
    }

    private func addSubmenu(_ menu: NSMenu, title: String, to main: NSMenu) {
        let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        holder.submenu = menu
        main.addItem(holder)
    }

    private func item(_ title: String, _ action: Selector, _ key: String = "",
                      _ mods: NSEvent.ModifierFlags = [.command]) -> NSMenuItem {
        let mi = NSMenuItem(title: title, action: action, keyEquivalent: key)
        mi.keyEquivalentModifierMask = key.isEmpty ? [] : mods
        mi.target = self
        return mi
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(undoAction(_:)): return canvas.canUndo
        case #selector(redoAction(_:)): return canvas.canRedo
        case #selector(clearAction(_:)): return canvas.hasContent
        case #selector(copyImage(_:)):
            menuItem.title = canvas.hasSelection ? "Copy Selection" : "Copy Image"
            return true
        case #selector(paste(_:)): return canvas.validateMenuItem(menuItem)
        case #selector(selectToolItem(_:)):
            menuItem.state = menuItem.tag == canvas.tool.rawValue ? .on : .off
            return true
        default: return true
        }
    }

    // MARK: - Controls

    private func focusCanvas() {
        canvas.takeFocus()
    }

    private func choose(_ t: Tool) {
        if t == .eraser && canvas.tool == .eraser {
            canvas.toggleEraser()
        } else {
            canvas.tool = t
        }
        focusCanvas()
    }

    @objc private func selectToolItem(_ sender: NSMenuItem) {
        if let t = Tool(rawValue: sender.tag) { choose(t) }
    }

    @objc private func showPreferences(_ sender: Any?) {
        if preferences == nil {
            let p = PreferencesWindowController()
            p.onSmoothingChange = { [weak self] level in self?.canvas.smoothing = level }
            preferences = p
        }
        preferences?.smoothing = canvas.smoothing
        preferences?.showWindow(nil)
    }

    @objc private func swapTools(_ sender: Any?) { canvas.swapPenPencil() }
    @objc private func zoomIn(_ sender: Any?) { scrollView.zoomIn() }
    @objc private func zoomOut(_ sender: Any?) { scrollView.zoomOut() }
    @objc private func actualSize(_ sender: Any?) { scrollView.actualSize() }
    @objc private func zoomToFit(_ sender: Any?) { scrollView.zoomToFit() }
    @objc private func smallerBrush(_ sender: Any?) { canvas.adjustSize(smaller: true) }
    @objc private func largerBrush(_ sender: Any?) { canvas.adjustSize(smaller: false) }
    @objc func undoAction(_ sender: Any?) { canvas.undo(); focusCanvas() }
    @objc private func redoAction(_ sender: Any?) { canvas.redo(); focusCanvas() }
    @objc func clearAction(_ sender: Any?) { canvas.clearCanvas(); focusCanvas() }

    private func syncControls() {
        guard topBar != nil else { return }
        let t = canvas.tool
        palette.selected = t
        palette.penTip = canvas.penTip
        palette.pencilKind = canvas.pencilKind
        topBar.sync()
        var status = t.name
        if t == .pen {
            status += " · \(canvas.penTip.name)"
        } else if t == .pencil {
            status += " · \(canvas.pencilKind.name)"
        }
        if t.usesThickness {
            status += " · \(Int(canvas.currentSize.rounded())) px"
        } else if t == .text {
            status += " · \(canvas.textStyle.family) \(Int(canvas.textStyle.size.rounded())) pt"
        }
        if t.usesOpacity && canvas.opacity < 1 {
            status += " · \(Int((canvas.opacity * 100).rounded()))% opacity"
        }
        if t.usesFlow && canvas.flow < 1 {
            status += " · \(Int((canvas.flow * 100).rounded()))% flow"
        }
        if t.isFreehand && canvas.smoothing != .off {
            status += " · \(canvas.smoothing.name.lowercased()) smoothing"
        }
        let zoom = scrollView.magnification
        if abs(zoom - 1) > 0.001 {
            status += " · \(Int((zoom * 100).rounded()))% zoom"
        }
        statusLabel.stringValue = status + "  —  " + t.hint
        saveSettings()
    }

    private func contentChanged() {
        dragTile.refresh()
        window.isDocumentEdited = isUnsaved
    }

    // MARK: - Saving, copying

    @objc func quickSave(_ sender: Any?) {
        canvas.settleRuler()
        if let url = lastSavedURL, lastSavedChange == canvas.changeCount,
           FileManager.default.fileExists(atPath: url.path) {
            flash("Already saved as \(url.lastPathComponent)")
            return
        }
        guard let data = canvas.pngData() else { NSSound.beep(); return }
        do {
            let url = try FileSaver.quickSave(data)
            markSaved(url)
            flash("Saved \(url.lastPathComponent) in ~/GraphicsTab")
        } catch {
            showError(error)
        }
    }

    @objc func saveAs(_ sender: Any?) {
        guard let data = canvas.pngData() else { NSSound.beep(); return }
        try? FileSaver.ensureFolder()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        panel.directoryURL = FileSaver.folder
        panel.nameFieldStringValue = FileSaver.nextURL().lastPathComponent
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            do {
                try data.write(to: url, options: .atomic)
                self.markSaved(url)
                self.flash("Saved \(url.lastPathComponent)")
            } catch {
                self.showError(error)
            }
        }
    }

    /// Opens a picture as a new drawing, in ~/GraphicsTab to start with.
    @objc private func openImage(_ sender: Any?) {
        guard confirmUnsaved() else { return }
        try? FileSaver.ensureFolder()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = FileSaver.folder
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            guard let image = ImageImport.load(url) else {
                let alert = NSAlert()
                alert.messageText = "Couldn't open \(url.lastPathComponent)"
                alert.informativeText = "It isn't a picture MacDraw can read."
                alert.beginSheetModal(for: self.window)
                return
            }
            self.canvas.placeImage(image, replacing: true)
            self.markSaved(url)
            self.focusCanvas()
            self.flash("Opened \(url.lastPathComponent)")
        }
    }

    /// Paste when the canvas isn't the first responder (e.g. a toolbar control has focus).
    @objc func paste(_ sender: Any?) {
        canvas.paste(sender)
        focusCanvas()
    }

    @objc private func openFolder(_ sender: Any?) {
        do {
            try FileSaver.ensureFolder()
            NSWorkspace.shared.open(FileSaver.folder)
        } catch {
            showError(error)
        }
    }

    /// Copies the selection if there is one, otherwise the whole drawing.
    @objc private func copyImage(_ sender: Any?) {
        if canvas.hasSelection {
            if canvas.copySelection(to: .general) { flash("Copied the selection to the clipboard") }
            return
        }
        guard let data = canvas.pngData() else { NSSound.beep(); return }
        CanvasView.writePNG(data, to: .general)
        flash("Copied the drawing to the clipboard")
    }

    private func markSaved(_ url: URL) {
        lastSavedURL = url
        lastSavedChange = canvas.changeCount
        window.isDocumentEdited = false
    }

    private func showError(_ error: Error) {
        NSAlert(error: error).beginSheetModal(for: window)
    }

    private func flash(_ message: String) {
        messageLabel.stringValue = message
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(clearMessage), object: nil)
        perform(#selector(clearMessage), with: nil, afterDelay: 4)
    }

    @objc private func clearMessage() {
        messageLabel.stringValue = ""
    }

    // MARK: - Settings

    private func int(_ key: String) -> Int? {
        defaults.object(forKey: key) as? Int
    }

    private func restoreSettings() {
        var sizes = canvas.sizes
        for t in Tool.allCases {
            let v = defaults.double(forKey: "size.\(t.rawValue)")
            if v > 0 { sizes[t] = CGFloat(v) }
        }
        canvas.sizes = sizes
        if let c = defaults.array(forKey: "color") as? [Double], c.count == 4 {
            canvas.inkColor = NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: c[3])
        }
        if let c = defaults.array(forKey: "highlighterColor") as? [Double], c.count == 4 {
            canvas.highlighterColor = NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: c[3])
        }
        let opacity = defaults.double(forKey: "opacity")
        if opacity > 0 { canvas.opacity = CGFloat(opacity) }
        let flow = defaults.double(forKey: "flow")
        if flow > 0 { canvas.flow = CGFloat(flow) }
        if let v = int("shapeKind"), let k = ShapeKind(rawValue: v), ShapeKind.pickable.contains(k) {
            canvas.shapeKind = k
        }
        if let v = int("penTip"), let tip = PenTip(rawValue: v) { canvas.penTip = tip }
        if let v = int("pencilKind"), let k = PencilKind(rawValue: v) { canvas.pencilKind = k }
        if let v = int("fillStyle"), let f = FillStyle(rawValue: v) { canvas.fillStyle = f }
        if let v = int("arrowHeads"), let a = ArrowHeads(rawValue: v) { canvas.arrowHeads = a }
        if let v = int("rulerUnit"), let u = LengthUnit(rawValue: v) { canvas.rulerUnit = u }
        if let v = int("fillTolerance"), let t = FillTolerance(rawValue: v) { canvas.fillTolerance = t }
        if let v = int("smoothing"), let s = Smoothing(rawValue: v) { canvas.smoothing = s }

        var style = canvas.textStyle
        if let family = defaults.string(forKey: "font.family"),
           NSFontManager.shared.availableFontFamilies.contains(family) {
            style.family = family
        }
        let size = defaults.double(forKey: "font.size")
        if size > 0 { style.size = CGFloat(size) }
        style.bold = defaults.bool(forKey: "font.bold")
        style.italic = defaults.bool(forKey: "font.italic")
        canvas.textStyle = style

        let saved = Tool(rawValue: defaults.integer(forKey: "tool")) ?? .pen
        canvas.tool = saved.isRestorable ? saved : .pen
    }

    private func saveSettings() {
        for t in Tool.allCases {
            defaults.set(Double(canvas.sizes[t] ?? t.defaultSize), forKey: "size.\(t.rawValue)")
        }
        for (color, key) in [(canvas.inkColor, "color"), (canvas.highlighterColor, "highlighterColor")] {
            if let c = color.usingColorSpace(.sRGB) {
                defaults.set([Double(c.redComponent), Double(c.greenComponent),
                              Double(c.blueComponent), Double(c.alphaComponent)], forKey: key)
            }
        }
        defaults.set(Double(canvas.opacity), forKey: "opacity")
        defaults.set(Double(canvas.flow), forKey: "flow")
        defaults.set(canvas.tool.rawValue, forKey: "tool")
        defaults.set(canvas.shapeKind.rawValue, forKey: "shapeKind")
        defaults.set(canvas.penTip.rawValue, forKey: "penTip")
        defaults.set(canvas.pencilKind.rawValue, forKey: "pencilKind")
        defaults.set(canvas.fillStyle.rawValue, forKey: "fillStyle")
        defaults.set(canvas.arrowHeads.rawValue, forKey: "arrowHeads")
        defaults.set(canvas.rulerUnit.rawValue, forKey: "rulerUnit")
        defaults.set(canvas.fillTolerance.rawValue, forKey: "fillTolerance")
        defaults.set(canvas.smoothing.rawValue, forKey: "smoothing")
        defaults.set(canvas.textStyle.family, forKey: "font.family")
        defaults.set(Double(canvas.textStyle.size), forKey: "font.size")
        defaults.set(canvas.textStyle.bold, forKey: "font.bold")
        defaults.set(canvas.textStyle.italic, forKey: "font.italic")
    }
}
