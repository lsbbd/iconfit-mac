import Foundation

public struct PixelBounds: Codable, Hashable, Sendable {
    public let x: Int
    public let y: Int
    public let width: Int
    public let height: Int

    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var longestSide: Int { max(width, height) }
}

public struct IconAnalysis: Codable, Hashable, Sendable {
    public let canvasSize: Int
    public let contentBounds: PixelBounds

    public init(canvasSize: Int, contentBounds: PixelBounds) {
        self.canvasSize = canvasSize
        self.contentBounds = contentBounds
    }

    public var occupancy: Double {
        Double(contentBounds.longestSide) / Double(canvasSize)
    }
}

public struct AppIconRecord: Identifiable, Hashable, Sendable {
    public let appURL: URL
    public let displayName: String
    public let bundleIdentifier: String?
    public let iconURL: URL
    public let analysis: IconAnalysis

    public init(appURL: URL, displayName: String, bundleIdentifier: String?, iconURL: URL, analysis: IconAnalysis) {
        self.appURL = appURL
        self.displayName = displayName
        self.bundleIdentifier = bundleIdentifier
        self.iconURL = iconURL
        self.analysis = analysis
    }

    public var id: String { appURL.path }
}

public struct ScanFailure: Hashable, Sendable {
    public let appURL: URL
    public let reason: String

    public init(appURL: URL, reason: String) {
        self.appURL = appURL
        self.reason = reason
    }
}

public struct ScanResult: Sendable {
    public let apps: [AppIconRecord]
    public let failures: [ScanFailure]

    public init(apps: [AppIconRecord], failures: [ScanFailure]) {
        self.apps = apps
        self.failures = failures
    }
}
