import AppKit
import XCTest
@testable import IconFitCore

final class IconFitCoreTests: XCTestCase {
    func testOccupancyUsesLongestVisibleSide() {
        let analysis = IconAnalysis(
            canvasSize: 512,
            contentBounds: PixelBounds(x: 40, y: 80, width: 425, height: 320)
        )
        XCTAssertEqual(analysis.occupancy, 425.0 / 512.0, accuracy: 0.000_001)
    }

    func testUnresolvedDeclarationDoesNotUseUnrelatedICNS() throws {
        let fixture = try makeAppFixture(
            info: ["CFBundleName": "Asset App", "CFBundleIconName": "AppIcon"],
            resourceNames: ["Document.icns"]
        )
        defer { try? FileManager.default.removeItem(at: fixture.root) }

        let result = AppScanner().scan(roots: [fixture.root])

        XCTAssertTrue(result.apps.isEmpty)
        XCTAssertEqual(result.failures.count, 1)
        XCTAssertTrue(result.failures[0].reason.contains("cannot resolve safely"))
    }

    func testMissingDeclarationDoesNotUseUnrelatedICNS() throws {
        let fixture = try makeAppFixture(
            info: ["CFBundleName": "Undeclared App"],
            resourceNames: ["Document.icns"]
        )
        defer { try? FileManager.default.removeItem(at: fixture.root) }

        let result = AppScanner().scan(roots: [fixture.root])

        XCTAssertTrue(result.apps.isEmpty)
        XCTAssertEqual(result.failures.count, 1)
        XCTAssertTrue(result.failures[0].reason.contains("does not explicitly declare"))
    }

    func testRestorePreservesNewerCustomIcon() throws {
        let fixture = try makeAppFixture(info: ["CFBundleName": "Restore App"], resourceNames: [])
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let state = fixture.root.appendingPathComponent("State", isDirectory: true)
        let service = IconCustomizationService(stateDirectory: state)
        let firstImage = solidImage(.systemBlue)
        let newerImage = solidImage(.systemRed)
        XCTAssertTrue(NSWorkspace.shared.setIcon(firstImage, forFile: fixture.app.path, options: []))
        let recordedFingerprint = try XCTUnwrap(service.customIconFingerprint(appURL: fixture.app))
        XCTAssertTrue(NSWorkspace.shared.setIcon(newerImage, forFile: fixture.app.path, options: []))
        let newerFingerprint = try XCTUnwrap(service.customIconFingerprint(appURL: fixture.app))
        XCTAssertNotEqual(recordedFingerprint, newerFingerprint)

        let manifest = ChangeManifest(version: 2, createdAt: Date(), changes: [
            AppliedIconChange(
                appPath: fixture.app.path,
                displayName: "Restore App",
                bundleIdentifier: "test.restore",
                sourceIconPath: "/tmp/source.icns",
                generatedIconPath: "/tmp/generated.png",
                originalOccupancy: 1,
                targetOccupancy: 0.83,
                appliedAt: Date(),
                appliedIconFingerprint: recordedFingerprint
            )
        ])
        let manifestURL = fixture.root.appendingPathComponent("manifest.json")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(manifest).write(to: manifestURL)

        let result = try service.restore(manifestAt: manifestURL)

        XCTAssertTrue(result.restored.isEmpty)
        XCTAssertNotNil(result.skipped["Restore App"])
        XCTAssertEqual(try service.customIconFingerprint(appURL: fixture.app), newerFingerprint)
    }

    func testRestoreRemovesMatchingIcon() throws {
        let fixture = try makeAppFixture(info: ["CFBundleName": "Matching App"], resourceNames: [])
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let service = IconCustomizationService(stateDirectory: fixture.root.appendingPathComponent("State"))
        XCTAssertTrue(NSWorkspace.shared.setIcon(solidImage(.systemBlue), forFile: fixture.app.path, options: []))
        let fingerprint = try XCTUnwrap(service.customIconFingerprint(appURL: fixture.app))
        let manifestURL = try writeManifest(
            change: AppliedIconChange(
                appPath: fixture.app.path,
                displayName: "Matching App",
                bundleIdentifier: "test.matching",
                sourceIconPath: "/tmp/source.icns",
                generatedIconPath: "/tmp/generated.png",
                originalOccupancy: 1,
                targetOccupancy: 0.83,
                appliedAt: Date(),
                appliedIconFingerprint: fingerprint
            ),
            under: fixture.root
        )

        let result = try service.restore(manifestAt: manifestURL)

        XCTAssertEqual(result.restored, ["Matching App"])
        XCTAssertTrue(result.skipped.isEmpty)
        XCTAssertFalse(service.hasCustomIcon(appURL: fixture.app))
    }

    private func makeAppFixture(info: [String: Any], resourceNames: [String]) throws -> (root: URL, app: URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let app = root.appendingPathComponent("Fixture.app", isDirectory: true)
        let contents = app.appendingPathComponent("Contents", isDirectory: true)
        let resources = contents.appendingPathComponent("Resources", isDirectory: true)
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try plist.write(to: contents.appendingPathComponent("Info.plist"))
        for name in resourceNames {
            try Data("not an icon".utf8).write(to: resources.appendingPathComponent(name))
        }
        return (root, app)
    }

    private func solidImage(_ color: NSColor) -> NSImage {
        let image = NSImage(size: NSSize(width: 64, height: 64))
        image.lockFocus()
        color.setFill()
        NSRect(x: 0, y: 0, width: 64, height: 64).fill()
        image.unlockFocus()
        return image
    }

    private func writeManifest(change: AppliedIconChange, under root: URL) throws -> URL {
        let url = root.appendingPathComponent("matching-manifest.json")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(ChangeManifest(version: 2, createdAt: Date(), changes: [change])).write(to: url)
        return url
    }
}
