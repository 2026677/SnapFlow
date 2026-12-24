import Cocoa
import CoreImage

enum Tool: String, CaseIterable {
    case arrow
    case rect
    case number
    case blur
    case text

    var symbol: String {
        switch self {
        case .arrow: return "arrow.up.right"
        case .rect: return "rectangle"
        case .number: return "1.circle"
        case .blur: return "eye.slash"
        case .text: return "textformat"
        }
    }

    var label: String {
        switch self {
        case .arrow: return "Arrow"
        case .rect: return "Box"
        case .number: return "Step #"
        case .blur: return "Redact"
        case .text: return "Text"
        }
    }
}

struct Annotation {
    var tool: Tool
    var start: NSPoint
    var end: NSPoint
    var color: NSColor
    var number: Int?
    var text: String?
}

func nextAnnotationNumber(in annotations: [Annotation]) -> Int {
    (annotations.compactMap(\.number).max() ?? 0) + 1
}

func undoLastAnnotation(from annotations: inout [Annotation]) -> Int {
    _ = annotations.popLast()
    return nextAnnotationNumber(in: annotations)
}

func mapImagePoint(_ point: NSPoint, sourceSize: NSSize, destination: NSRect) -> NSPoint {
    NSPoint(
        x: destination.minX + point.x * destination.width / sourceSize.width,
        y: destination.minY + point.y * destination.height / sourceSize.height
    )
}

enum CanvasRenderError: LocalizedError {
    case sourceImageUnavailable
    case bitmapCreationFailed

    var errorDescription: String? {
        switch self {
        case .sourceImageUnavailable:
            return "SnapFlow couldn't read the source image at its original resolution."
        case .bitmapCreationFailed:
            return "SnapFlow couldn't render the annotated image."
        }
    }
}

struct EditorPreferences {
    let tool: Tool
    let color: NSColor
    let strokeWidth: CGFloat
    let backdropPreset: Int
    let roundedCorners: Bool
    let dropShadow: Bool

    init(userDefaults: UserDefaults = .standard) {
        let toolIndex = max(0, min(3, userDefaults.object(forKey: "defaultToolIndex") as? Int ?? 0))
        tool = [Tool.arrow, .rect, .blur, .text][toolIndex]

        let colorName = userDefaults.string(forKey: "defaultAnnotationColor") ?? "red"
        switch colorName {
        case "orange": color = .systemOrange
        case "yellow": color = .systemYellow
        case "green": color = .systemGreen
        case "blue": color = .systemBlue
        case "purple": color = .systemPurple
        case "white": color = .white
        default: color = .systemRed
        }

        let widthIndex = max(0, min(2, userDefaults.object(forKey: "defaultStrokeIndex") as? Int ?? 1))
        switch widthIndex {
        case 0: strokeWidth = 2
        case 2: strokeWidth = 6
        default: strokeWidth = 4
        }
        backdropPreset = max(0, min(4, userDefaults.object(forKey: "backdropPresetIndex") as? Int ?? 0))
        roundedCorners = userDefaults.object(forKey: "backdropRounded") as? Bool ?? true
        dropShadow = userDefaults.object(forKey: "backdropShadow") as? Bool ?? true
    }
}

final class CanvasView: NSView {
    let baseImage: NSImage
    var annotations: [Annotation] = []
    private var currentAnnotation: Annotation?
    var selectedTool: Tool
    var selectedColor: NSColor
    var strokeWidth: CGFloat
    var backdropPreset: Int
    var backdropRounded: Bool
    var backdropDropShadow: Bool
    var nextNumber: Int = 1
    var addStudioBackground: Bool = false

    private let ciContext = CIContext()
    private var blurredImage: NSImage?

    init(image: NSImage, preferences: EditorPreferences = EditorPreferences()) {
        self.baseImage = image
        self.selectedTool = preferences.tool
        self.selectedColor = preferences.color
        self.strokeWidth = preferences.strokeWidth
        self.backdropPreset = preferences.backdropPreset
        self.backdropRounded = preferences.roundedCorners
        self.backdropDropShadow = preferences.dropShadow
        super.init(frame: NSRect(origin: .zero, size: image.size))
        self.bounds = NSRect(origin: .zero, size: image.size)
        self.blurredImage = makeBlurredCopy(of: image)
    }

    required init?(coder: NSCoder) { fatalError() }

    private func makeBlurredCopy(of image: NSImage) -> NSImage? {
        guard let tiff = image.tiffRepresentation,
              let ci = CIImage(data: tiff) else { return nil }
        let filter = CIFilter(name: "CIGaussianBlur")
        filter?.setValue(ci, forKey: kCIInputImageKey)
        filter?.setValue(18.0, forKey: kCIInputRadiusKey)
        guard let out = filter?.outputImage?.cropped(to: ci.extent),
              let cg = ciContext.createCGImage(out, from: ci.extent) else { return nil }
        return NSImage(cgImage: cg, size: image.size)
    }

    private func sourceCGImage() -> CGImage? {
        if let cgImage = baseImage.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            return cgImage
        }
        guard let tiff = baseImage.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else { return nil }
        return bitmap.cgImage
    }

    private var backgroundPadding: CGFloat {
        min(48, baseImage.size.width * 0.06)
    }

    private func imageRect(in canvasBounds: NSRect) -> NSRect {
        let pad = addStudioBackground || backdropPreset != 0 ? backgroundPadding : 0
        return canvasBounds.insetBy(dx: pad, dy: pad)
    }

    private func imagePoint(fromCanvasPoint point: NSPoint) -> NSPoint {
        let rect = imageRect(in: bounds)
        return NSPoint(
            x: (point.x - rect.minX) * baseImage.size.width / rect.width,
            y: (point.y - rect.minY) * baseImage.size.height / rect.height
        )
    }

    private var backdropGradient: NSGradient {
        let colors: [NSColor]
        switch backdropPreset {
        case 1:
            colors = [
                NSColor(calibratedRed: 0.89, green: 0.92, blue: 0.99, alpha: 1.0),
                NSColor.white
            ]
        case 2:
            colors = [
                NSColor(calibratedRed: 0.10, green: 0.13, blue: 0.22, alpha: 1.0),
                NSColor(calibratedRed: 0.20, green: 0.23, blue: 0.34, alpha: 1.0)
            ]
        case 3:
            colors = [
                NSColor(calibratedRed: 0.28, green: 0.70, blue: 0.88, alpha: 1.0),
                NSColor(calibratedRed: 0.16, green: 0.35, blue: 0.72, alpha: 1.0)
            ]
        case 4:
            colors = [
                NSColor(calibratedRed: 1.0, green: 0.68, blue: 0.46, alpha: 1.0),
                NSColor(calibratedRed: 0.82, green: 0.36, blue: 0.68, alpha: 1.0)
            ]
        default:
            colors = [.windowBackgroundColor, .controlBackgroundColor]
        }
        return NSGradient(colors: colors) ?? NSGradient(starting: .windowBackgroundColor, ending: .controlBackgroundColor)!
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        drawCanvas(in: bounds)
    }

    private func drawCanvas(in canvasBounds: NSRect) {
        let drawRect = imageRect(in: canvasBounds)

        if addStudioBackground {
            Theme.makeStudioGradient().draw(in: canvasBounds, angle: 35)

            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            if backdropDropShadow {
                shadow.shadowBlurRadius = 26
                shadow.shadowOffset = NSSize(width: 0, height: -10)
                shadow.shadowColor = NSColor.black.withAlphaComponent(0.42)
                shadow.set()
            }

            let radius: CGFloat = backdropRounded ? 12 : 0
            let cardPath = NSBezierPath(roundedRect: drawRect, xRadius: radius, yRadius: radius)
            NSColor.black.withAlphaComponent(0.2).setFill()
            cardPath.fill()
            NSGraphicsContext.restoreGraphicsState()

            NSGraphicsContext.saveGraphicsState()
            cardPath.addClip()
            baseImage.draw(in: drawRect)
            NSGraphicsContext.restoreGraphicsState()

            NSColor.white.withAlphaComponent(0.18).setStroke()
            cardPath.lineWidth = 1
            cardPath.stroke()
        } else if backdropPreset != 0 {
            backdropGradient.draw(in: canvasBounds, angle: 35)

            let cardRect = drawRect
            let radius: CGFloat = backdropRounded ? 12 : 0
            let cardPath = NSBezierPath(roundedRect: cardRect, xRadius: radius, yRadius: radius)

            NSGraphicsContext.saveGraphicsState()
            if backdropDropShadow {
                let shadow = NSShadow()
                shadow.shadowBlurRadius = 26
                shadow.shadowOffset = NSSize(width: 0, height: -10)
                shadow.shadowColor = NSColor.black.withAlphaComponent(0.42)
                shadow.set()
            }
            NSColor.black.withAlphaComponent(0.2).setFill()
            cardPath.fill()
            NSGraphicsContext.restoreGraphicsState()

            NSGraphicsContext.saveGraphicsState()
            cardPath.addClip()
            baseImage.draw(in: cardRect)
            NSGraphicsContext.restoreGraphicsState()

            NSColor.white.withAlphaComponent(0.18).setStroke()
            cardPath.lineWidth = 1
            cardPath.stroke()
        } else {
            baseImage.draw(in: canvasBounds)
        }

        let all = annotations + (currentAnnotation.map { [$0] } ?? [])
        for a in all { drawAnnotation(a, drawRect: drawRect) }
    }

    private func drawAnnotation(_ a: Annotation, drawRect: NSRect) {
        let sourceSize = baseImage.size
        let start = mapImagePoint(a.start, sourceSize: sourceSize, destination: drawRect)
        let end = mapImagePoint(a.end, sourceSize: sourceSize, destination: drawRect)
        let scale = min(drawRect.width / sourceSize.width, drawRect.height / sourceSize.height)
        let scaledStrokeWidth = strokeWidth * scale

        a.color.setStroke()
        a.color.setFill()

        switch a.tool {
        case .rect:
            let r = rectFromPoints(start, end)
            let p = NSBezierPath(roundedRect: r, xRadius: 4 * scale, yRadius: 4 * scale)
            p.lineWidth = scaledStrokeWidth
            p.stroke()

        case .blur:
            let r = rectFromPoints(start, end)
            let clip = NSBezierPath(roundedRect: r, xRadius: 6 * scale, yRadius: 6 * scale)
            NSGraphicsContext.saveGraphicsState()
            clip.addClip()
            if let blurred = blurredImage {
                blurred.draw(in: drawRect)
            } else {
                NSColor.black.withAlphaComponent(0.75).setFill()
                r.fill()
            }
            NSGraphicsContext.restoreGraphicsState()
            NSColor.white.withAlphaComponent(0.22).setStroke()
            clip.lineWidth = max(1, scaledStrokeWidth / 2)
            clip.stroke()

        case .arrow:
            let path = NSBezierPath()
            path.lineWidth = scaledStrokeWidth
            path.lineCapStyle = .round
            path.move(to: start)
            path.line(to: end)
            path.stroke()

            let angle = atan2(end.y - start.y, end.x - start.x)
            let headLen: CGFloat = 15 * scale
            let head = NSBezierPath()
            head.move(to: end)
            head.line(to: NSPoint(x: end.x - headLen * cos(angle - .pi / 6), y: end.y - headLen * sin(angle - .pi / 6)))
            head.line(to: NSPoint(x: end.x - headLen * cos(angle + .pi / 6), y: end.y - headLen * sin(angle + .pi / 6)))
            head.close()
            head.fill()

        case .number:
            let d: CGFloat = 28 * scale
            let circle = NSRect(x: start.x - d / 2, y: start.y - d / 2, width: d, height: d)
            let p = NSBezierPath(ovalIn: circle)
            p.fill()
            NSColor.white.withAlphaComponent(0.55).setStroke()
            p.lineWidth = 1.5
            p.stroke()

            let str = "\(a.number ?? 1)"
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 14 * scale, weight: .bold),
                .foregroundColor: NSColor.white
            ]
            let size = str.size(withAttributes: attrs)
            str.draw(at: NSPoint(x: circle.midX - size.width / 2, y: circle.midY - size.height / 2), withAttributes: attrs)

        case .text:
            let str = a.text ?? ""
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 17 * scale, weight: .semibold),
                .foregroundColor: a.color
            ]
            let size = str.size(withAttributes: attrs)
            let pill = NSRect(x: start.x - 6 * scale, y: start.y - 3 * scale, width: size.width + 12 * scale, height: size.height + 6 * scale)
            NSColor.black.withAlphaComponent(0.45).setFill()
            NSBezierPath(roundedRect: pill, xRadius: 6 * scale, yRadius: 6 * scale).fill()
            str.draw(at: NSPoint(x: start.x, y: start.y), withAttributes: attrs)
        }
    }

    private func rectFromPoints(_ p1: NSPoint, _ p2: NSPoint) -> NSRect {
        NSRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y), width: abs(p1.x - p2.x), height: abs(p1.y - p2.y))
    }

    override func mouseDown(with event: NSEvent) {
        let p = imagePoint(fromCanvasPoint: convert(event.locationInWindow, from: nil))
        if selectedTool == .number {
            annotations.append(Annotation(tool: .number, start: p, end: p, color: selectedColor, number: nextNumber, text: nil))
            nextNumber += 1
            needsDisplay = true
        } else if selectedTool == .text {
            let alert = NSAlert()
            alert.messageText = "Add Label"
            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
            field.placeholderString = "Type note…"
            alert.accessoryView = field
            alert.addButton(withTitle: "Add")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertFirstButtonReturn && !field.stringValue.isEmpty {
                annotations.append(Annotation(tool: .text, start: p, end: p, color: selectedColor, number: nil, text: field.stringValue))
                needsDisplay = true
            }
        } else {
            currentAnnotation = Annotation(tool: selectedTool, start: p, end: p, color: selectedColor, number: nil, text: nil)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard currentAnnotation != nil else { return }
        currentAnnotation?.end = imagePoint(fromCanvasPoint: convert(event.locationInWindow, from: nil))
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if let a = currentAnnotation {
            annotations.append(a)
            currentAnnotation = nil
            needsDisplay = true
        }
    }

    func renderedImage() throws -> NSImage {
        guard let sourceCGImage = sourceCGImage() else {
            throw CanvasRenderError.sourceImageUnavailable
        }

        let padding = addStudioBackground ? backgroundPadding : 0
        let outputSize = NSSize(
            width: baseImage.size.width + padding * 2,
            height: baseImage.size.height + padding * 2
        )
        let scaleX = CGFloat(sourceCGImage.width) / baseImage.size.width
        let scaleY = CGFloat(sourceCGImage.height) / baseImage.size.height
        let paddingPixelsX = Int((padding * scaleX).rounded(.up))
        let paddingPixelsY = Int((padding * scaleY).rounded(.up))
        let pixelsWide = sourceCGImage.width + paddingPixelsX * 2
        let pixelsHigh = sourceCGImage.height + paddingPixelsY * 2
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelsWide,
            pixelsHigh: pixelsHigh,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ), let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
            throw CanvasRenderError.bitmapCreationFailed
        }

        bitmap.size = outputSize
        context.imageInterpolation = .high
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.cgContext.saveGState()
        context.cgContext.scaleBy(x: CGFloat(pixelsWide) / outputSize.width, y: CGFloat(pixelsHigh) / outputSize.height)
        drawCanvas(in: NSRect(origin: .zero, size: outputSize))
        context.cgContext.restoreGState()
        context.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()

        let img = NSImage(size: outputSize)
        img.addRepresentation(bitmap)
        return img
    }
}
