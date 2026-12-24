import Cocoa

final class OverlayPanel: NSPanel {
    private let image: NSImage
    private let onAnnotate: (NSImage) -> Void
    private let onPin: (NSImage) -> Void
    private let onOCR: (NSImage) -> Void

    init(
        image: NSImage,
        dismissTimeout: TimeInterval,
        onAnnotate: @escaping (NSImage) -> Void,
        onPin: @escaping (NSImage) -> Void,
        onOCR: @escaping (NSImage) -> Void
    ) {
        self.image = image
        self.onAnnotate = onAnnotate
        self.onPin = onPin
        self.onOCR = onOCR

        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let w: CGFloat = 290
        let h: CGFloat = 210

        super.init(
            contentRect: NSRect(x: screen.maxX - w - 20, y: screen.minY + 20, width: w, height: h),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true

        let glass = Theme.makeGlassView(frame: NSRect(x: 0, y: 0, width: w, height: h), radius: 14, material: .hudWindow)
        contentView = glass

        let iv = NSImageView(frame: NSRect(x: 10, y: 46, width: w - 20, height: h - 56))
        iv.image = image
        iv.imageScaling = .scaleProportionallyUpOrDown
        iv.wantsLayer = true
        iv.layer?.cornerRadius = 8
        iv.layer?.masksToBounds = true
        glass.addSubview(iv)

        let row = NSStackView(frame: NSRect(x: 10, y: 10, width: w - 20, height: 28))
        row.orientation = .horizontal
        row.distribution = .fillEqually
        row.spacing = 6

        let editBtn = NSButton(title: "Edit", target: self, action: #selector(doAnnotate))
        let pinBtn = NSButton(title: "Pin", target: self, action: #selector(doPin))
        let ocrBtn = NSButton(title: "OCR", target: self, action: #selector(doOCR))
        let copyBtn = NSButton(title: "Copy", target: self, action: #selector(doCopy))
        let closeBtn = Theme.makeSymbolButton(symbol: "xmark", tooltip: "Dismiss", target: self, action: #selector(doClose))

        [editBtn, pinBtn, ocrBtn, copyBtn].forEach {
            $0.bezelStyle = .rounded
            $0.font = .systemFont(ofSize: 11.5, weight: .medium)
            row.addArrangedSubview($0)
        }
        row.addArrangedSubview(closeBtn)
        glass.addSubview(row)

        if dismissTimeout > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + dismissTimeout) { [weak self] in
                self?.close()
            }
        }
    }

    @objc private func doAnnotate() { onAnnotate(image); close() }
    @objc private func doPin() { onPin(image); close() }
    @objc private func doOCR() { onOCR(image); close() }
    @objc private func doCopy() {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([image])
        close()
    }
    @objc private func doClose() { close() }
}
