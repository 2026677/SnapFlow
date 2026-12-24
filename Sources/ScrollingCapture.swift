import Cocoa

struct SelectedCaptureRegion {
    let rect: CGRect
    let displayID: CGDirectDisplayID

    func screencaptureArguments() -> [String]? {
        guard let screen = NSScreen.screens.first(where: {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == displayID
        }) else {
            return nil
        }
        let quartzRect = quartzCaptureRect(
            selection: rect,
            screenFrame: screen.frame,
            displayBounds: CGDisplayBounds(displayID)
        )
        let minX = floor(quartzRect.minX)
        let minY = floor(quartzRect.minY)
        let maxX = ceil(quartzRect.maxX)
        let maxY = ceil(quartzRect.maxY)
        return ["-R\(Int(minX)),\(Int(minY)),\(Int(maxX - minX)),\(Int(maxY - minY))"]
    }
}

func quartzCaptureRect(
    selection: CGRect,
    screenFrame: CGRect,
    displayBounds: CGRect
) -> CGRect {
    let scaleX = displayBounds.width / screenFrame.width
    let scaleY = displayBounds.height / screenFrame.height
    return CGRect(
        x: displayBounds.minX + (selection.minX - screenFrame.minX) * scaleX,
        y: displayBounds.minY + (screenFrame.maxY - selection.maxY) * scaleY,
        width: selection.width * scaleX,
        height: selection.height * scaleY
    )
}

final class ScrollingRegionSelector {
    func selectRegion() -> SelectedCaptureRegion? {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return nil }

        let desktopFrame = screens.reduce(CGRect.null) { $0.union($1.frame) }
        let view = RegionSelectionView(frame: CGRect(origin: .zero, size: desktopFrame.size), screens: screens)
        let window = NSWindow(
            contentRect: desktopFrame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.contentView = view
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        NSApp.runModal(for: window)
        window.close()

        guard let selection = view.selection,
              let screen = view.selectedScreen,
              let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              !selection.isEmpty else {
            return nil
        }
        return SelectedCaptureRegion(rect: selection, displayID: displayID)
    }
}

private final class RegionSelectionView: NSView {
    private let screens: [NSScreen]
    private var dragStart: NSPoint?
    private var dragEnd: NSPoint?
    private var dragScreen: NSScreen?

    private(set) var selection: CGRect?
    private(set) var selectedScreen: NSScreen?

    init(frame: CGRect, screens: [NSScreen]) {
        self.screens = screens
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        window?.makeFirstResponder(self)
    }

    override func mouseDown(with event: NSEvent) {
        let point = window?.convertPoint(toScreen: event.locationInWindow) ?? .zero
        guard let screen = screens.first(where: { $0.frame.contains(point) }) else { return }
        dragScreen = screen
        dragStart = point
        dragEnd = point
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let screen = dragScreen else { return }
        dragEnd = clampedScreenPoint(window?.convertPoint(toScreen: event.locationInWindow) ?? .zero, to: screen.frame)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let screen = dragScreen, let start = dragStart else { return }
        let end = clampedScreenPoint(window?.convertPoint(toScreen: event.locationInWindow) ?? .zero, to: screen.frame)
        let rect = CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
        if rect.width >= 8, rect.height >= 8 {
            selection = rect
            selectedScreen = screen
        }
        NSApp.stopModal()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            selection = nil
            NSApp.stopModal()
        } else {
            super.keyDown(with: event)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let start = dragStart, let end = dragEnd else {
            NSColor.black.withAlphaComponent(0.28).setFill()
            bounds.fill()
            drawInstruction()
            return
        }
        let rect = CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
        let windowRect = window?.convertFromScreen(rect) ?? rect
        let localRect = convert(windowRect, from: nil)
        let overlay = NSBezierPath(rect: bounds)
        overlay.append(NSBezierPath(rect: localRect))
        overlay.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.28).setFill()
        overlay.fill()
        NSColor.white.setStroke()
        let outline = NSBezierPath(rect: localRect)
        outline.lineWidth = 1
        outline.stroke()
    }

    private func drawInstruction() {
        let text = "Drag to select the scrolling area  ·  Esc to cancel"
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 16, weight: .medium),
            .foregroundColor: NSColor.white
        ]
        let size = text.size(withAttributes: attributes)
        let origin = NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2)
        text.draw(at: origin, withAttributes: attributes)
    }

    private func clampedScreenPoint(_ point: NSPoint, to frame: CGRect) -> NSPoint {
        NSPoint(
            x: min(max(point.x, frame.minX), frame.maxX),
            y: min(max(point.y, frame.minY), frame.maxY)
        )
    }
}

struct VerticalImageStitcher {
    private let firstFrame: PixelFrame
    private var lastFrame: PixelFrame
    private var stitchedPixels: [UInt8]
    private var stitchedHeight: Int
    private let sourceSize: NSSize

    init?(firstImage: NSImage) {
        guard let firstFrame = PixelFrame(image: firstImage) else { return nil }
        self.firstFrame = firstFrame
        self.lastFrame = firstFrame
        self.stitchedPixels = firstFrame.pixels
        self.stitchedHeight = firstFrame.height
        self.sourceSize = firstImage.size
    }

    mutating func append(_ image: NSImage) -> Bool {
        guard let nextFrame = PixelFrame(image: image),
              nextFrame.width == lastFrame.width,
              nextFrame.height == lastFrame.height,
              let overlap = matchingOverlap(between: lastFrame, and: nextFrame) else {
            return false
        }

        let newRows = nextFrame.height - overlap
        var combined = [UInt8](repeating: 0, count: nextFrame.width * (stitchedHeight + newRows) * 4)
        let rowBytes = nextFrame.width * 4
        for row in 0..<newRows {
            let sourceStart = row * rowBytes
            combined.replaceSubrange(
                (row * rowBytes)..<((row + 1) * rowBytes),
                with: nextFrame.pixels[sourceStart..<(sourceStart + rowBytes)]
            )
        }
        for row in 0..<stitchedHeight {
            let sourceStart = row * rowBytes
            let destinationStart = (row + newRows) * rowBytes
            combined.replaceSubrange(
                destinationStart..<(destinationStart + rowBytes),
                with: stitchedPixels[sourceStart..<(sourceStart + rowBytes)]
            )
        }
        stitchedPixels = combined
        stitchedHeight += newRows
        lastFrame = nextFrame
        return true
    }

    func image() -> NSImage? {
        guard let cgImage = makeCGImage(
            pixels: stitchedPixels,
            width: firstFrame.width,
            height: stitchedHeight
        ) else {
            return nil
        }
        let scale = CGFloat(stitchedHeight) / CGFloat(firstFrame.height)
        return NSImage(
            cgImage: cgImage,
            size: NSSize(width: sourceSize.width, height: sourceSize.height * scale)
        )
    }

    private func matchingOverlap(between previous: PixelFrame, and next: PixelFrame) -> Int? {
        guard !framesAreNearlyEqual(previous, next) else { return nil }

        let minimumOverlap = max(16, previous.height / 8)
        let maximumShift = previous.height - minimumOverlap
        guard maximumShift > 0 else { return nil }

        let xStride = max(1, previous.width / 64)
        let yStride = max(1, previous.height / 160)
        var bestShift = 0
        var bestScore = Double.infinity
        var secondBestScore = Double.infinity

        for shift in 1...maximumShift {
            var difference = 0.0
            var sampleCount = 0
            let overlapHeight = previous.height - shift
            for y in stride(from: 0, to: overlapHeight, by: yStride) {
                let previousRow = (y + shift) * previous.width * 4
                let nextRow = y * next.width * 4
                for x in stride(from: 0, to: previous.width, by: xStride) {
                    let offset = x * 4
                    difference += Double(abs(Int(previous.pixels[previousRow + offset]) - Int(next.pixels[nextRow + offset])))
                    difference += Double(abs(Int(previous.pixels[previousRow + offset + 1]) - Int(next.pixels[nextRow + offset + 1])))
                    difference += Double(abs(Int(previous.pixels[previousRow + offset + 2]) - Int(next.pixels[nextRow + offset + 2])))
                    sampleCount += 3
                }
            }
            guard sampleCount > 0 else { continue }
            let score = difference / Double(sampleCount * 255)
            if score < bestScore {
                secondBestScore = bestScore
                bestScore = score
                bestShift = shift
            } else if score < secondBestScore {
                secondBestScore = score
            }
        }

        guard bestShift > 0,
              bestScore <= 0.10,
              secondBestScore - bestScore >= 0.005 else {
            return nil
        }
        return previous.height - bestShift
    }

    private func framesAreNearlyEqual(_ first: PixelFrame, _ second: PixelFrame) -> Bool {
        let xStride = max(1, first.width / 64)
        let yStride = max(1, first.height / 120)
        var difference = 0.0
        var sampleCount = 0
        for y in stride(from: 0, to: first.height, by: yStride) {
            let row = y * first.width * 4
            for x in stride(from: 0, to: first.width, by: xStride) {
                let offset = row + x * 4
                difference += Double(abs(Int(first.pixels[offset]) - Int(second.pixels[offset])))
                difference += Double(abs(Int(first.pixels[offset + 1]) - Int(second.pixels[offset + 1])))
                difference += Double(abs(Int(first.pixels[offset + 2]) - Int(second.pixels[offset + 2])))
                sampleCount += 3
            }
        }
        return sampleCount > 0 && difference / Double(sampleCount * 255) <= 0.005
    }
}

private struct PixelFrame {
    let width: Int
    let height: Int
    let pixels: [UInt8]

    init?(image: NSImage) {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let pixelData = pixelData(from: cgImage) else {
            return nil
        }
        self.width = cgImage.width
        self.height = cgImage.height
        self.pixels = pixelData
    }
}

private func pixelData(from image: CGImage) -> [UInt8]? {
    let width = image.width
    let height = image.height
    let bytesPerRow = width * 4
    var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGBitmapInfo.byteOrder32Big.union(
        CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
    )
    let didDraw = pixels.withUnsafeMutableBytes { buffer -> Bool in
        guard let baseAddress = buffer.baseAddress,
              let context = CGContext(
                data: baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: bitmapInfo.rawValue
              ) else {
            return false
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return true
    }
    return didDraw ? pixels : nil
}

private func makeCGImage(pixels: [UInt8], width: Int, height: Int) -> CGImage? {
    let data = Data(pixels) as CFData
    guard let provider = CGDataProvider(data: data) else { return nil }
    return CGImage(
        width: width,
        height: height,
        bitsPerComponent: 8,
        bitsPerPixel: 32,
        bytesPerRow: width * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo.byteOrder32Big.union(
            CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        ),
        provider: provider,
        decode: nil,
        shouldInterpolate: false,
        intent: .defaultIntent
    )
}
