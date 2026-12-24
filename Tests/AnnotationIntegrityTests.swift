import Cocoa
import ImageIO

@main
enum AnnotationIntegrityTests {
    static func main() throws {
        testImagePointMapping()
        testStepNumberAfterUndo()
        testQuartzCaptureRectMapping()
        testOverlappingScrollFrames()
        testRejectsUnmatchedScrollFrame()
        try testRenderedImageDimensions()
        print("Regression checks passed.")
    }

    private static func testImagePointMapping() {
        let point = mapImagePoint(
            NSPoint(x: 120, y: 80),
            sourceSize: NSSize(width: 500, height: 250),
            destination: NSRect(x: 24, y: 12, width: 500, height: 250)
        )
        precondition(point == NSPoint(x: 144, y: 92), "Annotation coordinates should follow the inset image.")
    }

    private static func testStepNumberAfterUndo() {
        let numberOne = Annotation(tool: .number, start: .zero, end: .zero, color: .red, number: 1, text: nil)
        let numberTwo = Annotation(tool: .number, start: .zero, end: .zero, color: .red, number: 2, text: nil)
        let box = Annotation(tool: .rect, start: .zero, end: .zero, color: .red, number: nil, text: nil)
        let arrow = Annotation(tool: .arrow, start: .zero, end: .zero, color: .red, number: nil, text: nil)
        var afterArrow = [numberOne, numberTwo, box, arrow]
        precondition(undoLastAnnotation(from: &afterArrow) == 3, "Undoing an arrow should preserve the next step number.")
        var afterBox = [numberOne, numberTwo, box]
        precondition(undoLastAnnotation(from: &afterBox) == 3, "Undoing a box should preserve the next step number.")
        var afterNumber = [numberOne, numberTwo]
        precondition(undoLastAnnotation(from: &afterNumber) == 2, "Undoing a numbered step should reuse that step number.")
    }

    private static func testQuartzCaptureRectMapping() {
        let rect = quartzCaptureRect(
            selection: CGRect(x: 100, y: 200, width: 300, height: 250),
            screenFrame: CGRect(x: 0, y: 0, width: 1200, height: 800),
            displayBounds: CGRect(x: 0, y: 0, width: 1200, height: 800)
        )
        precondition(rect == CGRect(x: 100, y: 350, width: 300, height: 250), "Capture coordinates should flip AppKit's vertical axis.")

        let scaledRect = quartzCaptureRect(
            selection: CGRect(x: 100, y: 200, width: 300, height: 250),
            screenFrame: CGRect(x: 0, y: 0, width: 1200, height: 800),
            displayBounds: CGRect(x: -1200, y: -400, width: 2400, height: 1600)
        )
        precondition(
            scaledRect == CGRect(x: -1000, y: 300, width: 600, height: 500),
            "Capture coordinates should account for display origin and scale."
        )
    }

    private static func testOverlappingScrollFrames() {
        let first = makeScrollTestImage(startingRow: 0)
        let second = makeScrollTestImage(startingRow: 12)
        let third = makeScrollTestImage(startingRow: 24)
        var stitcher = VerticalImageStitcher(firstImage: first)!
        precondition(stitcher.append(second), "A frame with matching overlap should append.")
        precondition(stitcher.append(third), "Subsequent overlapping frames should append.")

        let stitched = stitcher.image()!
        let rep = NSBitmapImageRep(data: stitched.tiffRepresentation!)!
        let thirdRep = NSBitmapImageRep(data: third.tiffRepresentation!)!
        let firstRep = NSBitmapImageRep(data: first.tiffRepresentation!)!
        precondition(rep.pixelsWide == 64 && rep.pixelsHigh == 72, "Only newly scrolled rows should be appended.")
        precondition(
            abs(
                rep.colorAt(x: 10, y: 0)!.usingColorSpace(.deviceRGB)!.redComponent -
                    thirdRep.colorAt(x: 10, y: 0)!.usingColorSpace(.deviceRGB)!.redComponent
            ) < 0.01,
            "The new lower edge should come from the latest frame."
        )
        precondition(
            abs(
                rep.colorAt(x: 10, y: 71)!.usingColorSpace(.deviceRGB)!.redComponent -
                    firstRep.colorAt(x: 10, y: 47)!.usingColorSpace(.deviceRGB)!.redComponent
            ) < 0.01,
            "The upper edge should remain from the first frame."
        )
    }

    private static func testRejectsUnmatchedScrollFrame() {
        var stitcher = VerticalImageStitcher(firstImage: makeScrollTestImage(startingRow: 0))!
        precondition(
            !stitcher.append(makeScrollTestImage(startingRow: 0)),
            "A repeated frame should stop capture without adding duplicate content."
        )
        precondition(
            !stitcher.append(makeScrollTestImage(startingRow: 100, unrelatedPattern: true)),
            "Frames without a reliable visual overlap should not be stitched."
        )
    }

    private static func makeScrollTestImage(
        startingRow: Int,
        unrelatedPattern: Bool = false
    ) -> NSImage {
        let width = 64
        let height = 48
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        for y in 0..<height {
            let value = rowColor(startingRow + y, unrelatedPattern: unrelatedPattern)
            let color = NSColor(calibratedRed: value, green: value, blue: value, alpha: 1)
            for x in 0..<width {
                rep.setColor(color, atX: x, y: y)
            }
        }
        let image = NSImage(size: NSSize(width: width, height: height))
        image.addRepresentation(rep)
        return image
    }

    private static func rowColor(_ row: Int, unrelatedPattern: Bool = false) -> CGFloat {
        let value = unrelatedPattern ? row * 41 + row * row * 7 : row * 73 + row * row * 19
        return CGFloat((value % 256 + 256) % 256) / 255
    }

    private static func testRenderedImageDimensions() throws {
        _ = NSApplication.shared
        let sourceSize = NSSize(width: 600, height: 400)
        var pixelData = [UInt8](repeating: 255, count: 1200 * 800 * 4)
        for y in 360..<440 {
            for x in 200..<260 where (x / 4 + y / 4).isMultiple(of: 2) {
                let offset = (y * 1200 + x) * 4
                pixelData[offset] = 0
                pixelData[offset + 1] = 0
                pixelData[offset + 2] = 0
            }
        }
        let pixelProvider = CGDataProvider(data: Data(pixelData) as CFData)!
        let sourceCGImage = CGImage(
            width: 1200,
            height: 800,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: 1200 * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: pixelProvider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )!
        let sourceImage = NSImage(cgImage: sourceCGImage, size: sourceSize)

        let canvas = CanvasView(image: sourceImage)
        let rendered = try canvas.renderedImage()
        let renderedRep = rendered.representations.compactMap { $0 as? NSBitmapImageRep }.max {
            $0.pixelsWide * $0.pixelsHigh < $1.pixelsWide * $1.pixelsHigh
        }!
        precondition(renderedRep.pixelsWide == 1200 && renderedRep.pixelsHigh == 800, "Export should keep source pixel dimensions.")

        canvas.addStudioBackground = true
        let padded = try canvas.renderedImage()
        let paddedRep = padded.representations.compactMap { $0 as? NSBitmapImageRep }.max {
            $0.pixelsWide * $0.pixelsHigh < $1.pixelsWide * $1.pixelsHigh
        }!
        precondition(paddedRep.pixelsWide == 1344 && paddedRep.pixelsHigh == 944, "Studio Background should expand around the full-resolution image.")

        let suiteName = "AnnotationIntegrityTests-\(UUID().uuidString)"
        let testDefaults = UserDefaults(suiteName: suiteName)!
        defer { testDefaults.removePersistentDomain(forName: suiteName) }
        let encoded = try OutputSettings(userDefaults: testDefaults).encodedData(for: padded)
        let encodedSource = CGImageSourceCreateWithData(encoded as CFData, nil)!
        let properties = CGImageSourceCopyPropertiesAtIndex(encodedSource, 0, nil)! as NSDictionary
        precondition(
            (properties[kCGImagePropertyPixelWidth] as? Int) == 1344 &&
                (properties[kCGImagePropertyPixelHeight] as? Int) == 944,
            "Saved image encoding should preserve the rendered pixel dimensions."
        )

        let blurCanvas = CanvasView(image: sourceImage)
        blurCanvas.addStudioBackground = true
        blurCanvas.selectedTool = .blur
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: sourceSize),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        blurCanvas.frame = window.contentView!.bounds
        window.contentView!.addSubview(blurCanvas)

        let imageRect = blurCanvas.bounds.insetBy(dx: 36, dy: 36)
        let start = mapImagePoint(
            NSPoint(x: 100, y: 180),
            sourceSize: sourceSize,
            destination: imageRect
        )
        let end = mapImagePoint(
            NSPoint(x: 130, y: 220),
            sourceSize: sourceSize,
            destination: imageRect
        )
        let mouseDown = makeMouseEvent(.leftMouseDown, at: start, in: window)
        let mouseDragged = makeMouseEvent(.leftMouseDragged, at: end, in: window)
        let mouseUp = makeMouseEvent(.leftMouseUp, at: end, in: window)
        blurCanvas.mouseDown(with: mouseDown)
        blurCanvas.mouseDragged(with: mouseDragged)
        blurCanvas.mouseUp(with: mouseUp)
        precondition(
            blurCanvas.annotations.last?.start == NSPoint(x: 100, y: 180) &&
                blurCanvas.annotations.last?.end == NSPoint(x: 130, y: 220),
            "Mouse input on a padded background should map back to source-image coordinates."
        )
        let blurred = try blurCanvas.renderedImage()
        let blurredRep = blurred.representations.compactMap { $0 as? NSBitmapImageRep }.max {
            $0.pixelsWide * $0.pixelsHigh < $1.pixelsWide * $1.pixelsHigh
        }!
        let sourcePixel = paddedRep.colorAt(x: 302, y: 472)!.usingColorSpace(.deviceRGB)!.redComponent
        let coveredPixel = blurredRep.colorAt(x: 302, y: 472)!.usingColorSpace(.deviceRGB)!.redComponent
        precondition(sourcePixel < 0.1 || sourcePixel > 0.9, "The private-pattern test pixel should be crisp before redaction.")
        precondition(
            abs(coveredPixel - 0.5) < abs(sourcePixel - 0.5),
            "The blur should soften private image content after the background inset."
        )
    }

    private static func makeMouseEvent(
        _ type: NSEvent.EventType,
        at point: NSPoint,
        in window: NSWindow
    ) -> NSEvent {
        NSEvent.mouseEvent(
            with: type,
            location: point,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1
        )!
    }
}
