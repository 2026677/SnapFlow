import Cocoa

final class EditorWindow: NSWindow {
    private let canvas: CanvasView
    private var toolButtons: [Tool: NSButton] = [:]

    init(image: NSImage) {
        let maxW: CGFloat = 920
        let scale = min(1.0, maxW / max(image.size.width, 1))
        let viewSize = NSSize(width: max(620, image.size.width * scale), height: max(360, image.size.height * scale))
        self.canvas = CanvasView(image: image)

        let topBarH: CGFloat = 46
        let bottomBarH: CGFloat = 48
        let winSize = NSSize(width: viewSize.width + 32, height: viewSize.height + topBarH + bottomBarH + 16)

        super.init(
            contentRect: NSRect(origin: .zero, size: winSize),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        title = "SnapFlow"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        backgroundColor = .clear
        isOpaque = false

        let root = Theme.makeGlassView(frame: NSRect(origin: .zero, size: winSize), radius: 14, material: .underWindowBackground)
        contentView = root

        // Top floating glass toolbar
        let topBar = Theme.makeGlassView(frame: NSRect(x: 16, y: winSize.height - topBarH - 8, width: viewSize.width, height: 36), radius: 10, material: .hudWindow)
        let topStack = NSStackView()
        topStack.orientation = .horizontal
        topStack.spacing = 6
        topStack.translatesAutoresizingMaskIntoConstraints = false
        topBar.addSubview(topStack)
        NSLayoutConstraint.activate([
            topStack.centerXAnchor.constraint(equalTo: topBar.centerXAnchor),
            topStack.centerYAnchor.constraint(equalTo: topBar.centerYAnchor)
        ])

        for tool in Tool.allCases {
            let btn = Theme.makeSymbolButton(symbol: tool.symbol, title: tool.label, tooltip: tool.label, target: self, action: #selector(pickTool(_:)))
            btn.tag = Tool.allCases.firstIndex(of: tool) ?? 0
            btn.widthAnchor.constraint(greaterThanOrEqualToConstant: 72).isActive = true
            toolButtons[tool] = btn
            topStack.addArrangedSubview(btn)
        }

        let bgBtn = Theme.makeSymbolButton(symbol: "sparkles.rectangle.stack", title: "Studio BG", tooltip: "Toggle Studio Background", target: self, action: #selector(toggleBG(_:)))
        bgBtn.widthAnchor.constraint(greaterThanOrEqualToConstant: 96).isActive = true
        topStack.addArrangedSubview(bgBtn)

        // Canvas container
        canvas.frame = NSRect(x: 16, y: bottomBarH + 8, width: viewSize.width, height: viewSize.height)
        canvas.bounds = NSRect(origin: .zero, size: image.size)
        canvas.wantsLayer = true
        canvas.layer?.cornerRadius = 10
        canvas.layer?.masksToBounds = true
        canvas.layer?.borderWidth = 0.75
        canvas.layer?.borderColor = Theme.borderColor.cgColor

        // Bottom action bar
        let bottomStack = NSStackView(frame: NSRect(x: winSize.width - 336, y: 12, width: 320, height: 30))
        bottomStack.orientation = .horizontal
        bottomStack.alignment = .centerY
        bottomStack.spacing = 8

        let undoBtn = NSButton(title: "Undo", target: self, action: #selector(undo))
        undoBtn.bezelStyle = .rounded
        let saveBtn = NSButton(title: "Save Image", target: self, action: #selector(saveOut))
        saveBtn.bezelStyle = .rounded
        let copyBtn = NSButton(title: "Copy Image", target: self, action: #selector(copyOut))
        copyBtn.bezelStyle = .rounded
        copyBtn.keyEquivalent = "\r"

        [undoBtn, saveBtn, copyBtn].forEach { bottomStack.addArrangedSubview($0) }

        root.addSubview(topBar)
        root.addSubview(canvas)
        root.addSubview(bottomStack)

        highlightTool(canvas.selectedTool)
        center()
    }

    private func highlightTool(_ selected: Tool) {
        for (tool, btn) in toolButtons {
            btn.layer?.backgroundColor = (tool == selected) ? Theme.subtleHighlight.cgColor : NSColor.clear.cgColor
        }
    }

    @objc private func pickTool(_ sender: NSButton) {
        let tool = Tool.allCases[sender.tag]
        canvas.selectedTool = tool
        highlightTool(tool)
    }

    @objc private func toggleBG(_ sender: NSButton) {
        canvas.addStudioBackground.toggle()
        sender.layer?.backgroundColor = canvas.addStudioBackground ? Theme.subtleHighlight.cgColor : NSColor.clear.cgColor
        canvas.needsDisplay = true
    }

    @objc private func undo() {
        canvas.nextNumber = undoLastAnnotation(from: &canvas.annotations)
        canvas.needsDisplay = true
    }

    @objc private func copyOut() {
        do {
            let image = try canvas.renderedImage()
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.writeObjects([image])
        } catch {
            NSAlert(error: error).runModal()
            return
        }
        close()
    }

    @objc private func saveOut() {
        let outputSettings = OutputSettings()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [outputSettings.imageFormat.contentType]
        panel.directoryURL = outputSettings.folderURL
        panel.nameFieldStringValue = outputSettings.suggestedFilename()
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let image = try canvas.renderedImage()
            try outputSettings.encodedData(for: image).write(to: url, options: .atomic)
        } catch {
            let alert = NSAlert(error: error)
            alert.runModal()
        }
    }
}
