import Cocoa
import ImageIO
import UniformTypeIdentifiers

struct OutputSettings {
    enum SaveMode: Int {
        case clipboardOnly
        case diskOnly
        case clipboardAndDisk

        var includesClipboard: Bool {
            self == .clipboardOnly || self == .clipboardAndDisk
        }

        var includesDisk: Bool {
            self == .diskOnly || self == .clipboardAndDisk
        }
    }

    enum ImageFormat: Int {
        case png
        case jpeg
        case heic

        var fileExtension: String {
            switch self {
            case .png: return "png"
            case .jpeg: return "jpg"
            case .heic: return "heic"
            }
        }

        var contentType: UTType {
            switch self {
            case .png: return .png
            case .jpeg: return .jpeg
            case .heic: return .heic
            }
        }
    }

    enum OutputError: LocalizedError {
        case imageEncodingFailed

        var errorDescription: String? {
            switch self {
            case .imageEncodingFailed:
                return "SnapFlow couldn't encode the image using the selected format."
            }
        }
    }

    private static let defaultFilenamePattern = "{app} - {time}, {date}"

    let saveMode: SaveMode
    let imageFormat: ImageFormat
    let jpegQuality: Double
    let folderURL: URL
    private let filenamePattern: String

    init(userDefaults: UserDefaults = .standard) {
        saveMode = SaveMode(rawValue: userDefaults.integer(forKey: "saveModeIndex")) ?? .clipboardOnly
        imageFormat = ImageFormat(rawValue: userDefaults.integer(forKey: "imageFormatIndex")) ?? .png
        jpegQuality = min(1.0, max(0.3, userDefaults.object(forKey: "jpegQuality") as? Double ?? 0.9))

        let folderPath = userDefaults.string(forKey: "saveFolderPath")
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop").path
        folderURL = URL(fileURLWithPath: (folderPath as NSString).expandingTildeInPath, isDirectory: true)
        filenamePattern = userDefaults.string(forKey: "filenamePattern") ?? Self.defaultFilenamePattern
    }

    func suggestedFilename(date: Date = Date(), appName: String = Self.resolvedAppName()) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let dateText = formatter.string(from: date)
        formatter.dateFormat = "HH.mm.ss"
        let timeText = formatter.string(from: date)

        let rendered = filenamePattern
            .replacingOccurrences(of: "{app}", with: appName)
            .replacingOccurrences(of: "{date}", with: dateText)
            .replacingOccurrences(of: "{time}", with: timeText)
        let safeName = rendered
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let baseName = safeName.isEmpty ? "SnapFlow" : safeName
        let initialName = "\(baseName).\(imageFormat.fileExtension)"
        var candidate = initialName
        var suffix = 2

        while FileManager.default.fileExists(atPath: folderURL.appendingPathComponent(candidate).path) {
            candidate = "\(baseName) (\(suffix)).\(imageFormat.fileExtension)"
            suffix += 1
        }
        return candidate
    }

    func encodedData(for image: NSImage) throws -> Data {
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else {
            throw OutputError.imageEncodingFailed
        }

        switch imageFormat {
        case .png:
            guard let data = bitmap.representation(using: .png, properties: [:]) else {
                throw OutputError.imageEncodingFailed
            }
            return data
        case .jpeg:
            guard let data = bitmap.representation(
                using: .jpeg,
                properties: [.compressionFactor: jpegQuality]
            ) else {
                throw OutputError.imageEncodingFailed
            }
            return data
        case .heic:
            guard let cgImage = bitmap.cgImage else {
                throw OutputError.imageEncodingFailed
            }
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(
                data as CFMutableData,
                "public.heic" as CFString,
                1,
                nil
            ) else {
                throw OutputError.imageEncodingFailed
            }
            CGImageDestinationAddImage(destination, cgImage, nil)
            guard CGImageDestinationFinalize(destination) else {
                throw OutputError.imageEncodingFailed
            }
            return data as Data
        }
    }

    @discardableResult
    func save(_ image: NSImage) throws -> URL {
        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        let url = folderURL.appendingPathComponent(suggestedFilename())
        try encodedData(for: image).write(to: url, options: .atomic)
        return url
    }

    private static func resolvedAppName() -> String {
        if let displayName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String,
           !displayName.isEmpty {
            return displayName
        }
        return "SnapFlow"
    }
}
