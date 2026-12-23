import Cocoa
import ServiceManagement
import ApplicationServices

private final class PatternDropField: NSTextField {
    var onCommitPattern: ((String) -> Void)?
    var onLivePreview: ((String) -> Void)?

    private static let tokenPasteboardType = NSPasteboard.PasteboardType("com.snapflow.filename-token")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configureField()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureField()
    }

    private func configureField() {
        isEditable = true
        isSelectable = true
        isBezeled = true
        bezelStyle = .roundedBezel
        drawsBackground = true
        focusRingType = .exterior
        registerForDraggedTypes([Self.tokenPasteboardType, .string])
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if let editor = currentEditor() as? NSTextView {
            editor.mouseDown(with: event)
        } else {
            super.mouseDown(with: event)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
              let editor = window?.firstResponder as? NSTextView,
              editor.delegate as? NSTextField === self else {
            return super.performKeyEquivalent(with: event)
        }

        switch event.charactersIgnoringModifiers?.lowercased() {
        case "a":
            editor.selectAll(nil)
            return true
        case "c":
            editor.copy(nil)
            return true
        case "x":
            editor.cut(nil)
            return true
        case "v":
            editor.paste(nil)
            return true
        default:
            return super.performKeyEquivalent(with: event)
        }
    }

    override func textDidChange(_ notification: Notification) {
        super.textDidChange(notification)
        onLivePreview?(stringValue)
    }

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        onCommitPattern?(stringValue)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        layer?.borderColor = NSColor.controlAccentColor.cgColor
        layer?.borderWidth = 1.5
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        layer?.borderColor = NSColor.separatorColor.cgColor
        layer?.borderWidth = 1.0
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        layer?.borderColor = NSColor.separatorColor.cgColor
        layer?.borderWidth = 1.0

        let pb = sender.draggingPasteboard
        let token = pb.string(forType: Self.tokenPasteboardType) ?? pb.string(forType: .string) ?? ""
        guard !token.isEmpty else { return false }

        let current = stringValue
        let separator = (current.isEmpty || current.hasSuffix(" ")) ? "" : " "
        let updated = current + separator + token
        stringValue = updated
        onLivePreview?(updated)
        onCommitPattern?(updated)
        return true
    }
}

private final class NavButtonCell: NSButtonCell {
    private let leadingInset: CGFloat = 10

    override func imageRect(forBounds rect: NSRect) -> NSRect {
        var r = super.imageRect(forBounds: rect)
        r.origin.x += leadingInset
        return r
    }

    override func titleRect(forBounds rect: NSRect) -> NSRect {
        var r = super.titleRect(forBounds: rect)
        r.origin.x += leadingInset
        r.size.width = max(0, rect.maxX - r.origin.x - 6)
        return r
    }
}

private final class DraggablePillButton: NSButton, NSDraggingSource {
    let tokenValue: String
    private var mouseDownLocation: NSPoint = .zero

    init(title: String, token: String, target: AnyObject?, action: Selector?) {
        self.tokenValue = token
        super.init(frame: .zero)
        self.title = title
        self.target = target
        self.action = action
        bezelStyle = .inline
        font = .systemFont(ofSize: 11.5, weight: .medium)
        wantsLayer = true
        layer?.cornerRadius = 10
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownLocation = convert(event.locationInWindow, from: nil)
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        let current = convert(event.locationInWindow, from: nil)
        let dist = hypot(current.x - mouseDownLocation.x, current.y - mouseDownLocation.y)
        guard dist > 4 else { return }

        let item = NSPasteboardItem()
        item.setString(tokenValue, forType: NSPasteboard.PasteboardType("com.snapflow.filename-token"))
        item.setString(tokenValue, forType: .string)

        let dragItem = NSDraggingItem(pasteboardWriter: item)
        dragItem.setDraggingFrame(bounds, contents: snapshotImage())
        beginDraggingSession(with: [dragItem], event: event, source: self)
    }

    private func snapshotImage() -> NSImage {
        let img = NSImage(size: bounds.size)
        img.lockFocus()
        if let ctx = NSGraphicsContext.current?.cgContext {
            layer?.render(in: ctx)
        }
        img.unlockFocus()
        return img
    }
}

enum FilenameDeduplicator {
    static func uniqueURL(in directory: URL, baseName: String, ext: String) -> URL {
        let fm = FileManager.default
        let cleanBase = baseName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "SnapFlow" : baseName
        var candidate = directory.appendingPathComponent("\(cleanBase).\(ext)")
        var counter = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(cleanBase) (\(counter)).\(ext)")
            counter += 1
        }
        return candidate
    }
}

final class SettingsWindow: NSWindow, NSWindowDelegate, NSTextFieldDelegate {
    private static let defaultFilenamePattern = "{app} - {time}, {date}"
    private static let lastCaptureSuccessKey = "snapflow_lastCaptureSuccess"

    private enum Tab: Int, CaseIterable {
        case general = 0
        case shortcuts
        case capture
        case output
        case editorPin
        case ocrPrivacy
        case permissions
        case about

        var title: String {
            switch self {
            case .general: return "General"
            case .shortcuts: return "Shortcuts"
            case .capture: return "Capture"
            case .output: return "Output"
            case .editorPin: return "Editor & Pin"
            case .ocrPrivacy: return "OCR & Privacy"
            case .permissions: return "Permissions"
            case .about: return "About"
            }
        }

        var symbol: String {
            switch self {
            case .general: return "gearshape"
            case .shortcuts: return "command"
            case .capture: return "viewfinder"
            case .output: return "square.and.arrow.down"
            case .editorPin: return "slider.horizontal.3"
            case .ocrPrivacy: return "text.viewfinder"
            case .permissions: return "lock.shield"
            case .about: return "info.circle"
            }
        }
    }

    private struct ShortcutSlot {
        let id: String
        let title: String
        let defaultDisplay: String
        let defaultKeyCode: UInt16
        let defaultModifiers: UInt
    }

    private let shortcutSlots: [ShortcutSlot] = [
        ShortcutSlot(id: "shortcut_fullScreen", title: "Capture Entire Screen", defaultDisplay: "⌘⇧3", defaultKeyCode: 20, defaultModifiers: NSEvent.ModifierFlags([.command, .shift]).rawValue),
        ShortcutSlot(id: "shortcut_area", title: "Capture Selected Area", defaultDisplay: "⌘⇧4", defaultKeyCode: 21, defaultModifiers: NSEvent.ModifierFlags([.command, .shift]).rawValue),
        ShortcutSlot(id: "shortcut_ocr", title: "Capture Text (OCR)", defaultDisplay: "⌘⇧2", defaultKeyCode: 19, defaultModifiers: NSEvent.ModifierFlags([.command, .shift]).rawValue),
        ShortcutSlot(id: "shortcut_scroll", title: "Capture Scrolling Screenshot", defaultDisplay: "⌘⇧6", defaultKeyCode: 22, defaultModifiers: NSEvent.ModifierFlags([.command, .shift]).rawValue),
        ShortcutSlot(id: "shortcut_qr", title: "Scan QR Code", defaultDisplay: "⌘⇧7", defaultKeyCode: 26, defaultModifiers: NSEvent.ModifierFlags([.command, .shift]).rawValue),
        ShortcutSlot(id: "shortcut_editor", title: "Open Editor (Last)", defaultDisplay: "⌘⇧E", defaultKeyCode: 14, defaultModifiers: NSEvent.ModifierFlags([.command, .shift]).rawValue),
        ShortcutSlot(id: "shortcut_pin", title: "Pin Last Capture", defaultDisplay: "⌘⇧P", defaultKeyCode: 35, defaultModifiers: NSEvent.ModifierFlags([.command, .shift]).rawValue)
    ]

    private let cardHorizontalInset: CGFloat = 18
    private let switchRightInset: CGFloat = 26

    private let onShortcutToggle: (Bool) -> Void
    private var navButtons: [Tab: NSButton] = [:]
    private var panes: [Tab: NSView] = [:]
    private var activeTab: Tab = .general
    private var rootGlass: NSVisualEffectView!
    private var sidebar: NSVisualEffectView!
    private var cards: [NSVisualEffectView] = []
    private let contentContainer = NSView()
    private var isUpdatingDockPolicy = false
    private var activationObserver: NSObjectProtocol?
    private var captureSuccessObserver: NSObjectProtocol?

    // General
    private var appearancePopup: NSPopUpButton!
    private var dockBehaviorPopup: NSPopUpButton!
    private var launchAtLoginSwitch: NSControl!
    private var autoCopySwitch: NSControl!
    private var launchAtLoginStatus: NSTextField!
    private var openLoginItemsButton: NSButton!

    // Shortcuts
    private var shortcutSwitch: NSControl!
    private var shortcutButtons: [String: NSButton] = [:]
    private var conflictLabels: [String: NSTextField] = [:]
    private var recordingSlotID: String?
    private var keyMonitor: Any?

    // Capture
    private var overlaySwitch: NSControl!
    private var dismissTimeoutPopup: NSPopUpButton!
    private var historyLimitPopup: NSPopUpButton!
    private var hideDesktopIconsSwitch: NSControl!
    private var includeCursorSwitch: NSControl!
    private var playSoundSwitch: NSControl!
    private var screenFlashSwitch: NSControl!

    // Output
    private var saveFolderLabel: NSTextField!
    private var filenamePatternField: PatternDropField!
    private var filenamePreviewLabel: NSTextField!
    private var saveModePopup: NSPopUpButton!
    private var formatPopup: NSPopUpButton!
    private var jpegQualitySlider: NSSlider!
    private var jpegQualityLabel: NSTextField!

    // Editor & Pin
    private var defaultToolPopup: NSPopUpButton!
    private var strokeWidthPopup: NSPopUpButton!
    private var colorSwatches: [NSButton] = []
    private var swatchRingLayers: [CALayer] = []
    private var swatchFillLayers: [CALayer] = []
    private var backdropPopup: NSPopUpButton!
    private var roundedCornersSwitch: NSControl!
    private var dropShadowSwitch: NSControl!
    private var pinOpacitySlider: NSSlider!
    private var pinOpacityLabel: NSTextField!
    private var pinAlwaysOnTopSwitch: NSControl!
    private var pinScalePopup: NSPopUpButton!

    // OCR & Privacy
    private var ocrAccurateSwitch: NSControl!
    private var ocrLanguagePopup: NSPopUpButton!
    private var ocrBehaviorPopup: NSPopUpButton!
    private var feedbackLabel: NSTextField!

    // Permissions
    private var screenRecStatus: NSTextField!
    private var accessibilityStatus: NSTextField!
    private var maintenanceStatus: NSTextField!
    private var bundlePathLabel: NSTextField!

    private let paletteColors: [(String, NSColor)] = [
        ("red", .systemRed),
        ("orange", .systemOrange),
        ("yellow", .systemYellow),
        ("green", .systemGreen),
        ("blue", .systemBlue),
        ("purple", .systemPurple),
        ("white", .white)
    ]

    init(onShortcutToggle: @escaping (Bool) -> Void) {
        self.onShortcutToggle = onShortcutToggle

        let size = NSSize(width: 820, height: 640)
        super.init(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        title = "SnapFlow Settings"
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        isMovableByWindowBackground = false
        isReleasedWhenClosed = false
        backgroundColor = .clear
        isOpaque = false
        delegate = self

        let mode = Theme.currentAppearanceMode
        rootGlass = Theme.makeGlassView(
            frame: NSRect(origin: .zero, size: size),
            radius: 16,
            material: .underWindowBackground,
            mode: mode
        )
        rootGlass.autoresizingMask = [.width, .height]
        contentView = rootGlass

        buildLayout(in: rootGlass)
        loadPreferences()
        applyGlassTheme(mode)
        selectTab(.general)
        center()

        activationObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: self,
            queue: .main
        ) { [weak self] _ in
            self?.refreshPermissionStatuses()
            self?.syncLaunchAtLoginUI()
        }

        captureSuccessObserver = NotificationCenter.default.addObserver(
            forName: NSNotification.Name("SnapFlowScreenCaptureSucceeded"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshPermissionStatuses()
        }
    }

    deinit {
        if let obs = activationObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        if let obs = captureSuccessObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown,
           let editor = firstResponder as? NSTextView,
           editor.delegate as? NSTextField === filenamePatternField {
            let windowPoint = event.locationInWindow
            let fieldRectInWindow = filenamePatternField.convert(filenamePatternField.bounds, to: nil)
            if !fieldRectInWindow.contains(windowPoint) {
                makeFirstResponder(nil)
                commitFilenamePattern(filenamePatternField.stringValue)
            }
        }
        super.sendEvent(event)
    }

    private func actualSystemIsDark() -> Bool {
        let globalDomain = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)
        if let style = globalDomain?["AppleInterfaceStyle"] as? String {
            return style.localizedCaseInsensitiveContains("dark")
        }
        return false
    }

    private func systemAppearanceLabel() -> String {
        actualSystemIsDark() ? "System (Dark)" : "System (Light)"
    }

    private func refreshAppearancePopupLabels() {
        guard let popup = appearancePopup, popup.numberOfItems >= 3 else { return }
        let selected = popup.indexOfSelectedItem
        popup.item(at: 0)?.title = systemAppearanceLabel()
        popup.item(at: 1)?.title = "Light"
        popup.item(at: 2)?.title = "Dark"
        if selected >= 0 { popup.selectItem(at: selected) }
    }

    private func buildLayout(in root: NSView) {
        let sidebarWidth: CGFloat = 212

        sidebar = Theme.makeGlassView(
            frame: NSRect(x: 0, y: 0, width: sidebarWidth, height: root.bounds.height),
            radius: 0,
            material: .sidebar
        )
        sidebar.autoresizingMask = [.height]
        root.addSubview(sidebar)

        let divider = NSBox()
        divider.boxType = .separator
        divider.frame = NSRect(x: sidebarWidth, y: 0, width: 1, height: root.bounds.height)
        divider.autoresizingMask = [.height]
        root.addSubview(divider)

        let headerIcon = NSImageView(frame: NSRect(x: 18, y: root.bounds.height - 68, width: 32, height: 32))
        headerIcon.image = NSApp.applicationIconImage
        headerIcon.imageScaling = .scaleProportionallyUpOrDown
        sidebar.addSubview(headerIcon)

        let appTitle = NSTextField(labelWithString: "SnapFlow")
        appTitle.font = .systemFont(ofSize: 15, weight: .semibold)
        appTitle.frame = NSRect(x: 56, y: root.bounds.height - 54, width: 140, height: 20)
        sidebar.addSubview(appTitle)

        let versionString = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        let appSub = NSTextField(labelWithString: "Settings · v\(versionString)")
        appSub.font = .systemFont(ofSize: 11)
        appSub.textColor = .secondaryLabelColor
        appSub.frame = NSRect(x: 56, y: root.bounds.height - 70, width: 140, height: 16)
        sidebar.addSubview(appSub)

        var y = root.bounds.height - 118
        for tab in Tab.allCases {
            let btn = makeNavButton(for: tab, frame: NSRect(x: 12, y: y, width: sidebarWidth - 24, height: 34))
            sidebar.addSubview(btn)
            navButtons[tab] = btn
            y -= 38
        }

        contentContainer.frame = NSRect(
            x: sidebarWidth + 1,
            y: 0,
            width: root.bounds.width - sidebarWidth - 1,
            height: root.bounds.height
        )
        contentContainer.autoresizingMask = [.width, .height]
        root.addSubview(contentContainer)

        buildGeneralPane()
        buildShortcutsPane()
        buildCapturePane()
        buildOutputPane()
        buildEditorPinPane()
        buildOCRPrivacyPane()
        buildPermissionsPane()
        buildAboutPane()
    }

    private func applyGlassTheme(_ mode: AppearanceMode) {
        Theme.applyAppearanceMode(mode, to: self)
        let glassViews: [NSVisualEffectView?] = [rootGlass, sidebar] + cards
        for g in glassViews {
            guard let g = g else { continue }
            let forced: NSAppearance? = (mode == .dark) ? NSAppearance(named: .darkAqua) : NSAppearance(named: .aqua)
            g.appearance = forced
            g.layer?.backgroundColor = Theme.glassTintColor(for: mode).cgColor
            g.layer?.borderColor = Theme.cardBorderColor(for: mode).cgColor
        }
        refreshAppearancePopupLabels()
        let selectedColor = UserDefaults.standard.string(forKey: "defaultAnnotationColor") ?? "red"
        highlightSwatch(named: selectedColor)
        selectTab(activeTab)
    }

    private func makeNavButton(for tab: Tab, frame: NSRect) -> NSButton {
        let btn = NSButton(frame: frame)
        btn.cell = NavButtonCell()
        btn.bezelStyle = .inline
        btn.isBordered = false
        btn.alignment = .left
        btn.tag = tab.rawValue
        btn.target = self
        btn.action = #selector(navClicked(_:))
        btn.wantsLayer = true
        btn.layer?.cornerRadius = 8
        btn.layer?.masksToBounds = true

        let cfg = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        btn.image = NSImage(systemSymbolName: tab.symbol, accessibilityDescription: tab.title)?
            .withSymbolConfiguration(cfg)
        btn.imagePosition = .imageLeading
        btn.imageScaling = .scaleNone
        btn.title = "  \(tab.title)"
        btn.font = .systemFont(ofSize: 13, weight: .medium)
        return btn
    }

    @objc private func navClicked(_ sender: NSButton) {
        commitFilenamePatternIfEditing()
        stopRecordingShortcut()
        guard let tab = Tab(rawValue: sender.tag) else { return }
        selectTab(tab)
    }

    private func selectTab(_ tab: Tab) {
        activeTab = tab
        for (t, btn) in navButtons {
            let selected = (t == tab)
            btn.layer?.backgroundColor = selected
                ? NSColor.controlAccentColor.withAlphaComponent(0.18).cgColor
                : NSColor.clear.cgColor
            btn.contentTintColor = selected ? .controlAccentColor : .labelColor
        }
        for (t, pane) in panes {
            pane.isHidden = (t != tab)
        }
        if tab == .permissions {
            refreshPermissionStatuses()
        } else if tab == .general {
            syncLaunchAtLoginUI()
        }
    }

    private func makeHeader(title: String, subtitle: String, width: CGFloat) -> NSView {
        let box = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 56))
        let t = NSTextField(labelWithString: title)
        t.font = .systemFont(ofSize: 22, weight: .semibold)
        t.frame = NSRect(x: 0, y: 28, width: width, height: 28)
        box.addSubview(t)

        let s = NSTextField(labelWithString: subtitle)
        s.font = .systemFont(ofSize: 12.5)
        s.textColor = .secondaryLabelColor
        s.frame = NSRect(x: 0, y: 4, width: width, height: 18)
        box.addSubview(s)
        return box
    }

    private func makeCard(frame: NSRect) -> NSVisualEffectView {
        let card = Theme.makeGlassView(frame: frame, radius: 12, material: .sheet)
        card.wantsLayer = true
        card.layer?.borderWidth = 1
        card.layer?.borderColor = Theme.cardBorderColor().cgColor
        cards.append(card)
        return card
    }

    private func makeSectionLabel(_ text: String, frame: NSRect) -> NSTextField {
        let lbl = NSTextField(labelWithString: text.uppercased())
        lbl.font = .systemFont(ofSize: 11, weight: .semibold)
        lbl.textColor = .secondaryLabelColor
        lbl.frame = frame
        return lbl
    }

    private func addSeparator(in view: NSView, y: CGFloat) {
        let sep = NSBox()
        sep.boxType = .separator
        sep.frame = NSRect(x: cardHorizontalInset, y: y, width: view.bounds.width - (cardHorizontalInset * 2), height: 1)
        view.addSubview(sep)
    }

    private func makeSwitch(action: Selector) -> NSControl {
        if #available(macOS 10.15, *) {
            let sw = NSSwitch()
            sw.target = self
            sw.action = action
            sw.sizeToFit()
            return sw
        } else {
            let cb = NSButton(checkboxWithTitle: "", target: self, action: action)
            cb.sizeToFit()
            return cb
        }
    }

    private func placeSwitch(_ control: NSControl, in card: NSView, centerY: CGFloat, trailingInset: CGFloat? = nil) {
        let inset = trailingInset ?? switchRightInset
        control.sizeToFit()
        let size = control.fittingSize.width > 0 ? control.fittingSize : control.frame.size
        let x = max(cardHorizontalInset, card.bounds.width - inset - size.width)
        let y = centerY - (size.height / 2.0)
        control.frame = NSRect(origin: NSPoint(x: x, y: y), size: size)
        card.addSubview(control)
    }

    private func isSwitchOn(_ control: NSControl) -> Bool {
        if #available(macOS 10.15, *), let sw = control as? NSSwitch {
            return sw.state == .on
        }
        return (control as? NSButton)?.state == .on
    }

    private func setSwitch(_ control: NSControl, on: Bool) {
        if #available(macOS 10.15, *), let sw = control as? NSSwitch {
            sw.state = on ? .on : .off
        } else if let cb = control as? NSButton {
            cb.state = on ? .on : .off
        }
    }

    // MARK: - LaunchAgent Fallback

    private var loginAgentBundleID: String {
        Bundle.main.bundleIdentifier ?? "com.snapflow.app"
    }

    private var loginAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(loginAgentBundleID).login.plist")
    }

    private func isLoginAgentInstalled() -> Bool {
        FileManager.default.fileExists(atPath: loginAgentURL.path)
    }

    @discardableResult
    private func setLoginAgentEnabled(_ enabled: Bool) -> Error? {
        let fm = FileManager.default
        let url = loginAgentURL

        if !enabled {
            let unload = Process()
            unload.executableURL = URL(fileURLWithPath: "/bin/launchctl")
            unload.arguments = ["unload", url.path]
            try? unload.run()
            unload.waitUntilExit()
            try? fm.removeItem(at: url)
            return nil
        }

        guard let execPath = Bundle.main.executablePath else {
            return NSError(domain: "SnapFlow", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing executable path."])
        }

        do {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let plist: [String: Any] = [
                "Label": "\(loginAgentBundleID).login",
                "ProgramArguments": [execPath],
                "RunAtLoad": true
            ]
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try data.write(to: url, options: .atomic)

            let load = Process()
            load.executableURL = URL(fileURLWithPath: "/bin/launchctl")
            load.arguments = ["load", "-w", url.path]
            try load.run()
            load.waitUntilExit()
            return nil
        } catch {
            return error
        }
    }

    private func syncLaunchAtLoginUI() {
        if #available(macOS 13.0, *) {
            let status = SMAppService.mainApp.status
            let agentActive = isLoginAgentInstalled()
            setSwitch(launchAtLoginSwitch, on: status == .enabled || agentActive)
            if status == .requiresApproval {
                launchAtLoginStatus.stringValue = "Requires approval in System Settings > Login Items."
                openLoginItemsButton.isHidden = false
            } else if agentActive {
                launchAtLoginStatus.stringValue = "Enabled via user LaunchAgent (local build fallback)."
                openLoginItemsButton.isHidden = true
            } else {
                launchAtLoginStatus.stringValue = ""
                openLoginItemsButton.isHidden = true
            }
        } else {
            let agentActive = isLoginAgentInstalled() || UserDefaults.standard.bool(forKey: "launchAtLogin")
            setSwitch(launchAtLoginSwitch, on: agentActive)
            launchAtLoginStatus.stringValue = agentActive ? "Enabled via user LaunchAgent." : ""
            openLoginItemsButton.isHidden = true
        }
    }

    @objc private func openLoginItemsSettings() {
        if #available(macOS 13.0, *) {
            SMAppService.openSystemSettingsLoginItems()
        } else if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - General

    private func buildGeneralPane() {
        let w = contentContainer.bounds.width
        let h = contentContainer.bounds.height
        let pane = NSView(frame: NSRect(x: 0, y: 0, width: w, height: h))

        let header = makeHeader(title: "General", subtitle: "Appearance, Dock visibility, startup, and clipboard defaults.", width: w - 64)
        header.frame.origin = NSPoint(x: 32, y: h - 84)
        pane.addSubview(header)

        let card = makeCard(frame: NSRect(x: 32, y: h - 418, width: w - 64, height: 318))
        pane.addSubview(card)

        let appTitle = NSTextField(labelWithString: "Appearance")
        appTitle.font = .systemFont(ofSize: 13.5, weight: .medium)
        appTitle.frame = NSRect(x: 18, y: 278, width: 160, height: 20)
        card.addSubview(appTitle)

        let appSub = NSTextField(wrappingLabelWithString: "Forces light or dark glass regardless of backdrop.")
        appSub.font = .systemFont(ofSize: 11.5)
        appSub.textColor = .secondaryLabelColor
        appSub.frame = NSRect(x: 18, y: 250, width: card.bounds.width - 236, height: 26)
        card.addSubview(appSub)

        appearancePopup = NSPopUpButton(frame: NSRect(x: card.bounds.width - 204, y: 266, width: 178, height: 28), pullsDown: false)
        appearancePopup.addItems(withTitles: [systemAppearanceLabel(), "Light", "Dark"])
        appearancePopup.target = self
        appearancePopup.action = #selector(appearanceChanged(_:))
        card.addSubview(appearancePopup)

        addSeparator(in: card, y: 232)

        let dockTitle = NSTextField(labelWithString: "Dock Icon Visibility")
        dockTitle.font = .systemFont(ofSize: 13.5, weight: .medium)
        dockTitle.frame = NSRect(x: 18, y: 196, width: 200, height: 20)
        card.addSubview(dockTitle)

        let dockSub = NSTextField(wrappingLabelWithString: "Keeps Settings open when toggling visibility.")
        dockSub.font = .systemFont(ofSize: 11.5)
        dockSub.textColor = .secondaryLabelColor
        dockSub.frame = NSRect(x: 18, y: 170, width: card.bounds.width - 258, height: 24)
        card.addSubview(dockSub)

        dockBehaviorPopup = NSPopUpButton(frame: NSRect(x: card.bounds.width - 232, y: 186, width: 206, height: 28), pullsDown: false)
        dockBehaviorPopup.addItems(withTitles: ["Only While Settings Open", "Menu Bar Only"])
        dockBehaviorPopup.target = self
        dockBehaviorPopup.action = #selector(dockBehaviorChanged(_:))
        card.addSubview(dockBehaviorPopup)

        addSeparator(in: card, y: 152)

        let loginTitle = NSTextField(labelWithString: "Launch at Login")
        loginTitle.font = .systemFont(ofSize: 13.5, weight: .medium)
        loginTitle.frame = NSRect(x: 18, y: 114, width: 220, height: 20)
        card.addSubview(loginTitle)

        launchAtLoginStatus = NSTextField(labelWithString: "")
        launchAtLoginStatus.font = .systemFont(ofSize: 11)
        launchAtLoginStatus.textColor = .secondaryLabelColor
        launchAtLoginStatus.lineBreakMode = .byTruncatingMiddle
        launchAtLoginStatus.frame = NSRect(x: 18, y: 94, width: card.bounds.width - 220, height: 15)
        card.addSubview(launchAtLoginStatus)

        openLoginItemsButton = NSButton(title: "Open Login Items…", target: self, action: #selector(openLoginItemsSettings))
        openLoginItemsButton.bezelStyle = .rounded
        openLoginItemsButton.font = .systemFont(ofSize: 11)
        openLoginItemsButton.frame = NSRect(x: card.bounds.width - 178, y: 88, width: 132, height: 22)
        openLoginItemsButton.isHidden = true
        card.addSubview(openLoginItemsButton)

        launchAtLoginSwitch = makeSwitch(action: #selector(launchAtLoginChanged))
        placeSwitch(launchAtLoginSwitch, in: card, centerY: 116)

        addSeparator(in: card, y: 74)

        let copyTitle = NSTextField(labelWithString: "Copy Captures to Clipboard")
        copyTitle.font = .systemFont(ofSize: 13.5, weight: .medium)
        copyTitle.frame = NSRect(x: 18, y: 28, width: 280, height: 20)
        card.addSubview(copyTitle)

        autoCopySwitch = makeSwitch(action: #selector(saveAllPreferences))
        placeSwitch(autoCopySwitch, in: card, centerY: 38)

        contentContainer.addSubview(pane)
        panes[.general] = pane
    }

    // MARK: - Shortcuts

    private func buildShortcutsPane() {
        let w = contentContainer.bounds.width
        let h = contentContainer.bounds.height
        let pane = NSView(frame: NSRect(x: 0, y: 0, width: w, height: h))

        let header = makeHeader(title: "Shortcuts", subtitle: "Click any keycap to record a custom global hotkey. Press Esc to cancel.", width: w - 64)
        header.frame.origin = NSPoint(x: 32, y: h - 84)
        pane.addSubview(header)

        let toggleCard = makeCard(frame: NSRect(x: 32, y: h - 160, width: w - 64, height: 62))
        pane.addSubview(toggleCard)

        let toggleLbl = NSTextField(labelWithString: "Take over default macOS screenshot shortcuts (⌘⇧3 / ⌘⇧4)")
        toggleLbl.font = .systemFont(ofSize: 13.5, weight: .medium)
        toggleLbl.frame = NSRect(x: 18, y: 21, width: toggleCard.bounds.width - 108, height: 20)
        toggleCard.addSubview(toggleLbl)

        shortcutSwitch = makeSwitch(action: #selector(shortcutSwitchChanged))
        placeSwitch(shortcutSwitch, in: toggleCard, centerY: toggleCard.bounds.height / 2.0)

        let mapHeight: CGFloat = 336
        let mapCard = makeCard(frame: NSRect(x: 32, y: h - 180 - mapHeight, width: w - 64, height: mapHeight))
        pane.addSubview(mapCard)

        var y = mapHeight - 38
        for (idx, slot) in shortcutSlots.enumerated() {
            let lbl = NSTextField(labelWithString: slot.title)
            lbl.font = .systemFont(ofSize: 13)
            lbl.frame = NSRect(x: 18, y: y + 3, width: 230, height: 18)
            mapCard.addSubview(lbl)

            let conflict = NSTextField(labelWithString: "")
            conflict.font = .systemFont(ofSize: 11, weight: .medium)
            conflict.textColor = .systemOrange
            conflict.alignment = .right
            conflict.frame = NSRect(x: mapCard.bounds.width - 263, y: y + 4, width: 142, height: 15)
            mapCard.addSubview(conflict)
            conflictLabels[slot.id] = conflict

            let btn = NSButton(title: slot.defaultDisplay, target: self, action: #selector(recordShortcutClicked(_:)))
            btn.identifier = NSUserInterfaceItemIdentifier(slot.id)
            btn.bezelStyle = .rounded
            btn.font = .monospacedSystemFont(ofSize: 12, weight: .semibold)
            btn.frame = NSRect(x: mapCard.bounds.width - 114, y: y - 1, width: 96, height: 24)
            mapCard.addSubview(btn)
            shortcutButtons[slot.id] = btn

            if idx < shortcutSlots.count - 1 {
                addSeparator(in: mapCard, y: y - 11)
            }
            y -= 46.5
        }

        let resetBtn = NSButton(title: "Reset to Defaults", target: self, action: #selector(resetShortcutsToDefaults))
        resetBtn.bezelStyle = .rounded
        resetBtn.frame = NSRect(x: 32, y: 26, width: 140, height: 28)
        pane.addSubview(resetBtn)

        let sysBtn = NSButton(title: "Open System Screenshot Shortcuts…", target: self, action: #selector(openSystemShortcuts))
        sysBtn.bezelStyle = .rounded
        sysBtn.frame = NSRect(x: w - 32 - 254, y: 26, width: 254, height: 28)
        pane.addSubview(sysBtn)

        contentContainer.addSubview(pane)
        panes[.shortcuts] = pane
    }

    @objc private func recordShortcutClicked(_ sender: NSButton) {
        guard let slotID = sender.identifier?.rawValue else { return }
        if recordingSlotID == slotID {
            stopRecordingShortcut()
            return
        }
        stopRecordingShortcut()
        recordingSlotID = slotID
        sender.title = "Press keys…"

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self, let id = self.recordingSlotID else { return event }
            if event.keyCode == 53 {
                self.stopRecordingShortcut()
                return nil
            }
            let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
            guard !mods.isEmpty else { return nil }

            let display = self.formatShortcut(event: event, modifiers: mods)
            let ud = UserDefaults.standard
            ud.set(display, forKey: "\(id)_display")
            ud.set(Int(event.keyCode), forKey: "\(id)_keyCode")
            ud.set(Int(mods.rawValue), forKey: "\(id)_mods")

            self.stopRecordingShortcut()
            self.refreshShortcutDisplay()
            self.onShortcutToggle(self.isSwitchOn(self.shortcutSwitch))
            return nil
        }
    }

    private func stopRecordingShortcut() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
        recordingSlotID = nil
        refreshShortcutDisplay()
    }

    private func formatShortcut(event: NSEvent, modifiers: NSEvent.ModifierFlags) -> String {
        var parts = ""
        if modifiers.contains(.control) { parts += "⌃" }
        if modifiers.contains(.option) { parts += "⌥" }
        if modifiers.contains(.shift) { parts += "⇧" }
        if modifiers.contains(.command) { parts += "⌘" }
        let chars = (event.charactersIgnoringModifiers ?? "").uppercased()
        return parts + chars
    }

    private func refreshShortcutDisplay() {
        let ud = UserDefaults.standard
        let hijackOn = isSwitchOn(shortcutSwitch)
        for slot in shortcutSlots {
            let display = ud.string(forKey: "\(slot.id)_display") ?? slot.defaultDisplay
            shortcutButtons[slot.id]?.title = display
            let isSystemConflict = (display == "⌘⇧3" || display == "⌘⇧4")
            conflictLabels[slot.id]?.stringValue = (isSystemConflict && hijackOn) ? "⚠︎ Override active" : ""
        }
    }

    @objc private func resetShortcutsToDefaults() {
        let ud = UserDefaults.standard
        for slot in shortcutSlots {
            ud.removeObject(forKey: "\(slot.id)_display")
            ud.removeObject(forKey: "\(slot.id)_keyCode")
            ud.removeObject(forKey: "\(slot.id)_mods")
        }
        refreshShortcutDisplay()
        onShortcutToggle(isSwitchOn(shortcutSwitch))
    }

    // MARK: - Capture

    private func buildCapturePane() {
        let w = contentContainer.bounds.width
        let h = contentContainer.bounds.height
        let pane = NSView(frame: NSRect(x: 0, y: 0, width: w, height: h))

        let header = makeHeader(title: "Capture", subtitle: "Quick Access overlay timing, history limit, and capture polish.", width: w - 64)
        header.frame.origin = NSPoint(x: 32, y: h - 84)
        pane.addSubview(header)

        let topCard = makeCard(frame: NSRect(x: 32, y: h - 278, width: w - 64, height: 178))
        pane.addSubview(topCard)

        let ovTitle = NSTextField(labelWithString: "Show Quick Access Overlay After Capture")
        ovTitle.font = .systemFont(ofSize: 13.5, weight: .medium)
        ovTitle.frame = NSRect(x: 18, y: 136, width: 320, height: 20)
        topCard.addSubview(ovTitle)
        overlaySwitch = makeSwitch(action: #selector(saveAllPreferences))
        placeSwitch(overlaySwitch, in: topCard, centerY: 146)

        addSeparator(in: topCard, y: 116)

        let timeTitle = NSTextField(labelWithString: "Overlay Auto-Dismiss Timeout")
        timeTitle.font = .systemFont(ofSize: 13.5, weight: .medium)
        timeTitle.frame = NSRect(x: 18, y: 78, width: 240, height: 20)
        topCard.addSubview(timeTitle)
        dismissTimeoutPopup = NSPopUpButton(frame: NSRect(x: topCard.bounds.width - 158, y: 74, width: 132, height: 26), pullsDown: false)
        dismissTimeoutPopup.addItems(withTitles: ["5 sec", "10 sec", "30 sec", "45 sec", "1 min", "Never"])
        dismissTimeoutPopup.target = self
        dismissTimeoutPopup.action = #selector(saveAllPreferences)
        topCard.addSubview(dismissTimeoutPopup)

        addSeparator(in: topCard, y: 58)

        let histTitle = NSTextField(labelWithString: "Session History Limit")
        histTitle.font = .systemFont(ofSize: 13.5, weight: .medium)
        histTitle.frame = NSRect(x: 18, y: 20, width: 200, height: 20)
        topCard.addSubview(histTitle)
        historyLimitPopup = NSPopUpButton(frame: NSRect(x: topCard.bounds.width - 158, y: 16, width: 132, height: 26), pullsDown: false)
        historyLimitPopup.addItems(withTitles: ["10 items", "20 items", "50 items"])
        historyLimitPopup.target = self
        historyLimitPopup.action = #selector(saveAllPreferences)
        topCard.addSubview(historyLimitPopup)

        pane.addSubview(makeSectionLabel("Capture Polish", frame: NSRect(x: 36, y: h - 310, width: 200, height: 16)))

        let polishCard = makeCard(frame: NSRect(x: 32, y: h - 574, width: w - 64, height: 254))
        pane.addSubview(polishCard)

        hideDesktopIconsSwitch = addPolishRow("Hide desktop icons during capture", centerY: 214, in: polishCard)
        addSeparator(in: polishCard, y: 184)
        includeCursorSwitch = addPolishRow("Include mouse cursor in screenshot", centerY: 154, in: polishCard)
        addSeparator(in: polishCard, y: 124)
        playSoundSwitch = addPolishRow("Play default macOS screenshot sound", centerY: 94, in: polishCard)
        addSeparator(in: polishCard, y: 64)
        screenFlashSwitch = addPolishRow("Show subtle screen flash effect", centerY: 34, in: polishCard)

        contentContainer.addSubview(pane)
        panes[.capture] = pane
    }

    private func addPolishRow(_ title: String, centerY: CGFloat, in card: NSView) -> NSControl {
        let lbl = NSTextField(labelWithString: title)
        lbl.font = .systemFont(ofSize: 13.5, weight: .medium)
        lbl.frame = NSRect(x: 18, y: centerY - 10, width: 340, height: 20)
        card.addSubview(lbl)

        let sw = makeSwitch(action: #selector(saveAllPreferences))
        placeSwitch(sw, in: card, centerY: centerY)
        return sw
    }

    // MARK: - Output

    private func buildOutputPane() {
        let w = contentContainer.bounds.width
        let h = contentContainer.bounds.height
        let pane = NSView(frame: NSRect(x: 0, y: 0, width: w, height: h))

        let header = makeHeader(title: "Output", subtitle: "Default save folder, draggable filename pills, and image format.", width: w - 64)
        header.frame.origin = NSPoint(x: 32, y: h - 84)
        pane.addSubview(header)

        let card = makeCard(frame: NSRect(x: 32, y: h - 424, width: w - 64, height: 324))
        pane.addSubview(card)

        let dirLbl = NSTextField(labelWithString: "Default Save Folder")
        dirLbl.font = .systemFont(ofSize: 13.5, weight: .medium)
        dirLbl.frame = NSRect(x: 18, y: 282, width: 180, height: 20)
        card.addSubview(dirLbl)

        saveFolderLabel = NSTextField(labelWithString: "~/Desktop")
        saveFolderLabel.font = .systemFont(ofSize: 11.5)
        saveFolderLabel.textColor = .secondaryLabelColor
        saveFolderLabel.lineBreakMode = .byTruncatingMiddle
        saveFolderLabel.frame = NSRect(x: 18, y: 262, width: card.bounds.width - 144, height: 16)
        card.addSubview(saveFolderLabel)

        let chooseBtn = NSButton(title: "Choose…", target: self, action: #selector(chooseSaveFolder))
        chooseBtn.bezelStyle = .rounded
        chooseBtn.frame = NSRect(x: card.bounds.width - 114, y: 272, width: 88, height: 26)
        card.addSubview(chooseBtn)

        addSeparator(in: card, y: 248)

        let patLbl = NSTextField(labelWithString: "Filename Pattern")
        patLbl.font = .systemFont(ofSize: 13.5, weight: .medium)
        patLbl.frame = NSRect(x: 18, y: 206, width: 150, height: 20)
        card.addSubview(patLbl)

        filenamePatternField = PatternDropField(frame: NSRect(x: card.bounds.width - 286, y: 203, width: 260, height: 24))
        filenamePatternField.font = .systemFont(ofSize: 12.5)
        filenamePatternField.delegate = self
        filenamePatternField.wantsLayer = true
        filenamePatternField.layer?.cornerRadius = 6
        filenamePatternField.layer?.borderWidth = 1.0
        filenamePatternField.layer?.borderColor = NSColor.separatorColor.cgColor
        filenamePatternField.onLivePreview = { [weak self] text in
            self?.updateFilenamePreview(using: text)
        }
        filenamePatternField.onCommitPattern = { [weak self] text in
            self?.commitFilenamePattern(text)
        }
        card.addSubview(filenamePatternField)

        let pills: [(String, String)] = [
            ("Date", "{date}"),
            ("Time", "{time}"),
            ("App Name", "{app}")
        ]
        var pillX: CGFloat = 18
        for (title, token) in pills {
            let pill = DraggablePillButton(title: "+ \(title)", token: token, target: self, action: #selector(pillClicked(_:)))
            pill.sizeToFit()
            let pw = pill.fittingSize.width + 14
            pill.frame = NSRect(x: pillX, y: 172, width: pw, height: 22)
            card.addSubview(pill)
            pillX += pw + 8
        }

        filenamePreviewLabel = NSTextField(labelWithString: "")
        filenamePreviewLabel.font = .systemFont(ofSize: 11)
        filenamePreviewLabel.textColor = .tertiaryLabelColor
        filenamePreviewLabel.lineBreakMode = .byTruncatingMiddle
        filenamePreviewLabel.frame = NSRect(x: 18, y: 146, width: card.bounds.width - 36, height: 18)
        card.addSubview(filenamePreviewLabel)

        addSeparator(in: card, y: 126)

        let modeLbl = NSTextField(labelWithString: "After Capture")
        modeLbl.font = .systemFont(ofSize: 13.5, weight: .medium)
        modeLbl.frame = NSRect(x: 18, y: 86, width: 160, height: 20)
        card.addSubview(modeLbl)

        saveModePopup = NSPopUpButton(frame: NSRect(x: card.bounds.width - 236, y: 82, width: 210, height: 26), pullsDown: false)
        saveModePopup.addItems(withTitles: ["Clipboard Only", "Save to Disk", "Both Clipboard & Disk"])
        saveModePopup.target = self
        saveModePopup.action = #selector(saveAllPreferences)
        card.addSubview(saveModePopup)

        addSeparator(in: card, y: 66)

        let fmtLbl = NSTextField(labelWithString: "Image Format")
        fmtLbl.font = .systemFont(ofSize: 13.5, weight: .medium)
        fmtLbl.frame = NSRect(x: 18, y: 26, width: 120, height: 20)
        card.addSubview(fmtLbl)

        formatPopup = NSPopUpButton(frame: NSRect(x: 140, y: 22, width: 106, height: 26), pullsDown: false)
        formatPopup.addItems(withTitles: ["PNG", "JPEG", "HEIC"])
        formatPopup.target = self
        formatPopup.action = #selector(formatChanged)
        card.addSubview(formatPopup)

        jpegQualitySlider = NSSlider(value: 0.9, minValue: 0.3, maxValue: 1.0, target: self, action: #selector(jpegQualityChanged))
        jpegQualitySlider.frame = NSRect(x: card.bounds.width - 204, y: 26, width: 126, height: 20)
        card.addSubview(jpegQualitySlider)

        jpegQualityLabel = NSTextField(labelWithString: "90%")
        jpegQualityLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        jpegQualityLabel.alignment = .right
        jpegQualityLabel.frame = NSRect(x: card.bounds.width - 70, y: 28, width: 44, height: 16)
        card.addSubview(jpegQualityLabel)

        contentContainer.addSubview(pane)
        panes[.output] = pane
    }

    @objc private func pillClicked(_ sender: DraggablePillButton) {
        let current = filenamePatternField.stringValue
        let sep = (current.isEmpty || current.hasSuffix(" ")) ? "" : " "
        let updated = current + sep + sender.tokenValue
        filenamePatternField.stringValue = updated
        updateFilenamePreview(using: updated)
        commitFilenamePattern(updated)
    }

    func controlTextDidChange(_ obj: Notification) {
        guard obj.object as? NSTextField === filenamePatternField else { return }
        updateFilenamePreview(using: filenamePatternField.stringValue)
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard obj.object as? NSTextField === filenamePatternField else { return }
        commitFilenamePattern(filenamePatternField.stringValue)
    }

    private func commitFilenamePatternIfEditing() {
        if firstResponder === filenamePatternField.currentEditor() {
            makeFirstResponder(nil)
            commitFilenamePattern(filenamePatternField.stringValue)
        }
    }

    private func commitFilenamePattern(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = trimmed.isEmpty ? Self.defaultFilenamePattern : trimmed
        filenamePatternField.stringValue = pattern
        UserDefaults.standard.set(pattern, forKey: "filenamePattern")
        updateFilenamePreview(using: pattern)
    }

    private func resolvedAppName() -> String {
        if let display = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String, !display.isEmpty {
            return display
        }
        return "SnapFlow"
    }

    private func updateFilenamePreview(using raw: String? = nil) {
        let source = (raw ?? filenamePatternField.stringValue).trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = source.isEmpty ? Self.defaultFilenamePattern : source

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let dateStr = formatter.string(from: Date())
        formatter.dateFormat = "HH.mm.ss"
        let timeStr = formatter.string(from: Date())

        let ext: String
        switch formatPopup.indexOfSelectedItem {
        case 1: ext = "jpg"
        case 2: ext = "heic"
        default: ext = "png"
        }

        let rendered = pattern
            .replacingOccurrences(of: "{app}", with: resolvedAppName())
            .replacingOccurrences(of: "{date}", with: dateStr)
            .replacingOccurrences(of: "{time}", with: timeStr)

        filenamePreviewLabel.stringValue = "Preview: \(rendered).\(ext) (2) if exists"
    }

    @objc private func chooseSaveFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Select"
        if panel.runModal() == .OK, let url = panel.url {
            let path = url.path
            UserDefaults.standard.set(path, forKey: "saveFolderPath")
            saveFolderLabel.stringValue = path
        }
    }

    @objc private func formatChanged() {
        let isJPEG = (formatPopup.indexOfSelectedItem == 1)
        jpegQualitySlider.isHidden = !isJPEG
        jpegQualityLabel.isHidden = !isJPEG
        jpegQualitySlider.isEnabled = isJPEG
        updateFilenamePreview()
        saveAllPreferences()
    }

    @objc private func jpegQualityChanged() {
        jpegQualityLabel.stringValue = "\(Int(jpegQualitySlider.doubleValue * 100))%"
        saveAllPreferences()
    }

    // MARK: - Editor & Pin

    private func buildEditorPinPane() {
        let w = contentContainer.bounds.width
        let h = contentContainer.bounds.height
        let pane = NSView(frame: NSRect(x: 0, y: 0, width: w, height: h))

        let header = makeHeader(title: "Editor & Pin", subtitle: "Annotation defaults, Liquid Glass backdrop, and floating pin behavior.", width: w - 64)
        header.frame.origin = NSPoint(x: 32, y: h - 84)
        pane.addSubview(header)

        let editorCard = makeCard(frame: NSRect(x: 32, y: h - 356, width: w - 64, height: 256))
        pane.addSubview(editorCard)

        let toolLbl = NSTextField(labelWithString: "Starting Tool")
        toolLbl.font = .systemFont(ofSize: 13.5, weight: .medium)
        toolLbl.frame = NSRect(x: 18, y: 214, width: 120, height: 20)
        editorCard.addSubview(toolLbl)

        defaultToolPopup = NSPopUpButton(frame: NSRect(x: 142, y: 210, width: 144, height: 26), pullsDown: false)
        defaultToolPopup.addItems(withTitles: ["Arrow", "Rectangle", "Blur / Redact", "Text"])
        defaultToolPopup.target = self
        defaultToolPopup.action = #selector(saveAllPreferences)
        editorCard.addSubview(defaultToolPopup)

        strokeWidthPopup = NSPopUpButton(frame: NSRect(x: editorCard.bounds.width - 158, y: 210, width: 132, height: 26), pullsDown: false)
        strokeWidthPopup.addItems(withTitles: ["Thin (2px)", "Medium (4px)", "Bold (6px)"])
        strokeWidthPopup.target = self
        strokeWidthPopup.action = #selector(saveAllPreferences)
        editorCard.addSubview(strokeWidthPopup)

        addSeparator(in: editorCard, y: 194)

        let colorLbl = NSTextField(labelWithString: "Default Accent Color")
        colorLbl.font = .systemFont(ofSize: 13.5, weight: .medium)
        colorLbl.frame = NSRect(x: 18, y: 152, width: 170, height: 20)
        editorCard.addSubview(colorLbl)

        swatchRingLayers.removeAll()
        swatchFillLayers.removeAll()
        colorSwatches.removeAll()

        let swatchSize: CGFloat = 28
        let swatchGap: CGFloat = 8
        let swatchTotal = CGFloat(paletteColors.count) * swatchSize + CGFloat(paletteColors.count - 1) * swatchGap
        var sx = editorCard.bounds.width - swatchTotal - switchRightInset
        for (i, item) in paletteColors.enumerated() {
            let btn = NSButton(title: "", target: self, action: #selector(colorSwatchClicked(_:)))
            btn.frame = NSRect(x: sx, y: 148, width: swatchSize, height: swatchSize)
            btn.isBordered = false
            btn.wantsLayer = true
            btn.layer?.backgroundColor = NSColor.clear.cgColor
            btn.tag = i
            btn.toolTip = item.0.capitalized

            let ringLayer = CALayer()
            ringLayer.frame = NSRect(x: 0, y: 0, width: swatchSize, height: swatchSize)
            ringLayer.cornerRadius = swatchSize / 2
            ringLayer.borderWidth = 0
            btn.layer?.addSublayer(ringLayer)
            swatchRingLayers.append(ringLayer)

            let fillInset: CGFloat = 5
            let fillSize = swatchSize - (fillInset * 2)
            let fillLayer = CALayer()
            fillLayer.frame = NSRect(x: fillInset, y: fillInset, width: fillSize, height: fillSize)
            fillLayer.cornerRadius = fillSize / 2
            fillLayer.backgroundColor = item.1.cgColor
            fillLayer.borderWidth = 1
            fillLayer.borderColor = NSColor.black.withAlphaComponent(0.18).cgColor
            btn.layer?.addSublayer(fillLayer)
            swatchFillLayers.append(fillLayer)

            editorCard.addSubview(btn)
            colorSwatches.append(btn)
            sx += swatchSize + swatchGap
        }

        addSeparator(in: editorCard, y: 130)

        let bgLbl = NSTextField(labelWithString: "Backdrop")
        bgLbl.font = .systemFont(ofSize: 13.5, weight: .medium)
        bgLbl.frame = NSRect(x: 18, y: 88, width: 100, height: 20)
        editorCard.addSubview(bgLbl)

        backdropPopup = NSPopUpButton(frame: NSRect(x: editorCard.bounds.width - 226, y: 84, width: 200, height: 26), pullsDown: false)
        backdropPopup.addItems(withTitles: ["None", "Light Glass", "Dark Glass", "Ocean Gradient", "Sunset Gradient"])
        backdropPopup.target = self
        backdropPopup.action = #selector(saveAllPreferences)
        editorCard.addSubview(backdropPopup)

        addSeparator(in: editorCard, y: 66)

        let dsLbl = NSTextField(labelWithString: "Drop Shadow")
        dsLbl.font = .systemFont(ofSize: 13)
        dsLbl.frame = NSRect(x: 18, y: 24, width: 104, height: 20)
        editorCard.addSubview(dsLbl)
        dropShadowSwitch = makeSwitch(action: #selector(saveAllPreferences))
        dropShadowSwitch.sizeToFit()
        dropShadowSwitch.frame.origin = NSPoint(x: 128, y: 34 - (dropShadowSwitch.bounds.height / 2.0))
        editorCard.addSubview(dropShadowSwitch)

        let rcLbl = NSTextField(labelWithString: "Rounded Corners")
        rcLbl.font = .systemFont(ofSize: 13)
        rcLbl.frame = NSRect(x: editorCard.bounds.width - 216, y: 24, width: 124, height: 20)
        editorCard.addSubview(rcLbl)
        roundedCornersSwitch = makeSwitch(action: #selector(saveAllPreferences))
        placeSwitch(roundedCornersSwitch, in: editorCard, centerY: 34)

        pane.addSubview(makeSectionLabel("Pin Window Defaults", frame: NSRect(x: 36, y: h - 392, width: 220, height: 16)))

        let pinCard = makeCard(frame: NSRect(x: 32, y: h - 580, width: w - 64, height: 178))
        pane.addSubview(pinCard)

        let opLbl = NSTextField(labelWithString: "Starting Opacity")
        opLbl.font = .systemFont(ofSize: 13.5, weight: .medium)
        opLbl.frame = NSRect(x: 18, y: 136, width: 140, height: 20)
        pinCard.addSubview(opLbl)

        pinOpacitySlider = NSSlider(value: 1.0, minValue: 0.4, maxValue: 1.0, target: self, action: #selector(pinOpacityChanged))
        pinOpacitySlider.frame = NSRect(x: pinCard.bounds.width - 204, y: 136, width: 126, height: 20)
        pinCard.addSubview(pinOpacitySlider)

        pinOpacityLabel = NSTextField(labelWithString: "100%")
        pinOpacityLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        pinOpacityLabel.alignment = .right
        pinOpacityLabel.frame = NSRect(x: pinCard.bounds.width - 70, y: 138, width: 44, height: 16)
        pinCard.addSubview(pinOpacityLabel)

        addSeparator(in: pinCard, y: 116)

        let aotLbl = NSTextField(labelWithString: "Always Keep Pinned Windows on Top")
        aotLbl.font = .systemFont(ofSize: 13.5, weight: .medium)
        aotLbl.frame = NSRect(x: 18, y: 78, width: 300, height: 20)
        pinCard.addSubview(aotLbl)

        pinAlwaysOnTopSwitch = makeSwitch(action: #selector(saveAllPreferences))
        placeSwitch(pinAlwaysOnTopSwitch, in: pinCard, centerY: 88)

        addSeparator(in: pinCard, y: 58)

        let scLbl = NSTextField(labelWithString: "Default Scale")
        scLbl.font = .systemFont(ofSize: 13.5, weight: .medium)
        scLbl.frame = NSRect(x: 18, y: 20, width: 140, height: 20)
        pinCard.addSubview(scLbl)

        pinScalePopup = NSPopUpButton(frame: NSRect(x: pinCard.bounds.width - 158, y: 16, width: 132, height: 26), pullsDown: false)
        pinScalePopup.addItems(withTitles: ["50%", "75%", "100%", "125%"])
        pinScalePopup.target = self
        pinScalePopup.action = #selector(saveAllPreferences)
        pinCard.addSubview(pinScalePopup)

        contentContainer.addSubview(pane)
        panes[.editorPin] = pane
    }

    @objc private func colorSwatchClicked(_ sender: NSButton) {
        let name = paletteColors[sender.tag].0
        UserDefaults.standard.set(name, forKey: "defaultAnnotationColor")
        highlightSwatch(named: name)
    }

    private func highlightSwatch(named name: String) {
        let isDarkEffective: Bool
        switch Theme.currentAppearanceMode {
        case .dark: isDarkEffective = true
        case .light: isDarkEffective = false
        case .system: isDarkEffective = actualSystemIsDark()
        }

        let ringColor = isDarkEffective
            ? NSColor.white.withAlphaComponent(0.92).cgColor
            : NSColor.black.withAlphaComponent(0.82).cgColor
        let ringFill = isDarkEffective
            ? NSColor.white.withAlphaComponent(0.14).cgColor
            : NSColor.black.withAlphaComponent(0.07).cgColor

        for (i, ring) in swatchRingLayers.enumerated() {
            let selected = (paletteColors[i].0 == name)
            ring.borderWidth = selected ? 2.0 : 0.0
            ring.borderColor = selected ? ringColor : nil
            ring.backgroundColor = selected ? ringFill : NSColor.clear.cgColor
        }
    }

    @objc private func pinOpacityChanged() {
        pinOpacityLabel.stringValue = "\(Int(pinOpacitySlider.doubleValue * 100))%"
        saveAllPreferences()
    }

    // MARK: - OCR & Privacy

    private func buildOCRPrivacyPane() {
        let w = contentContainer.bounds.width
        let h = contentContainer.bounds.height
        let pane = NSView(frame: NSRect(x: 0, y: 0, width: w, height: h))

        let header = makeHeader(title: "OCR & Privacy", subtitle: "On-device Apple Vision text recognition and local history control.", width: w - 64)
        header.frame.origin = NSPoint(x: 32, y: h - 84)
        pane.addSubview(header)

        let card = makeCard(frame: NSRect(x: 32, y: h - 344, width: w - 64, height: 244))
        pane.addSubview(card)

        let accLbl = NSTextField(labelWithString: "Accurate Vision OCR Recognition")
        accLbl.font = .systemFont(ofSize: 13.5, weight: .medium)
        accLbl.frame = NSRect(x: 18, y: 196, width: 320, height: 20)
        card.addSubview(accLbl)
        ocrAccurateSwitch = makeSwitch(action: #selector(saveAllPreferences))
        placeSwitch(ocrAccurateSwitch, in: card, centerY: 206)

        addSeparator(in: card, y: 174)

        let langLbl = NSTextField(labelWithString: "Preferred OCR Language")
        langLbl.font = .systemFont(ofSize: 13.5, weight: .medium)
        langLbl.frame = NSRect(x: 18, y: 134, width: 200, height: 20)
        card.addSubview(langLbl)
        ocrLanguagePopup = NSPopUpButton(frame: NSRect(x: card.bounds.width - 206, y: 130, width: 180, height: 26), pullsDown: false)
        ocrLanguagePopup.addItems(withTitles: ["Automatic", "English (en-US)", "Spanish (es-ES)", "French (fr-FR)", "German (de-DE)", "Japanese (ja-JP)"])
        ocrLanguagePopup.target = self
        ocrLanguagePopup.action = #selector(saveAllPreferences)
        card.addSubview(ocrLanguagePopup)

        addSeparator(in: card, y: 112)

        let behLbl = NSTextField(labelWithString: "After Recognizing Text")
        behLbl.font = .systemFont(ofSize: 13.5, weight: .medium)
        behLbl.frame = NSRect(x: 18, y: 68, width: 200, height: 20)
        card.addSubview(behLbl)
        ocrBehaviorPopup = NSPopUpButton(frame: NSRect(x: card.bounds.width - 236, y: 64, width: 210, height: 26), pullsDown: false)
        ocrBehaviorPopup.addItems(withTitles: ["Copy Directly to Clipboard", "Show Quick Text Preview"])
        ocrBehaviorPopup.target = self
        ocrBehaviorPopup.action = #selector(saveAllPreferences)
        card.addSubview(ocrBehaviorPopup)

        let note = NSTextField(labelWithString: "All OCR runs 100% locally on-device using Apple's Vision framework.")
        note.font = .systemFont(ofSize: 11.5)
        note.textColor = .tertiaryLabelColor
        note.frame = NSRect(x: 18, y: 18, width: card.bounds.width - 36, height: 16)
        card.addSubview(note)

        let clearBtn = NSButton(title: "Clear Session History", target: self, action: #selector(clearHistoryClicked))
        clearBtn.bezelStyle = .rounded
        clearBtn.frame = NSRect(x: 32, y: h - 396, width: 176, height: 28)
        pane.addSubview(clearBtn)

        feedbackLabel = NSTextField(labelWithString: "")
        feedbackLabel.font = .systemFont(ofSize: 12, weight: .medium)
        feedbackLabel.textColor = .secondaryLabelColor
        feedbackLabel.frame = NSRect(x: 220, y: h - 392, width: w - 252, height: 18)
        pane.addSubview(feedbackLabel)

        contentContainer.addSubview(pane)
        panes[.ocrPrivacy] = pane
    }

    @objc private func clearHistoryClicked() {
        NotificationCenter.default.post(name: NSNotification.Name("SnapFlowClearHistory"), object: nil)
        feedbackLabel.stringValue = "Session history cleared."
    }

    // MARK: - Permissions

    private func buildPermissionsPane() {
        let w = contentContainer.bounds.width
        let h = contentContainer.bounds.height
        let pane = NSView(frame: NSRect(x: 0, y: 0, width: w, height: h))

        let header = makeHeader(title: "Permissions", subtitle: "Verify required macOS permissions and maintain SnapFlow.", width: w - 64)
        header.frame.origin = NSPoint(x: 32, y: h - 84)
        pane.addSubview(header)

        let permCard = makeCard(frame: NSRect(x: 32, y: h - 246, width: w - 64, height: 146))
        pane.addSubview(permCard)

        let srTitle = NSTextField(labelWithString: "Screen Recording")
        srTitle.font = .systemFont(ofSize: 13.5, weight: .medium)
        srTitle.frame = NSRect(x: 18, y: 102, width: 180, height: 20)
        permCard.addSubview(srTitle)

        screenRecStatus = NSTextField(labelWithString: "Checking…")
        screenRecStatus.font = .systemFont(ofSize: 12, weight: .medium)
        screenRecStatus.frame = NSRect(x: 18, y: 80, width: 320, height: 16)
        permCard.addSubview(screenRecStatus)

        let srBtn = NSButton(title: "Open Settings…", target: self, action: #selector(openScreenRecordingSettings))
        srBtn.bezelStyle = .rounded
        srBtn.frame = NSRect(x: permCard.bounds.width - 150, y: 90, width: 124, height: 26)
        permCard.addSubview(srBtn)

        addSeparator(in: permCard, y: 66)

        let axTitle = NSTextField(labelWithString: "Accessibility")
        axTitle.font = .systemFont(ofSize: 13.5, weight: .medium)
        axTitle.frame = NSRect(x: 18, y: 34, width: 180, height: 20)
        permCard.addSubview(axTitle)

        accessibilityStatus = NSTextField(labelWithString: "Checking…")
        accessibilityStatus.font = .systemFont(ofSize: 12, weight: .medium)
        accessibilityStatus.frame = NSRect(x: 18, y: 12, width: 260, height: 16)
        permCard.addSubview(accessibilityStatus)

        let axBtn = NSButton(title: "Open Settings…", target: self, action: #selector(openAccessibilitySettings))
        axBtn.bezelStyle = .rounded
        axBtn.frame = NSRect(x: permCard.bounds.width - 150, y: 22, width: 124, height: 26)
        permCard.addSubview(axBtn)

        let tempBtn = NSButton(title: "Clear Temporary Files", target: self, action: #selector(clearTempFiles))
        tempBtn.bezelStyle = .rounded
        tempBtn.frame = NSRect(x: 32, y: h - 302, width: 180, height: 28)
        pane.addSubview(tempBtn)

        let resetBtn = NSButton(title: "Reset All Preferences", target: self, action: #selector(resetAllPreferences))
        resetBtn.bezelStyle = .rounded
        resetBtn.frame = NSRect(x: 224, y: h - 302, width: 180, height: 28)
        pane.addSubview(resetBtn)

        maintenanceStatus = NSTextField(labelWithString: "")
        maintenanceStatus.font = .systemFont(ofSize: 12, weight: .medium)
        maintenanceStatus.textColor = .secondaryLabelColor
        maintenanceStatus.frame = NSRect(x: 32, y: h - 338, width: w - 64, height: 18)
        pane.addSubview(maintenanceStatus)

        bundlePathLabel = NSTextField(labelWithString: "")
        bundlePathLabel.font = .systemFont(ofSize: 11)
        bundlePathLabel.textColor = .tertiaryLabelColor
        bundlePathLabel.lineBreakMode = .byTruncatingMiddle
        bundlePathLabel.frame = NSRect(x: 32, y: h - 364, width: w - 64, height: 16)
        pane.addSubview(bundlePathLabel)

        contentContainer.addSubview(pane)
        panes[.permissions] = pane
    }

    private func hasVerifiedCapturePermission() -> Bool {
        if CGPreflightScreenCaptureAccess() {
            return true
        }
        let lastSuccess = UserDefaults.standard.double(forKey: Self.lastCaptureSuccessKey)
        return lastSuccess > 0
    }

    private func refreshPermissionStatuses() {
        let hasScreenRec = hasVerifiedCapturePermission()
        if CGPreflightScreenCaptureAccess() {
            screenRecStatus.stringValue = "✓ Granted"
            screenRecStatus.textColor = .systemGreen
        } else if hasScreenRec {
            screenRecStatus.stringValue = "✓ Granted (verified by capture)"
            screenRecStatus.textColor = .systemGreen
        } else {
            screenRecStatus.stringValue = "⚠︎ Permission needed"
            screenRecStatus.textColor = .systemOrange
        }

        let hasAX = AXIsProcessTrusted()
        accessibilityStatus.stringValue = hasAX ? "✓ Granted" : "○ Optional (recommended)"
        accessibilityStatus.textColor = hasAX ? .systemGreen : .secondaryLabelColor

        bundlePathLabel?.stringValue = "Bundle: \(Bundle.main.bundlePath)"
    }

    @objc private func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openSystemShortcuts() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func clearTempFiles() {
        let fm = FileManager.default
        var removed = 0
        if let files = try? fm.contentsOfDirectory(atPath: "/tmp") {
            for file in files where file.hasPrefix("snapflow_capture_") {
                if (try? fm.removeItem(atPath: "/tmp/\(file)")) != nil {
                    removed += 1
                }
            }
        }
        maintenanceStatus.stringValue = removed == 0
            ? "No temporary capture files to remove."
            : "Removed \(removed) temporary file\(removed == 1 ? "" : "s")."
    }

    @objc private func resetAllPreferences() {
        makeFirstResponder(nil)
        stopRecordingShortcut()

        let ud = UserDefaults.standard
        if let domain = Bundle.main.bundleIdentifier {
            ud.removePersistentDomain(forName: domain)
        }

        let explicitKeys: [String] = [
            "appearanceMode",
            "dockVisibilityMode",
            "launchAtLogin",
            "autoCopyToClipboard",
            "takeOverShortcuts",
            "showOverlayAfterCapture",
            "overlayDismissTimeout",
            "historyLimit",
            "polishHideDesktopIcons",
            "polishIncludeCursor",
            "polishPlaySound",
            "polishScreenFlash",
            "saveFolderPath",
            "filenamePattern",
            "saveModeIndex",
            "imageFormatIndex",
            "jpegQuality",
            "defaultToolIndex",
            "defaultStrokeIndex",
            "defaultAnnotationColor",
            "backdropPresetIndex",
            "backdropRounded",
            "backdropShadow",
            "pinOpacity",
            "pinAlwaysOnTop",
            "pinScaleIndex",
            "accurateOCR",
            "ocrLanguageIndex",
            "ocrBehaviorIndex",
            Self.lastCaptureSuccessKey
        ]
        for key in explicitKeys {
            ud.removeObject(forKey: key)
        }
        for slot in shortcutSlots {
            ud.removeObject(forKey: "\(slot.id)_display")
            ud.removeObject(forKey: "\(slot.id)_keyCode")
            ud.removeObject(forKey: "\(slot.id)_mods")
        }
        for key in ud.dictionaryRepresentation().keys where key.hasPrefix("shortcut_") || key.hasPrefix("snapflow_") {
            ud.removeObject(forKey: key)
        }

        if #available(macOS 13.0, *) {
            try? SMAppService.mainApp.unregister()
        }
        _ = setLoginAgentEnabled(false)

        ud.synchronize()
        loadPreferences()
        applyGlassTheme(.system)
        NSApp.setActivationPolicy(.regular)
        onShortcutToggle(true)
        NotificationCenter.default.post(name: NSNotification.Name("SnapFlowClearHistory"), object: nil)
        feedbackLabel.stringValue = ""
        maintenanceStatus.stringValue = "All preferences, shortcuts, and theme reset to defaults."
    }

    // MARK: - About

    private func buildAboutPane() {
        let w = contentContainer.bounds.width
        let h = contentContainer.bounds.height
        let pane = NSView(frame: NSRect(x: 0, y: 0, width: w, height: h))

        let card = makeCard(frame: NSRect(x: 32, y: h - 326, width: w - 64, height: 228))
        pane.addSubview(card)

        let icon = NSImageView(frame: NSRect(x: (card.bounds.width - 72) / 2, y: 136, width: 72, height: 72))
        icon.image = NSApp.applicationIconImage
        icon.imageScaling = .scaleProportionallyUpOrDown
        card.addSubview(icon)

        let name = NSTextField(labelWithString: "SnapFlow")
        name.alignment = .center
        name.font = .systemFont(ofSize: 21, weight: .semibold)
        name.frame = NSRect(x: 20, y: 100, width: card.bounds.width - 40, height: 26)
        card.addSubview(name)

        let details = NSTextField(wrappingLabelWithString: "Open-source macOS screenshot utility built purely with Cocoa, Carbon, Vision, CoreImage, and ServiceManagement. Zero third-party dependencies.")
        details.alignment = .center
        details.font = .systemFont(ofSize: 12.5)
        details.textColor = .secondaryLabelColor
        details.frame = NSRect(x: 48, y: 26, width: card.bounds.width - 96, height: 56)
        card.addSubview(details)

        contentContainer.addSubview(pane)
        panes[.about] = pane
    }

    // MARK: - Preferences Load / Save

    private func loadPreferences() {
        let ud = UserDefaults.standard
        ud.register(defaults: ["polishPlaySound": true])

        refreshAppearancePopupLabels()
        let mode = Theme.currentAppearanceMode
        switch mode {
        case .light: appearancePopup.selectItem(at: 1)
        case .dark: appearancePopup.selectItem(at: 2)
        case .system: appearancePopup.selectItem(at: 0)
        }

        let dockMode = ud.string(forKey: "dockVisibilityMode") ?? "settingsOnly"
        dockBehaviorPopup.selectItem(at: dockMode == "menuBarOnly" ? 1 : 0)

        syncLaunchAtLoginUI()

        setSwitch(autoCopySwitch, on: ud.object(forKey: "autoCopyToClipboard") as? Bool ?? true)
        setSwitch(shortcutSwitch, on: ud.object(forKey: "takeOverShortcuts") as? Bool ?? true)
        refreshShortcutDisplay()

        setSwitch(overlaySwitch, on: ud.object(forKey: "showOverlayAfterCapture") as? Bool ?? true)
        let timeoutVals = [5, 10, 30, 45, 60, 0]
        let savedTimeout = ud.object(forKey: "overlayDismissTimeout") as? Int ?? 10
        dismissTimeoutPopup.selectItem(at: timeoutVals.firstIndex(of: savedTimeout) ?? 1)

        let limits = [10, 20, 50]
        let savedLimit = ud.object(forKey: "historyLimit") as? Int ?? 20
        historyLimitPopup.selectItem(at: limits.firstIndex(of: savedLimit) ?? 1)

        setSwitch(hideDesktopIconsSwitch, on: ud.bool(forKey: "polishHideDesktopIcons"))
        setSwitch(includeCursorSwitch, on: ud.bool(forKey: "polishIncludeCursor"))
        setSwitch(playSoundSwitch, on: ud.object(forKey: "polishPlaySound") as? Bool ?? true)
        setSwitch(screenFlashSwitch, on: ud.object(forKey: "polishScreenFlash") as? Bool ?? true)

        saveFolderLabel.stringValue = ud.string(forKey: "saveFolderPath") ?? "~/Desktop"
        let savedPattern = ud.string(forKey: "filenamePattern") ?? Self.defaultFilenamePattern
        filenamePatternField.stringValue = savedPattern
        updateFilenamePreview(using: savedPattern)

        saveModePopup.selectItem(at: ud.integer(forKey: "saveModeIndex"))
        formatPopup.selectItem(at: ud.integer(forKey: "imageFormatIndex"))
        let quality = ud.object(forKey: "jpegQuality") as? Double ?? 0.9
        jpegQualitySlider.doubleValue = quality
        jpegQualityLabel.stringValue = "\(Int(quality * 100))%"
        formatChanged()

        defaultToolPopup.selectItem(at: ud.integer(forKey: "defaultToolIndex"))
        strokeWidthPopup.selectItem(at: ud.object(forKey: "defaultStrokeIndex") as? Int ?? 1)
        highlightSwatch(named: ud.string(forKey: "defaultAnnotationColor") ?? "red")
        backdropPopup.selectItem(at: ud.integer(forKey: "backdropPresetIndex"))
        setSwitch(roundedCornersSwitch, on: ud.object(forKey: "backdropRounded") as? Bool ?? true)
        setSwitch(dropShadowSwitch, on: ud.object(forKey: "backdropShadow") as? Bool ?? true)

        let pinOpacity = ud.object(forKey: "pinOpacity") as? Double ?? 1.0
        pinOpacitySlider.doubleValue = pinOpacity
        pinOpacityLabel.stringValue = "\(Int(pinOpacity * 100))%"
        setSwitch(pinAlwaysOnTopSwitch, on: ud.object(forKey: "pinAlwaysOnTop") as? Bool ?? true)
        pinScalePopup.selectItem(at: ud.object(forKey: "pinScaleIndex") as? Int ?? 2)

        setSwitch(ocrAccurateSwitch, on: ud.object(forKey: "accurateOCR") as? Bool ?? true)
        ocrLanguagePopup.selectItem(at: ud.integer(forKey: "ocrLanguageIndex"))
        ocrBehaviorPopup.selectItem(at: ud.integer(forKey: "ocrBehaviorIndex"))
    }

    @objc private func appearanceChanged(_ sender: NSPopUpButton) {
        let mode: AppearanceMode
        switch sender.indexOfSelectedItem {
        case 1: mode = .light
        case 2: mode = .dark
        default: mode = .system
        }
        applyGlassTheme(mode)
    }

    @objc private func dockBehaviorChanged(_ sender: NSPopUpButton) {
        let mode = sender.indexOfSelectedItem == 1 ? "menuBarOnly" : "settingsOnly"
        UserDefaults.standard.set(mode, forKey: "dockVisibilityMode")
        guard isVisible else { return }

        isUpdatingDockPolicy = true
        let frameBefore = frame
        NSApp.setActivationPolicy(mode == "menuBarOnly" ? .accessory : .regular)
        setFrame(frameBefore, display: false)
        orderFrontRegardless()
        makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        isUpdatingDockPolicy = false
    }

    @objc private func launchAtLoginChanged() {
        let enabled = isSwitchOn(launchAtLoginSwitch)
        UserDefaults.standard.set(enabled, forKey: "launchAtLogin")

        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                    _ = setLoginAgentEnabled(false)
                } else {
                    try? SMAppService.mainApp.unregister()
                    _ = setLoginAgentEnabled(false)
                }
                syncLaunchAtLoginUI()
            } catch {
                if enabled, let fallbackErr = setLoginAgentEnabled(true) {
                    launchAtLoginStatus.stringValue = "Login item failed: \(fallbackErr.localizedDescription)"
                    openLoginItemsButton.isHidden = false
                } else {
                    syncLaunchAtLoginUI()
                }
            }
        } else {
            if let err = setLoginAgentEnabled(enabled) {
                launchAtLoginStatus.stringValue = "Login item failed: \(err.localizedDescription)"
            } else {
                launchAtLoginStatus.stringValue = enabled ? "Enabled via user LaunchAgent." : ""
            }
        }
    }

    @objc private func shortcutSwitchChanged() {
        let enabled = isSwitchOn(shortcutSwitch)
        UserDefaults.standard.set(enabled, forKey: "takeOverShortcuts")
        refreshShortcutDisplay()
        onShortcutToggle(enabled)
    }

    @objc private func saveAllPreferences() {
        let ud = UserDefaults.standard
        ud.set(isSwitchOn(autoCopySwitch), forKey: "autoCopyToClipboard")
        ud.set(isSwitchOn(overlaySwitch), forKey: "showOverlayAfterCapture")

        let timeoutVals = [5, 10, 30, 45, 60, 0]
        ud.set(timeoutVals[max(0, min(timeoutVals.count - 1, dismissTimeoutPopup.indexOfSelectedItem))], forKey: "overlayDismissTimeout")

        let limits = [10, 20, 50]
        ud.set(limits[max(0, min(limits.count - 1, historyLimitPopup.indexOfSelectedItem))], forKey: "historyLimit")

        ud.set(isSwitchOn(hideDesktopIconsSwitch), forKey: "polishHideDesktopIcons")
        ud.set(isSwitchOn(includeCursorSwitch), forKey: "polishIncludeCursor")
        ud.set(isSwitchOn(playSoundSwitch), forKey: "polishPlaySound")
        ud.set(isSwitchOn(screenFlashSwitch), forKey: "polishScreenFlash")

        ud.set(saveModePopup.indexOfSelectedItem, forKey: "saveModeIndex")
        ud.set(formatPopup.indexOfSelectedItem, forKey: "imageFormatIndex")
        ud.set(jpegQualitySlider.doubleValue, forKey: "jpegQuality")

        ud.set(defaultToolPopup.indexOfSelectedItem, forKey: "defaultToolIndex")
        ud.set(strokeWidthPopup.indexOfSelectedItem, forKey: "defaultStrokeIndex")
        ud.set(backdropPopup.indexOfSelectedItem, forKey: "backdropPresetIndex")
        ud.set(isSwitchOn(roundedCornersSwitch), forKey: "backdropRounded")
        ud.set(isSwitchOn(dropShadowSwitch), forKey: "backdropShadow")

        ud.set(pinOpacitySlider.doubleValue, forKey: "pinOpacity")
        ud.set(isSwitchOn(pinAlwaysOnTopSwitch), forKey: "pinAlwaysOnTop")
        ud.set(pinScalePopup.indexOfSelectedItem, forKey: "pinScaleIndex")

        ud.set(isSwitchOn(ocrAccurateSwitch), forKey: "accurateOCR")
        ud.set(ocrLanguagePopup.indexOfSelectedItem, forKey: "ocrLanguageIndex")
        ud.set(ocrBehaviorPopup.indexOfSelectedItem, forKey: "ocrBehaviorIndex")
    }

    func show() {
        let dockMode = UserDefaults.standard.string(forKey: "dockVisibilityMode") ?? "settingsOnly"
        NSApp.setActivationPolicy(dockMode == "menuBarOnly" ? .accessory : .regular)
        applyGlassTheme(Theme.currentAppearanceMode)
        refreshPermissionStatuses()
        syncLaunchAtLoginUI()
        makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        guard !isUpdatingDockPolicy else { return }
        commitFilenamePatternIfEditing()
        stopRecordingShortcut()
        NSApp.setActivationPolicy(.accessory)
    }
}
