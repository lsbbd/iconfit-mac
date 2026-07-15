import AppKit
import CryptoKit
import Foundation

public struct AppliedIconChange: Codable, Hashable, Sendable {
    public let appPath: String
    public let displayName: String
    public let bundleIdentifier: String?
    public let sourceIconPath: String
    public let generatedIconPath: String
    public let originalOccupancy: Double
    public let targetOccupancy: Double
    public let appliedAt: Date
    public let appliedIconFingerprint: String
}

public struct ChangeManifest: Codable, Sendable {
    public let version: Int
    public let createdAt: Date
    public let changes: [AppliedIconChange]
}

public struct ApplyFailure: Sendable {
    public let app: AppIconRecord
    public let reason: String
}

public struct ApplyResult: Sendable {
    public let manifestURL: URL?
    public let applied: [AppliedIconChange]
    public let failures: [ApplyFailure]
}

public struct RestoreResult: Sendable {
    public let restored: [String]
    public let skipped: [String: String]
    public let failures: [String: String]
}

public enum IconCustomizationError: LocalizedError {
    case alreadyCustomized(String)
    case cannotCreateBackup(URL)
    case invalidManifest(URL)
    case cannotFingerprint(String)
    case iconChangedDuringApply(String)

    public var errorDescription: String? {
        switch self {
        case .alreadyCustomized(let name): "\(name) already has a custom icon; IconFit for Mac will not overwrite it."
        case .cannotCreateBackup(let url): "Could not create backup directory at \(url.path)."
        case .invalidManifest(let url): "Invalid IconFit for Mac manifest at \(url.path)."
        case .cannotFingerprint(let name): "Could not create a verifiable Finder custom icon for \(name)."
        case .iconChangedDuringApply(let name): "The custom icon for \(name) changed while IconFit for Mac was applying it. The current icon was left untouched."
        }
    }
}

public final class IconCustomizationService {
    public let stateDirectory: URL
    private let renderer: IconRenderer
    private let fileManager: FileManager

    public init(
        stateDirectory: URL = IconCustomizationService.defaultStateDirectory,
        renderer: IconRenderer = IconRenderer(),
        fileManager: FileManager = .default
    ) {
        self.stateDirectory = stateDirectory
        self.renderer = renderer
        self.fileManager = fileManager
    }

    public static var defaultStateDirectory: URL {
        let environment = ProcessInfo.processInfo.environment
        let home: URL
        if let sudoUser = environment["SUDO_USER"], !sudoUser.isEmpty, sudoUser != "root" {
            home = URL(fileURLWithPath: "/Users/\(sudoUser)", isDirectory: true)
        } else {
            home = FileManager.default.homeDirectoryForCurrentUser
        }
        return home
            .appendingPathComponent("Library/Application Support", isDirectory: true)
            .appendingPathComponent("IconFit", isDirectory: true)
    }

    public func apply(_ apps: [AppIconRecord], targetOccupancy: Double = 0.83) -> ApplyResult {
        let runDirectory = stateDirectory
            .appendingPathComponent("Runs", isDirectory: true)
            .appendingPathComponent(runIdentifier(), isDirectory: true)
        do {
            try fileManager.createDirectory(at: runDirectory, withIntermediateDirectories: true)
        } catch {
            return ApplyResult(
                manifestURL: nil,
                applied: [],
                failures: apps.map { ApplyFailure(app: $0, reason: IconCustomizationError.cannotCreateBackup(runDirectory).localizedDescription) }
            )
        }

        var changes: [AppliedIconChange] = []
        var failures: [ApplyFailure] = []
        for app in apps {
            do {
                if hasCustomIcon(appURL: app.appURL) {
                    throw IconCustomizationError.alreadyCustomized(app.displayName)
                }
                let fileName = safeFileName(app.bundleIdentifier ?? app.displayName) + ".png"
                let generatedURL = runDirectory.appendingPathComponent(fileName)
                let data = try renderer.normalizedPNG(iconAt: app.iconURL, targetOccupancy: targetOccupancy)
                try data.write(to: generatedURL, options: .atomic)
                guard let referenceImage = NSImage(data: data) else { throw IconRendererError.unreadableImage(generatedURL) }
                let expectedDisplayedFingerprint = try fingerprint(for: referenceImage, in: runDirectory, displayName: app.displayName)
                guard let targetImage = NSImage(data: data),
                      NSWorkspace.shared.setIcon(targetImage, forFile: app.appURL.path, options: []) else {
                    throw CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: app.appURL.path])
                }
                NSWorkspace.shared.noteFileSystemChanged(app.appURL.path)
                guard try displayedIconFingerprint(appURL: app.appURL) == expectedDisplayedFingerprint,
                      let ownershipFingerprint = try customIconFingerprint(appURL: app.appURL),
                      try customIconFingerprint(appURL: app.appURL) == ownershipFingerprint,
                      try displayedIconFingerprint(appURL: app.appURL) == expectedDisplayedFingerprint else {
                    throw IconCustomizationError.iconChangedDuringApply(app.displayName)
                }
                changes.append(AppliedIconChange(
                    appPath: app.appURL.path,
                    displayName: app.displayName,
                    bundleIdentifier: app.bundleIdentifier,
                    sourceIconPath: app.iconURL.path,
                    generatedIconPath: generatedURL.path,
                    originalOccupancy: app.analysis.occupancy,
                    targetOccupancy: targetOccupancy,
                    appliedAt: Date(),
                    appliedIconFingerprint: ownershipFingerprint
                ))
            } catch {
                failures.append(ApplyFailure(app: app, reason: error.localizedDescription))
            }
        }

        guard !changes.isEmpty else { return ApplyResult(manifestURL: nil, applied: [], failures: failures) }
        let manifestURL = runDirectory.appendingPathComponent("manifest.json")
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(ChangeManifest(version: 2, createdAt: Date(), changes: changes))
                .write(to: manifestURL, options: .atomic)
            updateLatestManifest(manifestURL)
            return ApplyResult(manifestURL: manifestURL, applied: changes, failures: failures)
        } catch {
            for change in changes { _ = removeIconIfOwned(by: change) }
            return ApplyResult(manifestURL: nil, applied: [], failures: apps.map { ApplyFailure(app: $0, reason: error.localizedDescription) })
        }
    }

    public func restore(manifestAt url: URL) throws -> RestoreResult {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let manifest = try? decoder.decode(ChangeManifest.self, from: Data(contentsOf: url)), manifest.version == 2 else {
            throw IconCustomizationError.invalidManifest(url)
        }
        var restored: [String] = []
        var skipped: [String: String] = [:]
        var failures: [String: String] = [:]
        for change in manifest.changes {
            switch removeIconIfOwned(by: change) {
            case .removed:
                restored.append(change.displayName)
            case .missing:
                skipped[change.displayName] = "No custom icon is currently present; nothing was changed."
            case .different:
                skipped[change.displayName] = "The current custom icon was not created by this IconFit for Mac run; it was preserved."
            case .failed:
                failures[change.displayName] = "Permission denied or the application no longer exists."
            }
        }
        return RestoreResult(restored: restored, skipped: skipped, failures: failures)
    }

    public var latestManifestURL: URL? {
        let pointer = stateDirectory.appendingPathComponent("latest-manifest.txt")
        guard let path = try? String(contentsOf: pointer, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
              !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path)
    }

    public func hasCustomIcon(appURL: URL) -> Bool {
        fileManager.fileExists(atPath: appURL.appendingPathComponent("Icon\r").path)
    }

    func customIconFingerprint(appURL: URL) throws -> String? {
        let iconFile = appURL.appendingPathComponent("Icon\r")
        guard fileManager.fileExists(atPath: iconFile.path) else { return nil }
        let resourceFork = URL(fileURLWithPath: iconFile.path + "/..namedfork/rsrc")
        let data = try Data(contentsOf: resourceFork)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    func displayedIconFingerprint(appURL: URL, canvasSize: Int = 512) throws -> String {
        let image = NSWorkspace.shared.icon(forFile: appURL.path)
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: canvasSize,
            pixelsHigh: canvasSize,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ), let pixels = bitmap.bitmapData else {
            throw IconRendererError.bitmapCreationFailed
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSColor.clear.setFill()
        NSRect(x: 0, y: 0, width: canvasSize, height: canvasSize).fill()
        image.draw(
            in: NSRect(x: 0, y: 0, width: canvasSize, height: canvasSize),
            from: .zero,
            operation: .copy,
            fraction: 1
        )
        NSGraphicsContext.restoreGraphicsState()
        let data = Data(bytes: pixels, count: bitmap.bytesPerRow * bitmap.pixelsHigh)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func fingerprint(for image: NSImage, in runDirectory: URL, displayName: String) throws -> String {
        let fixture = runDirectory.appendingPathComponent(".fingerprint-" + UUID().uuidString + ".app", isDirectory: true)
        try fileManager.createDirectory(
            at: fixture.appendingPathComponent("Contents", isDirectory: true),
            withIntermediateDirectories: true
        )
        defer { try? fileManager.removeItem(at: fixture) }
        guard NSWorkspace.shared.setIcon(image, forFile: fixture.path, options: []) else {
            throw IconCustomizationError.cannotFingerprint(displayName)
        }
        return try displayedIconFingerprint(appURL: fixture)
    }

    private enum RemovalOutcome {
        case removed
        case missing
        case different
        case failed
    }

    private func removeIconIfOwned(by change: AppliedIconChange) -> RemovalOutcome {
        let appURL = URL(fileURLWithPath: change.appPath, isDirectory: true)
        let currentFingerprint: String?
        do {
            currentFingerprint = try customIconFingerprint(appURL: appURL)
        } catch {
            return .failed
        }
        guard let currentFingerprint else { return .missing }
        guard currentFingerprint == change.appliedIconFingerprint else { return .different }
        guard NSWorkspace.shared.setIcon(nil, forFile: change.appPath, options: []) else { return .failed }
        NSWorkspace.shared.noteFileSystemChanged(change.appPath)
        return .removed
    }

    private func updateLatestManifest(_ url: URL) {
        let pointer = stateDirectory.appendingPathComponent("latest-manifest.txt")
        try? (url.path + "\n").write(to: pointer, atomically: true, encoding: .utf8)
    }

    private func runIdentifier() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: Date()) + "-" + UUID().uuidString.prefix(8)
    }

    private func safeFileName(_ value: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        let scalars = value.unicodeScalars.map { allowed.contains($0) ? Character(String($0)) : "-" }
        return String(scalars)
    }
}
