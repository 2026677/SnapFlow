import Cocoa

enum AppearanceMode: String {
    case system
    case light
    case dark

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

enum Theme {
    static var currentAppearanceMode: AppearanceMode {
        let raw = UserDefaults.standard.string(forKey: "appearanceMode") ?? AppearanceMode.system.rawValue
        return AppearanceMode(rawValue: raw) ?? .system
    }

    static var borderColor: NSColor {
        cardBorderColor()
    }

    static var subtleHighlight: NSColor {
        switch currentAppearanceMode {
        case .dark:
            return NSColor.white.withAlphaComponent(0.16)
        case .light, .system:
            return NSColor.black.withAlphaComponent(0.08)
        }
    }

    static func applyAppearanceMode(_ mode: AppearanceMode, to window: NSWindow? = nil) {
        UserDefaults.standard.set(mode.rawValue, forKey: "appearanceMode")
        NSApp.appearance = mode.nsAppearance
        window?.appearance = mode.nsAppearance
        window?.contentView?.appearance = mode.nsAppearance
    }

    static func makeStudioGradient() -> NSGradient {
        let mode = currentAppearanceMode
        let colors: [NSColor]
        switch mode {
        case .dark:
            colors = [
                NSColor(calibratedRed: 0.11, green: 0.13, blue: 0.19, alpha: 1.0),
                NSColor(calibratedRed: 0.18, green: 0.16, blue: 0.28, alpha: 1.0),
                NSColor(calibratedRed: 0.10, green: 0.21, blue: 0.27, alpha: 1.0)
            ]
        case .light, .system:
            colors = [
                NSColor(calibratedRed: 0.89, green: 0.92, blue: 0.99, alpha: 1.0),
                NSColor(calibratedRed: 0.93, green: 0.89, blue: 0.98, alpha: 1.0),
                NSColor(calibratedRed: 0.86, green: 0.95, blue: 0.97, alpha: 1.0)
            ]
        }
        return NSGradient(colors: colors) ?? NSGradient(starting: .windowBackgroundColor, ending: .controlBackgroundColor)!
    }

    static func makeGlassView(
        frame: NSRect,
        radius: CGFloat = 14,
        material: NSVisualEffectView.Material = .hudWindow,
        mode: AppearanceMode? = nil
    ) -> NSVisualEffectView {
        let effectiveMode = mode ?? currentAppearanceMode
        let view = NSVisualEffectView(frame: frame)
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = radius
        view.layer?.masksToBounds = true

        let forcedAppearance: NSAppearance?
        switch effectiveMode {
        case .system, .light:
            forcedAppearance = NSAppearance(named: .aqua)
        case .dark:
            forcedAppearance = NSAppearance(named: .darkAqua)
        }
        view.appearance = forcedAppearance
        view.layer?.backgroundColor = glassTintColor(for: effectiveMode).cgColor
        return view
    }

    static func glassTintColor(for mode: AppearanceMode? = nil) -> NSColor {
        let effectiveMode = mode ?? currentAppearanceMode
        switch effectiveMode {
        case .dark:
            return NSColor(calibratedWhite: 0.10, alpha: 0.72)
        case .light, .system:
            return NSColor(calibratedWhite: 0.97, alpha: 0.76)
        }
    }

    static func cardBorderColor(for mode: AppearanceMode? = nil) -> NSColor {
        let effectiveMode = mode ?? currentAppearanceMode
        switch effectiveMode {
        case .dark:
            return NSColor.white.withAlphaComponent(0.14)
        case .light, .system:
            return NSColor.black.withAlphaComponent(0.09)
        }
    }

    static func makeSymbolButton(
        symbol: String,
        title: String = "",
        tooltip: String,
        target: AnyObject?,
        action: Selector
    ) -> NSButton {
        let button = NSButton(title: title.isEmpty ? "" : " \(title)", target: target, action: action)
        button.bezelStyle = .recessed
        button.isBordered = false
        button.toolTip = tooltip
        button.font = .systemFont(ofSize: 12, weight: .medium)
        button.wantsLayer = true
        button.layer?.cornerRadius = 7
        button.translatesAutoresizingMaskIntoConstraints = false

        let config = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .medium)
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: title.isEmpty ? tooltip : title)?
            .withSymbolConfiguration(config) {
            button.image = image
            button.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        }
        return button
    }
}
