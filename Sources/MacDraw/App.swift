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
    private let dragTile = DragTile()
    private var toolControl: NSSegmentedControl!
    private var colorWell: NSColorWell!
    private var sizeSlider: NSSlider!
    private var sizeLabel: NSTextField!
    private var statusLabel: NSTextField!
    private var messageLabel: NSTextField!

    private var lastSavedURL: URL?
    private var lastSavedChange = 0
    private let defaults = UserDefaults.standard

    private let swatches: [(String, NSColor)] = [
        ("Black", NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)),
        ("Blue", NSColor(srgbRed: 0.12, green: 0.37, blue: 0.82, alpha: 1)),
        ("Red", NSColor(srgbRed: 0.85, green: 0.15, blue: 0.15, alpha: 1)),
        ("Green", NSColor(srgbRed: 0.10, green: 0.60, blue: 0.25, alpha: 1)),
        ("Orange", NSColor(srgbRed: 0.95, green: 0.55, blue: 0.05, alpha: 1)),
        ("Purple", NSColor(srgbRed: 0.50, green: 0.25, blue: 0.75, alpha: 1)),
    ]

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
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 760),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "MacDraw"
        window.minSize = NSSize(width: 720, height: 420)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("MacDrawMainWindow")

        let content = NSView()
        window.contentView = content

        let bar = makeToolbar()
        let status = makeStatusBar()
        let topLine = NSBox()
        topLine.boxType = .separator
        let bottomLine = NSBox()
        bottomLine.boxType = .separator

        for v in [bar, topLine, canvas, bottomLine, status] {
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

            canvas.topAnchor.constraint(equalTo: topLine.bottomAnchor),
            canvas.leadingAnchor.constraint(equalTo: content.leadingAnchor),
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

    private func makeToolbar() -> NSView {
        toolControl = NSSegmentedControl(labels: Tool.allCases.map { $0.name }, trackingMode: .selectOne,
                                         target: self, action: #selector(toolControlChanged(_:)))
        toolControl.refusesFirstResponder = true
        toolControl.toolTip = "Pen (B) · Pencil (N) · Eraser (E) · swap Pen/Pencil (X)"

        colorWell = NSColorWell(frame: NSRect(x: 0, y: 0, width: 44, height: 26))
        colorWell.target = self
        colorWell.action = #selector(colorWellChanged(_:))
        colorWell.refusesFirstResponder = true
        colorWell.widthAnchor.constraint(equalToConstant: 44).isActive = true
        colorWell.heightAnchor.constraint(equalToConstant: 26).isActive = true

        let swatchButtons: [NSView] = swatches.enumerated().map { (index, entry) -> NSView in
            let b = NSButton(title: "", target: self, action: #selector(swatchClicked(_:)))
            b.tag = index
            b.isBordered = false
            b.wantsLayer = true
            b.layer?.backgroundColor = entry.1.cgColor
            b.layer?.cornerRadius = 11
            b.layer?.borderWidth = 1
            b.layer?.borderColor = NSColor(white: 0.5, alpha: 0.5).cgColor
            b.refusesFirstResponder = true
            b.toolTip = entry.0
            b.widthAnchor.constraint(equalToConstant: 22).isActive = true
            b.heightAnchor.constraint(equalToConstant: 22).isActive = true
            return b
        }

        sizeSlider = NSSlider(value: 4, minValue: 1, maxValue: 100,
                              target: self, action: #selector(sizeSliderChanged(_:)))
        sizeSlider.refusesFirstResponder = true
        sizeSlider.toolTip = "Brush size ( [ smaller · ] larger )"
        sizeSlider.widthAnchor.constraint(equalToConstant: 130).isActive = true

        sizeLabel = NSTextField(labelWithString: "4 px")
        sizeLabel.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        sizeLabel.widthAnchor.constraint(equalToConstant: 46).isActive = true

        let undo = toolbarButton("Undo", symbol: "arrow.uturn.backward", action: #selector(undoAction(_:)))
        undo.toolTip = "Undo (⌘Z)"
        let clear = toolbarButton("Clear", symbol: "trash", action: #selector(clearAction(_:)))
        clear.toolTip = "Clear the canvas (⌘⌫), can be undone"
        let save = toolbarButton("Save", symbol: "square.and.arrow.down", action: #selector(quickSave(_:)))
        save.toolTip = "Save to ~/GraphicsTab (⌘S)"

        let dragLabel = NSTextField(labelWithString: "Drag →")
        dragLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        dragLabel.textColor = .secondaryLabelColor
        dragTile.canvas = canvas
        dragTile.widthAnchor.constraint(equalToConstant: 64).isActive = true
        dragTile.heightAnchor.constraint(equalToConstant: 40).isActive = true

        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        spacer.setContentCompressionResistancePriority(.init(1), for: .horizontal)

        var views: [NSView] = [toolControl, verticalLine(), colorWell]
        views += swatchButtons
        views += [verticalLine(), sizeSlider, sizeLabel, spacer, undo, clear, save, verticalLine(), dragLabel, dragTile]

        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 4, left: 12, bottom: 4, right: 12)
        stack.setCustomSpacing(4, after: colorWell)
        return stack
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

    private func toolbarButton(_ title: String, symbol: String, action: Selector) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: title) {
            b.image = img
            b.imagePosition = .imageLeading
        }
        b.bezelStyle = .rounded
        b.refusesFirstResponder = true
        return b
    }

    private func verticalLine() -> NSView {
        let line = NSBox()
        line.boxType = .separator
        line.widthAnchor.constraint(equalToConstant: 1).isActive = true
        line.heightAnchor.constraint(equalToConstant: 26).isActive = true
        return line
    }

    // MARK: - Menus

    private func buildMenu() {
        let main = NSMenu()

        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About MacDraw",
                        action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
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
        edit.addItem(item("Copy Image", #selector(copyImage(_:)), "c"))
        edit.addItem(item("Clear Canvas", #selector(clearAction(_:)), "\u{8}"))
        addSubmenu(edit, title: "Edit", to: main)

        // Single-key shortcuts are handled by the canvas, not set as menu key equivalents, so they
        // never steal typing from text fields (e.g. the colour panel's hex field).
        let tools = NSMenu(title: "Tools")
        tools.addItem(item("Pen    B", #selector(selectPen(_:))))
        tools.addItem(item("Pencil    N", #selector(selectPencil(_:))))
        tools.addItem(item("Eraser    E", #selector(toggleEraser(_:))))
        tools.addItem(item("Swap Pen / Pencil    X", #selector(swapTools(_:))))
        tools.addItem(.separator())
        tools.addItem(item("Smaller Brush    [", #selector(smallerBrush(_:))))
        tools.addItem(item("Larger Brush    ]", #selector(largerBrush(_:))))
        addSubmenu(tools, title: "Tools", to: main)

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
        default: return true
        }
    }

    // MARK: - Controls

    private func focusCanvas() {
        window.makeFirstResponder(canvas)
    }

    @objc private func toolControlChanged(_ sender: NSSegmentedControl) {
        if let t = Tool(rawValue: sender.selectedSegment) { canvas.tool = t }
        focusCanvas()
    }

    @objc private func colorWellChanged(_ sender: NSColorWell) {
        canvas.color = sender.color
        if canvas.tool == .eraser { canvas.tool = canvas.lastDrawingTool }
    }

    @objc private func swatchClicked(_ sender: NSButton) {
        canvas.color = swatches[sender.tag].1
        if canvas.tool == .eraser { canvas.tool = canvas.lastDrawingTool }
        focusCanvas()
    }

    @objc private func sizeSliderChanged(_ sender: NSSlider) {
        canvas.currentSize = CGFloat(sender.doubleValue.rounded())
    }

    @objc private func selectPen(_ sender: Any?) { canvas.tool = .pen }
    @objc private func selectPencil(_ sender: Any?) { canvas.tool = .pencil }
    @objc private func toggleEraser(_ sender: Any?) { canvas.toggleEraser() }
    @objc private func swapTools(_ sender: Any?) { canvas.swapPenPencil() }
    @objc private func smallerBrush(_ sender: Any?) { canvas.adjustSize(smaller: true) }
    @objc private func largerBrush(_ sender: Any?) { canvas.adjustSize(smaller: false) }
    @objc private func undoAction(_ sender: Any?) { canvas.undo(); focusCanvas() }
    @objc private func redoAction(_ sender: Any?) { canvas.redo(); focusCanvas() }
    @objc private func clearAction(_ sender: Any?) { canvas.clearCanvas(); focusCanvas() }

    private func syncControls() {
        guard toolControl != nil else { return }
        let size = canvas.currentSize
        toolControl.selectedSegment = canvas.tool.rawValue
        sizeSlider.doubleValue = Double(size)
        sizeLabel.stringValue = "\(Int(size.rounded())) px"
        if colorWell.color != canvas.color { colorWell.color = canvas.color }
        statusLabel.stringValue = "\(canvas.tool.name) · \(Int(size.rounded())) px  —  hold a pen button to erase"
        saveSettings()
    }

    private func contentChanged() {
        dragTile.refresh()
        window.isDocumentEdited = isUnsaved
    }

    // MARK: - Saving, copying

    @objc func quickSave(_ sender: Any?) {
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

    @objc private func openFolder(_ sender: Any?) {
        do {
            try FileSaver.ensureFolder()
            NSWorkspace.shared.open(FileSaver.folder)
        } catch {
            showError(error)
        }
    }

    @objc private func copyImage(_ sender: Any?) {
        guard let data = canvas.pngData() else { NSSound.beep(); return }
        let item = NSPasteboardItem()
        item.setData(data, forType: .png)
        if let tiff = NSImage(data: data)?.tiffRepresentation {
            item.setData(tiff, forType: .tiff)
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([item])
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

    private func restoreSettings() {
        var sizes = canvas.sizes
        for t in Tool.allCases {
            let v = defaults.double(forKey: "size.\(t.rawValue)")
            if v > 0 { sizes[t] = CGFloat(v) }
        }
        canvas.sizes = sizes
        if let c = defaults.array(forKey: "color") as? [Double], c.count == 4 {
            canvas.color = NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: c[3])
        }
        let saved = Tool(rawValue: defaults.integer(forKey: "tool")) ?? .pen
        canvas.tool = saved == .eraser ? .pen : saved
    }

    private func saveSettings() {
        for t in Tool.allCases {
            defaults.set(Double(canvas.sizes[t] ?? t.defaultSize), forKey: "size.\(t.rawValue)")
        }
        if let c = canvas.color.usingColorSpace(.sRGB) {
            defaults.set([Double(c.redComponent), Double(c.greenComponent),
                          Double(c.blueComponent), Double(c.alphaComponent)], forKey: "color")
        }
        defaults.set(canvas.tool.rawValue, forKey: "tool")
    }
}
