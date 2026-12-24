#!/usr/bin/env bash
set -euo pipefail

APP_NAME="SnapFlow"
BUILD_DIR="build"
APP_DIR="${BUILD_DIR}/${APP_NAME}.app"
CONTENTS="${APP_DIR}/Contents"
MACOS="${CONTENTS}/MacOS"
RESOURCES="${CONTENTS}/Resources"

rm -rf "${BUILD_DIR}"
mkdir -p "${MACOS}" "${RESOURCES}"

echo "▸ Compiling ${APP_NAME}..."
swiftc -O \
  Sources/Theme.swift \
  Sources/HotKeyManager.swift \
  Sources/OutputSettings.swift \
  Sources/SettingsWindow.swift \
  Sources/CanvasView.swift \
  Sources/EditorWindow.swift \
  Sources/OverlayPanel.swift \
  Sources/PinWindow.swift \
  Sources/ScrollingCapture.swift \
  Sources/AppDelegate.swift \
  Sources/main.swift \
  -framework Cocoa \
  -framework Carbon \
  -framework Vision \
  -framework CoreImage \
  -framework ImageIO \
  -framework UniformTypeIdentifiers \
  -framework ServiceManagement \
  -framework ApplicationServices \
  -o "${MACOS}/${APP_NAME}"

echo "▸ Generating AppIcon.icns..."
ICONSET="${BUILD_DIR}/AppIcon.iconset"
mkdir -p "${ICONSET}"

swift - "${ICONSET}" <<'EOF'
import Cocoa

let iconsetPath = CommandLine.arguments[1]
let sizes: [(Int, String)] = [
    (16, "icon_16x16.png"), (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"), (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"), (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"), (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"), (1024, "icon_512x512@2x.png")
]

func renderIcon(size: Int) -> Data? {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    // macOS Dock squircle with deep obsidian-to-indigo glass depth
    let pad = s * 0.085
    let bgRect = NSRect(x: pad, y: pad, width: s - pad * 2, height: s - pad * 2)
    let radius = bgRect.width * 0.23
    let squircle = NSBezierPath(roundedRect: bgRect, xRadius: radius, yRadius: radius)

    // Contact shadow under the squircle
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.32)
    shadow.shadowOffset = NSSize(width: 0, height: -s * 0.025)
    shadow.shadowBlurRadius = s * 0.055
    shadow.set()
    NSColor.black.setFill()
    squircle.fill()
    NSGraphicsContext.restoreGraphicsState()

    // Base dark slate-indigo gradient
    let baseGrad = NSGradient(colors: [
        NSColor(calibratedRed: 0.14, green: 0.17, blue: 0.30, alpha: 1.0),
        NSColor(calibratedRed: 0.07, green: 0.09, blue: 0.17, alpha: 1.0)
    ])!
    baseGrad.draw(in: squircle, angle: -90)

    // Clipped lighting, refraction glow, and top edge highlight
    NSGraphicsContext.saveGraphicsState()
    squircle.addClip()

    let glowCenter = NSPoint(x: s * 0.5, y: s * 0.54)
    let glowPath = NSBezierPath(ovalIn: NSRect(
        x: glowCenter.x - s * 0.42,
        y: glowCenter.y - s * 0.42,
        width: s * 0.84,
        height: s * 0.84
    ))
    let glowGrad = NSGradient(
        starting: NSColor(calibratedRed: 0.28, green: 0.62, blue: 1.00, alpha: 0.24),
        ending: NSColor(calibratedRed: 0.28, green: 0.62, blue: 1.00, alpha: 0.0)
    )!
    glowGrad.draw(in: glowPath, relativeCenterPosition: .zero)

    let sheenRect = NSRect(x: bgRect.minX, y: bgRect.midY + bgRect.height * 0.12, width: bgRect.width, height: bgRect.height * 0.38)
    let sheen = NSGradient(
        starting: NSColor.white.withAlphaComponent(0.18),
        ending: NSColor.white.withAlphaComponent(0.0)
    )!
    sheen.draw(in: sheenRect, angle: -90)

    // Inner specular bevel along top & sides
    let bevelPath = NSBezierPath(roundedRect: bgRect.insetBy(dx: s * 0.008, dy: s * 0.008), xRadius: radius, yRadius: radius)
    NSColor.white.withAlphaComponent(0.22).setStroke()
    bevelPath.lineWidth = max(1, s * 0.012)
    bevelPath.stroke()
    NSGraphicsContext.restoreGraphicsState()

    // Subtle outer border
    NSColor.white.withAlphaComponent(0.14).setStroke()
    squircle.lineWidth = max(1, s * 0.01)
    squircle.stroke()

    // Viewfinder brackets (white-to-ice-blue gradient)
    let cx = s * 0.5
    let cy = s * 0.5 + s * 0.01
    let box = s * 0.46
    let half = box / 2
    let arm = s * 0.135
    let r = s * 0.052
    let strokeW = max(1.75, s * 0.052)

    let corners = NSBezierPath()
    corners.lineWidth = strokeW
    corners.lineCapStyle = .round
    corners.lineJoinStyle = .round

    // Top-left
    corners.move(to: NSPoint(x: cx - half, y: cy + half - arm))
    corners.line(to: NSPoint(x: cx - half, y: cy + half - r))
    corners.curve(to: NSPoint(x: cx - half + r, y: cy + half),
                  controlPoint1: NSPoint(x: cx - half, y: cy + half),
                  controlPoint2: NSPoint(x: cx - half, y: cy + half))
    corners.line(to: NSPoint(x: cx - half + arm, y: cy + half))

    // Top-right
    corners.move(to: NSPoint(x: cx + half - arm, y: cy + half))
    corners.line(to: NSPoint(x: cx + half - r, y: cy + half))
    corners.curve(to: NSPoint(x: cx + half, y: cy + half - r),
                  controlPoint1: NSPoint(x: cx + half, y: cy + half),
                  controlPoint2: NSPoint(x: cx + half, y: cy + half))
    corners.line(to: NSPoint(x: cx + half, y: cy + half - arm))

    // Bottom-left
    corners.move(to: NSPoint(x: cx - half, y: cy - half + arm))
    corners.line(to: NSPoint(x: cx - half, y: cy - half + r))
    corners.curve(to: NSPoint(x: cx - half + r, y: cy - half),
                  controlPoint1: NSPoint(x: cx - half, y: cy - half),
                  controlPoint2: NSPoint(x: cx - half, y: cy - half))
    corners.line(to: NSPoint(x: cx - half + arm, y: cy - half))

    // Bottom-right
    corners.move(to: NSPoint(x: cx + half - arm, y: cy - half))
    corners.line(to: NSPoint(x: cx + half - r, y: cy - half))
    corners.curve(to: NSPoint(x: cx + half, y: cy - half + r),
                  controlPoint1: NSPoint(x: cx + half, y: cy - half),
                  controlPoint2: NSPoint(x: cx + half, y: cy - half))
    corners.line(to: NSPoint(x: cx + half, y: cy - half + arm))

    NSGraphicsContext.saveGraphicsState()
    let markShadow = NSShadow()
    markShadow.shadowColor = NSColor(calibratedRed: 0.05, green: 0.25, blue: 0.65, alpha: 0.55)
    markShadow.shadowOffset = NSSize(width: 0, height: -s * 0.01)
    markShadow.shadowBlurRadius = s * 0.03
    markShadow.set()

    let strokeGrad = NSGradient(colors: [
        NSColor.white,
        NSColor(calibratedRed: 0.72, green: 0.89, blue: 1.0, alpha: 1.0)
    ])!
    let strokedCorners = corners.cgPath.copy(
        strokingWithWidth: strokeW,
        lineCap: .round,
        lineJoin: .round,
        miterLimit: 10
    )
    let strokedPath = NSBezierPath(cgPath: strokedCorners)
    strokeGrad.draw(in: strokedPath, angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    // Center aperture ring + cyan-white shutter core
    let outerR = s * 0.115
    let outerRect = NSRect(x: cx - outerR, y: cy - outerR, width: outerR * 2, height: outerR * 2)
    let outerRing = NSBezierPath(ovalIn: outerRect)
    NSColor(calibratedRed: 0.35, green: 0.75, blue: 1.0, alpha: 0.26).setFill()
    outerRing.fill()
    NSColor.white.withAlphaComponent(0.75).setStroke()
    outerRing.lineWidth = max(1, s * 0.018)
    outerRing.stroke()

    let coreR = s * 0.055
    let coreRect = NSRect(x: cx - coreR, y: cy - coreR, width: coreR * 2, height: coreR * 2)
    let coreGrad = NSGradient(colors: [
        NSColor.white,
        NSColor(calibratedRed: 0.45, green: 0.82, blue: 1.0, alpha: 1.0)
    ])!
    coreGrad.draw(in: NSBezierPath(ovalIn: coreRect), angle: -90)

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

for (px, name) in sizes {
    if let data = renderIcon(size: px) {
        try? data.write(to: URL(fileURLWithPath: "\(iconsetPath)/\(name)"))
    }
}
EOF

iconutil -c icns "${ICONSET}" -o "${RESOURCES}/AppIcon.icns"
rm -rf "${ICONSET}"

cp Info.plist "${CONTENTS}/Info.plist"

echo "▸ Ad-hoc signing ${APP_DIR}..."
codesign --force --deep --sign - "${APP_DIR}" >/dev/null 2>&1 || true

echo "✓ Done! Run with: open ${APP_DIR}"
