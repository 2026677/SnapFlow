import Cocoa
import Vision

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var menu: NSMenu!
    private var history: [NSImage] = []
    private var activeWindows: [NSWindow] = []
    private var settingsWindow: SettingsWindow?
    private let hotKeys = HotKeyManager()

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [
            "takeOverShortcuts": true,
            "polishPlaySound": true,
            "polishScreenFlash": true,
            "polishHideDesktopIcons": false,
            "autoCopyToClipboard": true,
            "showOverlayAfterCapture": true,
            "overlayDismissTimeout": 10,
            "accurateOCR": true,
            "historyLimit": 20,
            "defaultToolIndex": 0,
            "defaultStrokeIndex": 1,
            "defaultAnnotationColor": "red",
            "backdropPresetIndex": 0,
            "backdropRounded": true,
            "backdropShadow": true
        ])
        Theme.applyAppearanceMode(Theme.currentAppearanceMode)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(clearHistory),
            name: NSNotification.Name("SnapFlowClearHistory"),
            object: nil
        )

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = makeMenuBarIcon()
            button.target = self
            button.action = #selector(statusBarClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        menu = NSMenu()

        let fullScreenItem = NSMenuItem(title: "Capture Entire Screen", action: #selector(captureFullScreen), keyEquivalent: "")
        menu.addItem(fullScreenItem)

        let areaItem = NSMenuItem(title: "Capture Area", action: #selector(captureArea), keyEquivalent: "")
        menu.addItem(areaItem)

        let ocrItem = NSMenuItem(title: "Capture Text (OCR)", action: #selector(captureOCR), keyEquivalent: "")
        menu.addItem(ocrItem)

        let scrollItem = NSMenuItem(title: "Capture Scrolling Screenshot", action: #selector(captureScrollingScreenshot), keyEquivalent: "")
        menu.addItem(scrollItem)

        let qrItem = NSMenuItem(title: "Scan QR Code", action: #selector(scanQRCode), keyEquivalent: "")
        menu.addItem(qrItem)

        menu.addItem(NSMenuItem.separator())
        menu.addItem(withTitle: "Open Editor (Last Capture)", action: #selector(editLast), keyEquivalent: "")
        menu.addItem(withTitle: "Pin Last Capture", action: #selector(pinLast), keyEquivalent: "")
        menu.addItem(NSMenuItem.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        menu.addItem(withTitle: "Quit SnapFlow", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        applyShortcutPreference(UserDefaults.standard.bool(forKey: "takeOverShortcuts"))
    }

    private func makeMenuBarIcon() -> NSImage {
        let s: CGFloat = 18
        let img = NSImage(size: NSSize(width: s, height: s))
        img.lockFocus()

        let cx = s * 0.5
        let cy = s * 0.5
        let box = s * 0.72
        let half = box / 2
        let arm = s * 0.21
        let r = s * 0.08

        let corners = NSBezierPath()
        corners.lineWidth = 1.65
        corners.lineCapStyle = .round
        corners.lineJoinStyle = .round

        corners.move(to: NSPoint(x: cx - half, y: cy + half - arm))
        corners.line(to: NSPoint(x: cx - half, y: cy + half - r))
        corners.curve(to: NSPoint(x: cx - half + r, y: cy + half),
                      controlPoint1: NSPoint(x: cx - half, y: cy + half),
                      controlPoint2: NSPoint(x: cx - half, y: cy + half))
        corners.line(to: NSPoint(x: cx - half + arm, y: cy + half))

        corners.move(to: NSPoint(x: cx + half - arm, y: cy + half))
        corners.line(to: NSPoint(x: cx + half - r, y: cy + half))
        corners.curve(to: NSPoint(x: cx + half, y: cy + half - r),
                      controlPoint1: NSPoint(x: cx + half, y: cy + half),
                      controlPoint2: NSPoint(x: cx + half, y: cy + half))
        corners.line(to: NSPoint(x: cx + half, y: cy + half - arm))

        corners.move(to: NSPoint(x: cx - half, y: cy - half + arm))
        corners.line(to: NSPoint(x: cx - half, y: cy - half + r))
        corners.curve(to: NSPoint(x: cx - half + r, y: cy - half),
                      controlPoint1: NSPoint(x: cx - half, y: cy - half),
                      controlPoint2: NSPoint(x: cx - half, y: cy - half))
        corners.line(to: NSPoint(x: cx - half + arm, y: cy - half))

        corners.move(to: NSPoint(x: cx + half - arm, y: cy - half))
        corners.line(to: NSPoint(x: cx + half - r, y: cy - half))
        corners.curve(to: NSPoint(x: cx + half, y: cy - half + r),
                      controlPoint1: NSPoint(x: cx + half, y: cy - half),
                      controlPoint2: NSPoint(x: cx + half, y: cy - half))
        corners.line(to: NSPoint(x: cx + half, y: cy - half + arm))

        NSColor.black.setStroke()
        corners.stroke()

        let dotR: CGFloat = 1.65
        let dotRect = NSRect(x: cx - dotR, y: cy - dotR, width: dotR * 2, height: dotR * 2)
        NSColor.black.setFill()
        NSBezierPath(ovalIn: dotRect).fill()

        img.unlockFocus()
        img.isTemplate = true
        return img
    }

    private func playSystemScreenshotSound() {
        let shouldPlay = UserDefaults.standard.object(forKey: "polishPlaySound") as? Bool ?? true
        guard shouldPlay else { return }

        let shutterURL = URL(fileURLWithPath: "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Shutter.caf")
        if FileManager.default.fileExists(atPath: shutterURL.path),
           let sound = NSSound(contentsOf: shutterURL, byReference: true) {
            sound.play()
            return
        }
        if let grabSound = NSSound(named: "Grab") {
            grabSound.play()
        } else {
            NSSound(named: "Tink")?.play()
        }
    }

    @objc private func statusBarClicked(_ sender: NSStatusBarButton) {
        showMenu()
    }

    private func showMenu() {
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func applyShortcutPreference(_ enabled: Bool) {
        if enabled {
            hotKeys.registerShortcuts(handlers: [
                1: { [weak self] in self?.captureFullScreen() },
                2: { [weak self] in self?.captureArea() },
                3: { [weak self] in self?.captureOCR() },
                4: { [weak self] in self?.captureScrollingScreenshot() },
                5: { [weak self] in self?.scanQRCode() },
                6: { [weak self] in self?.editLast() },
                7: { [weak self] in self?.pinLast() }
            ])
        } else {
            hotKeys.unregisterAll()
        }
    }

    private func runScreenCapture(arguments: [String]) -> NSImage? {
        let shouldHideDesktopIcons = UserDefaults.standard.bool(forKey: "polishHideDesktopIcons")
        let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first
        let shouldRestoreFinder = shouldHideDesktopIcons && finder?.isHidden == false

        if shouldRestoreFinder, finder?.hide() != true {
            showAlert(title: "Couldn't Hide Desktop Icons", message: "SnapFlow couldn't temporarily hide Finder before capturing.")
            return nil
        }
        if shouldRestoreFinder {
            usleep(150_000)
        }
        defer {
            if shouldRestoreFinder, finder?.unhide() != true {
                showAlert(title: "Couldn't Restore Finder", message: "SnapFlow couldn't make Finder visible again after capturing.")
            }
        }

        let tmp = "/tmp/snapflow_capture_\(UUID().uuidString).png"
        let task = Process()
        task.launchPath = "/usr/sbin/screencapture"
        var args = arguments
        if UserDefaults.standard.bool(forKey: "polishIncludeCursor") && !args.contains("-C") {
            args.append("-C")
        }
        task.arguments = args + [tmp]
        task.launch()
        task.waitUntilExit()
        guard task.terminationStatus == 0, let img = NSImage(contentsOfFile: tmp) else { return nil }
        try? FileManager.default.removeItem(atPath: tmp)
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "snapflow_lastCaptureSuccess")
        NotificationCenter.default.post(name: NSNotification.Name("SnapFlowScreenCaptureSucceeded"), object: nil)
        playSystemScreenshotSound()
        return img
    }

    private func handleCapturedImage(_ img: NSImage) {
        let limit = UserDefaults.standard.object(forKey: "historyLimit") as? Int ?? 20
        history.insert(img, at: 0)
        if history.count > limit {
            history = Array(history.prefix(limit))
        }

        let outputSettings = OutputSettings()
        let autoCopy = UserDefaults.standard.object(forKey: "autoCopyToClipboard") as? Bool ?? true
        if outputSettings.saveMode.includesClipboard && autoCopy {
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.writeObjects([img])
        }
        if outputSettings.saveMode.includesDisk {
            do {
                try outputSettings.save(img)
            } catch {
                showAlert(title: "Couldn't Save Capture", message: error.localizedDescription)
            }
        }

        let showOverlay = UserDefaults.standard.object(forKey: "showOverlayAfterCapture") as? Bool ?? true
        if showOverlay {
            let overlay = OverlayPanel(
                image: img,
                dismissTimeout: TimeInterval(max(0, UserDefaults.standard.object(forKey: "overlayDismissTimeout") as? Int ?? 10)),
                onAnnotate: { [weak self] i in self?.openEditor(i) },
                onPin: { [weak self] i in self?.openPinned(i) },
                onOCR: { [weak self] i in self?.performOCR(on: i) }
            )
            overlay.makeKeyAndOrderFront(nil)
            activeWindows.append(overlay)
        }
    }

    private func showCaptureFlash() {
        guard UserDefaults.standard.object(forKey: "polishScreenFlash") as? Bool ?? true else { return }

        for screen in NSScreen.screens {
            let flash = NSWindow(
                contentRect: screen.frame,
                styleMask: .borderless,
                backing: .buffered,
                defer: false
            )
            flash.backgroundColor = .white
            flash.isOpaque = false
            flash.alphaValue = 0.22
            flash.ignoresMouseEvents = true
            flash.level = .screenSaver
            flash.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            flash.orderFrontRegardless()

            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.24
                flash.animator().alphaValue = 0
            } completionHandler: {
                flash.close()
            }
        }
    }

    @objc func captureFullScreen() {
        guard let img = runScreenCapture(arguments: ["-x"]) else { return }
        showCaptureFlash()
        handleCapturedImage(img)
    }

    @objc func captureArea() {
        guard let img = runScreenCapture(arguments: ["-i", "-x"]) else { return }
        showCaptureFlash()
        handleCapturedImage(img)
    }

    @objc func captureOCR() {
        guard let img = runScreenCapture(arguments: ["-i", "-x"]) else { return }
        showCaptureFlash()
        performOCR(on: img)
    }

    @objc func captureScrollingScreenshot() {
        guard let firstFrame = runScreenCapture(arguments: ["-i", "-x"]) else { return }
        var frames: [NSImage] = [firstFrame]

        let maxSteps = 8
        for _ in 0..<maxSteps {
            sendScrollDown(deltaY: -420)
            usleep(350_000)
            guard let nextFrame = runScreenCapture(arguments: ["-x"]) else { break }
            if imagesAreNearlyEqual(frames.last!, nextFrame) { break }
            frames.append(nextFrame)
        }

        let stitched = stitchVertically(images: frames) ?? firstFrame
        showCaptureFlash()
        handleCapturedImage(stitched)
    }

    @objc func scanQRCode() {
        guard let img = runScreenCapture(arguments: ["-i", "-x"]) else { return }
        showCaptureFlash()
        detectQRCode(in: img)
    }

    private func detectQRCode(in img: NSImage) {
        guard let tiff = img.tiffRepresentation,
              let cg = NSBitmapImageRep(data: tiff)?.cgImage else { return }

        let request = VNDetectBarcodesRequest { [weak self] req, _ in
            let payloads = (req.results as? [VNBarcodeObservation])?
                .compactMap { $0.payloadStringValue }
                .filter { !$0.isEmpty } ?? []

            DispatchQueue.main.async {
                guard let first = payloads.first else {
                    self?.showAlert(title: "No QR Code Found", message: "No readable QR code was detected in the selected region.")
                    return
                }
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(first, forType: .string)

                if let url = URL(string: first), let scheme = url.scheme?.lowercased(),
                   scheme == "http" || scheme == "https" {
                    NSWorkspace.shared.open(url)
                } else {
                    self?.showAlert(title: "QR Code Copied", message: first)
                }
            }
        }
        request.symbologies = [.qr]
        try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([request])
    }

    private func sendScrollDown(deltaY: Int32) {
        let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: deltaY, wheel2: 0, wheel3: 0)
        event?.post(tap: .cghidEventTap)
    }

    private func imagesAreNearlyEqual(_ a: NSImage, _ b: NSImage) -> Bool {
        guard let dataA = a.tiffRepresentation, let dataB = b.tiffRepresentation else { return false }
        return dataA == dataB
    }

    private func stitchVertically(images: [NSImage]) -> NSImage? {
        guard !images.isEmpty else { return nil }
        let width = images.map(\.size.width).max() ?? 0
        let totalHeight = images.reduce(0) { $0 + $1.size.height }
        guard width > 0, totalHeight > 0 else { return nil }

        let output = NSImage(size: NSSize(width: width, height: totalHeight))
        output.lockFocus()
        var currentY = totalHeight
        for img in images {
            currentY -= img.size.height
            img.draw(in: NSRect(x: 0, y: currentY, width: img.size.width, height: img.size.height))
        }
        output.unlockFocus()
        return output
    }

    private func performOCR(on img: NSImage) {
        guard let tiff = img.tiffRepresentation,
              let cg = NSBitmapImageRep(data: tiff)?.cgImage else { return }
        let req = VNRecognizeTextRequest { [weak self] req, _ in
            let text = (req.results as? [VNRecognizedTextObservation])?
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: "\n") ?? ""
            DispatchQueue.main.async {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(text, forType: .string)

                let behavior = UserDefaults.standard.integer(forKey: "ocrBehaviorIndex")
                if behavior == 1 {
                    self?.showAlert(title: "Recognized Text (Copied)", message: text.isEmpty ? "No text detected." : text)
                }
            }
        }
        let accurate = UserDefaults.standard.object(forKey: "accurateOCR") as? Bool ?? true
        req.recognitionLevel = accurate ? .accurate : .fast
        if #available(macOS 13.0, *) {
            let langIdx = UserDefaults.standard.integer(forKey: "ocrLanguageIndex")
            let langs: [[String]] = [[], ["en-US"], ["es-ES"], ["fr-FR"], ["de-DE"], ["ja-JP"]]
            if langIdx > 0 && langIdx < langs.count {
                req.recognitionLanguages = langs[langIdx]
            }
        }
        try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([req])
    }

    @objc private func clearHistory() {
        history.removeAll()
    }

    @objc func openSettings() {
        if settingsWindow == nil {
            settingsWindow = SettingsWindow { [weak self] enabled in
                self?.applyShortcutPreference(enabled)
            }
        }
        settingsWindow?.show()
    }

    @objc func editLast() { if let last = history.first { openEditor(last) } }
    @objc func pinLast() { if let last = history.first { openPinned(last) } }

    private func openEditor(_ img: NSImage) {
        let w = EditorWindow(image: img)
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        activeWindows.append(w)
    }

    private func openPinned(_ img: NSImage) {
        let w = PinWindow(image: img)
        w.makeKeyAndOrderFront(nil)
        activeWindows.append(w)
    }

    private func showAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .informational
        alert.runModal()
    }
}
