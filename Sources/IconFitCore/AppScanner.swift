import Foundation

public enum AppScannerError: LocalizedError {
    case missingIconDeclaration(String)
    case unresolvedIconDeclaration(String, [String])

    public var errorDescription: String? {
        switch self {
        case .missingIconDeclaration(let appName):
            "\(appName) does not explicitly declare a supported application icon."
        case .unresolvedIconDeclaration(let appName, let declarations):
            "\(appName) declares an icon that IconFit for Mac cannot resolve safely: \(declarations.joined(separator: ", "))."
        }
    }
}

public struct AppScanner {
    private let fileManager: FileManager
    private let renderer: IconRenderer

    public init(fileManager: FileManager = .default, renderer: IconRenderer = IconRenderer()) {
        self.fileManager = fileManager
        self.renderer = renderer
    }

    public static var defaultRoots: [URL] {
        var roots = [URL(fileURLWithPath: "/Applications", isDirectory: true)]
        let userApps = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        if FileManager.default.fileExists(atPath: userApps.path) { roots.append(userApps) }
        return roots
    }

    public func scan(roots: [URL] = AppScanner.defaultRoots) -> ScanResult {
        var records: [AppIconRecord] = []
        var failures: [ScanFailure] = []

        for appURL in discoverApps(in: roots) {
            do {
                records.append(try record(for: appURL))
            } catch {
                failures.append(ScanFailure(appURL: appURL, reason: error.localizedDescription))
            }
        }
        records.sort { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
        return ScanResult(apps: records, failures: failures)
    }

    private func discoverApps(in roots: [URL]) -> [URL] {
        var apps: [URL] = []
        for root in roots {
            guard let enumerator = fileManager.enumerator(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }
            for case let url as URL in enumerator where url.pathExtension.lowercased() == "app" {
                apps.append(url)
                enumerator.skipDescendants()
            }
        }
        return apps
    }

    private func record(for appURL: URL) throws -> AppIconRecord {
        let infoURL = appURL.appendingPathComponent("Contents/Info.plist")
        let data = try Data(contentsOf: infoURL)
        guard let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let name = (info["CFBundleDisplayName"] as? String)
            ?? (info["CFBundleName"] as? String)
            ?? appURL.deletingPathExtension().lastPathComponent
        let iconURL = try resolveIconURL(appURL: appURL, info: info)
        return AppIconRecord(
            appURL: appURL,
            displayName: name,
            bundleIdentifier: info["CFBundleIdentifier"] as? String,
            iconURL: iconURL,
            analysis: try renderer.analyze(iconAt: iconURL)
        )
    }

    private func resolveIconURL(appURL: URL, info: [String: Any]) throws -> URL {
        let resources = appURL.appendingPathComponent("Contents/Resources", isDirectory: true)
        let appName = (info["CFBundleDisplayName"] as? String)
            ?? (info["CFBundleName"] as? String)
            ?? appURL.lastPathComponent
        var declarations: [String] = []
        for key in ["CFBundleIconFile", "CFBundleIconName"] {
            if let value = info[key] as? String, !value.isEmpty, !declarations.contains(value) {
                declarations.append(value)
            }
        }
        if let values = info["CFBundleIconFiles"] as? [String] {
            for value in values where !value.isEmpty && !declarations.contains(value) {
                declarations.append(value)
            }
        }
        guard !declarations.isEmpty else { throw AppScannerError.missingIconDeclaration(appName) }

        for declaration in declarations {
            var fileNames: [String]
            if URL(fileURLWithPath: declaration).pathExtension.isEmpty {
                fileNames = [declaration + ".icns", declaration]
            } else {
                fileNames = [declaration]
            }
            for fileName in fileNames {
                let declared = resources.appendingPathComponent(fileName)
                if fileManager.fileExists(atPath: declared.path) { return declared }
            }
        }
        throw AppScannerError.unresolvedIconDeclaration(appName, declarations)
    }
}
