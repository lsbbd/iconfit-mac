import Foundation
import IconFitCore

private func usage() {
    print("""
    IconFit for Mac — detect visually oversized macOS app icons

    Usage:
      iconfit scan [--threshold 0.90] [directory ...]
      iconfit measure <image-or-icon>
      iconfit render <source.icns> <output.png> [--target 0.83]
      iconfit apply [--threshold 0.90] [--target 0.83] --yes
      iconfit restore [manifest.json|--latest] --yes
    """)
}

let arguments = Array(CommandLine.arguments.dropFirst())
guard let command = arguments.first else {
    usage()
    exit(0)
}

switch command {
case "scan":
    var threshold = 0.90
    var roots: [URL] = []
    var index = 1
    while index < arguments.count {
        if arguments[index] == "--threshold", index + 1 < arguments.count {
            threshold = Double(arguments[index + 1]) ?? threshold
            index += 2
        } else if arguments[index] == "--verbose" {
            index += 1
        } else {
            roots.append(URL(fileURLWithPath: arguments[index], isDirectory: true))
            index += 1
        }
    }
    let result = AppScanner().scan(roots: roots.isEmpty ? AppScanner.defaultRoots : roots)
    let candidates = result.apps.filter { $0.analysis.occupancy > threshold }
    for app in candidates {
        print(String(format: "%6.1f%%  %@  %@", app.analysis.occupancy * 100, app.displayName, app.appURL.path))
    }
    print("\n\(candidates.count) candidate(s), \(result.apps.count) icon(s) analyzed, \(result.failures.count) skipped.")
    if arguments.contains("--verbose") {
        for failure in result.failures {
            fputs("Skipped  \(failure.appURL.path): \(failure.reason)\n", stderr)
        }
    }

case "render":
    guard arguments.count >= 3 else { usage(); exit(2) }
    var target = 0.83
    if let targetIndex = arguments.firstIndex(of: "--target"), targetIndex + 1 < arguments.count {
        target = Double(arguments[targetIndex + 1]) ?? target
    }
    do {
        let data = try IconRenderer().normalizedPNG(
            iconAt: URL(fileURLWithPath: arguments[1]),
            targetOccupancy: target
        )
        try data.write(to: URL(fileURLWithPath: arguments[2]))
        print("Wrote \(arguments[2])")
    } catch {
        fputs("iconfit: \(error.localizedDescription)\n", stderr)
        exit(1)
    }

case "measure":
    guard arguments.count == 2 else { usage(); exit(2) }
    do {
        let analysis = try IconRenderer().analyze(iconAt: URL(fileURLWithPath: arguments[1]))
        print(String(format: "%.2f%%", analysis.occupancy * 100))
    } catch {
        fputs("iconfit: \(error.localizedDescription)\n", stderr)
        exit(1)
    }

case "apply":
    guard arguments.contains("--yes") else {
        fputs("iconfit: apply changes Finder metadata; pass --yes after reviewing with 'iconfit scan'.\n", stderr)
        exit(2)
    }
    func option(_ name: String, fallback: Double) -> Double {
        guard let i = arguments.firstIndex(of: name), i + 1 < arguments.count else { return fallback }
        return Double(arguments[i + 1]) ?? fallback
    }
    let threshold = option("--threshold", fallback: 0.90)
    let target = option("--target", fallback: 0.83)
    let scan = AppScanner().scan()
    let candidates = scan.apps.filter { $0.analysis.occupancy > threshold }
    let result = IconCustomizationService().apply(candidates, targetOccupancy: target)
    for change in result.applied { print("Applied  \(change.displayName)") }
    for failure in result.failures { fputs("Failed   \(failure.app.displayName): \(failure.reason)\n", stderr) }
    if let manifest = result.manifestURL { print("Manifest \(manifest.path)") }
    if !result.failures.isEmpty {
        fputs("If failures are permission-related, review the list and rerun with sudo.\n", stderr)
        exit(1)
    }

case "restore":
    guard arguments.contains("--yes") else {
        fputs("iconfit: pass --yes to confirm restoring the recorded bundle icons.\n", stderr)
        exit(2)
    }
    let service = IconCustomizationService()
    let explicit = arguments.dropFirst().first { !$0.hasPrefix("--") }
    let manifestURL = explicit.map { URL(fileURLWithPath: $0) } ?? service.latestManifestURL
    guard let manifestURL else {
        fputs("iconfit: no manifest supplied and no latest manifest was found.\n", stderr)
        exit(1)
    }
    do {
        let result = try service.restore(manifestAt: manifestURL)
        for name in result.restored { print("Restored \(name)") }
        for (name, reason) in result.skipped { print("Skipped  \(name): \(reason)") }
        for (name, reason) in result.failures { fputs("Failed   \(name): \(reason)\n", stderr) }
        if !result.failures.isEmpty { exit(1) }
    } catch {
        fputs("iconfit: \(error.localizedDescription)\n", stderr)
        exit(1)
    }

case "help", "--help", "-h":
    usage()
default:
    fputs("iconfit: unknown command '\(command)'\n", stderr)
    usage()
    exit(2)
}
