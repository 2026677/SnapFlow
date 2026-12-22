import Cocoa

final class PinWindow: NSWindow {
    init(image: NSImage) {
        let maxW: CGFloat = 460
        let scale = min(1.0, maxW / max(image.size.width, 1))
        let w = max(200, image.size.width * scale)
        let h = max(140, image.size.height * scale)

        super.init(
            contentRect: NSRect(x: 160, y: 180, width: w + 12, height: h + 32),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        title = "Pinned Reference"
        titleVisibility = .visible
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        isReleasedWhenClosed = false

        let glass = Theme.makeGlassView(frame: contentView!.bounds, radius: 12, material: .hudWindow)
        glass.autoresizingMask = [.width, .height]

        let iv = NSImageView(frame: NSRect(x: 6, y: 6, width: w, height: h))
        iv.image = image
        iv.imageScaling = .scaleProportionallyUpOrDown
        iv.autoresizingMask = [.width, .height]
        iv.wantsLayer = true
        iv.layer?.cornerRadius = 8
        iv.layer?.masksToBounds = true

        glass.addSubview(iv)
        contentView = glass
    }
}
