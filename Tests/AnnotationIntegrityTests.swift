import Cocoa
import ImageIO

@main
enum AnnotationIntegrityTests {
    static func main() throws {
        testImagePointMapping()
        testStepNumberAfterUndo()
        try testRenderedImageDimensions()
        print("Annotation integrity checks passed.")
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
        blurCanvas.annotations = [
            Annotation(
                tool: .blur,
                start: NSPoint(x: 100, y: 180),
                end: NSPoint(x: 130, y: 220),
                color: .red,
                number: nil,
                text: nil
            )
        ]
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
}
