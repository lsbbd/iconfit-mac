import AppKit
import IconFitCore
import SwiftUI

final class AppModel: ObservableObject {
    @Published var apps: [AppIconRecord] = []
    @Published var selection: AppIconRecord?
    @Published var isScanning = false
    @Published var errorMessage: String?
    @Published var threshold = 0.90
    @Published var target = 0.83
    @Published var statusMessage: String?

    func scan() {
        isScanning = true
        errorMessage = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let result = AppScanner().scan()
            DispatchQueue.main.async {
                self.apps = result.apps
                self.selection = result.apps.first(where: { $0.analysis.occupancy > self.threshold })
                self.isScanning = false
                if !result.failures.isEmpty {
                    self.errorMessage = "Analyzed \(result.apps.count) icons; skipped \(result.failures.count) unsupported apps."
                }
            }
        }
    }

    func applySelected() {
        guard let selection else { return }
        let result = IconCustomizationService().apply([selection], targetOccupancy: target)
        if let change = result.applied.first {
            statusMessage = "Normalized \(change.displayName). A recovery manifest was saved."
        } else {
            statusMessage = result.failures.first?.reason ?? "The icon could not be applied."
        }
    }

    func restoreLatest() {
        let service = IconCustomizationService()
        guard let manifest = service.latestManifestURL else {
            statusMessage = "No IconFit for Mac recovery manifest was found."
            return
        }
        do {
            let result = try service.restore(manifestAt: manifest)
            statusMessage = result.failures.isEmpty
                ? "Restored \(result.restored.count) icon(s); safely skipped \(result.skipped.count)."
                : "Restored \(result.restored.count); skipped \(result.skipped.count); \(result.failures.count) failed."
            scan()
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}

struct ContentView: View {
    @StateObject private var model = AppModel()
    @State private var confirmApply = false
    @State private var confirmRestore = false

    private var candidates: [AppIconRecord] {
        model.apps.filter { $0.analysis.occupancy > model.threshold }
    }

    var body: some View {
        NavigationSplitView {
            List(candidates, selection: $model.selection) { app in
                HStack(spacing: 12) {
                    Image(nsImage: NSImage(contentsOf: app.iconURL) ?? NSImage())
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 38, height: 38)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.displayName)
                        Text(app.analysis.occupancy, format: .percent.precision(.fractionLength(1)))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tag(app)
            }
            .navigationTitle("Oversized Icons")
            .overlay {
                if model.isScanning { ProgressView("Scanning applications…") }
                else if candidates.isEmpty { EmptyState(title: "No candidates", systemImage: "checkmark.circle") }
            }
        } detail: {
            if let app = model.selection {
                IconComparisonView(app: app, target: $model.target) { confirmApply = true }
            } else {
                EmptyState(title: "Select an icon", systemImage: "app.dashed")
            }
        }
        .safeAreaInset(edge: .top) {
            HStack {
                Text("Candidate >")
                    .foregroundStyle(.secondary)
                Slider(value: $model.threshold, in: 0.80...1.0, step: 0.01)
                    .frame(width: 110)
                Text(model.threshold, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
                    .frame(width: 38)
                Button("Scan", systemImage: "arrow.clockwise") { model.scan() }
                    .disabled(model.isScanning)
                Button("Restore Latest", systemImage: "arrow.uturn.backward") { confirmRestore = true }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(.bar)
        }
        .safeAreaInset(edge: .bottom) {
            if let message = model.errorMessage {
                Text(message).font(.caption).foregroundStyle(.secondary).padding(8)
            }
        }
        .task { model.scan() }
        .alert("Normalize this icon?", isPresented: $confirmApply) {
            Button("Cancel", role: .cancel) {}
            Button("Normalize") { model.applySelected() }
        } message: {
            Text("IconFit for Mac will add a reversible Finder custom icon. It will not replace the app's bundled icon resource.")
        }
        .alert("Restore the latest IconFit for Mac changes?", isPresented: $confirmRestore) {
            Button("Cancel", role: .cancel) {}
            Button("Restore", role: .destructive) { model.restoreLatest() }
        }
        .alert("IconFit for Mac", isPresented: Binding(
            get: { model.statusMessage != nil },
            set: { if !$0 { model.statusMessage = nil } }
        )) {
            Button("OK") { model.statusMessage = nil }
        } message: {
            Text(model.statusMessage ?? "")
        }
    }
}

struct EmptyState: View {
    let title: String
    let systemImage: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage).font(.system(size: 36)).foregroundStyle(.secondary)
            Text(title).font(.headline).foregroundStyle(.secondary)
        }
    }
}

struct IconComparisonView: View {
    let app: AppIconRecord
    @Binding var target: Double
    let onApply: () -> Void

    private var normalizedImage: NSImage? {
        guard let data = try? IconRenderer().normalizedPNG(iconAt: app.iconURL, targetOccupancy: target) else { return nil }
        return NSImage(data: data)
    }

    var body: some View {
        VStack(spacing: 28) {
            Text(app.displayName).font(.title2.weight(.semibold))
            HStack(spacing: 48) {
                preview(title: "Original", image: NSImage(contentsOf: app.iconURL))
                Image(systemName: "arrow.right").font(.title).foregroundStyle(.secondary)
                preview(title: "Normalized", image: normalizedImage)
            }
            HStack {
                Text("Target size")
                Slider(value: $target, in: 0.70...0.90, step: 0.01).frame(width: 220)
                Text(target, format: .percent.precision(.fractionLength(0))).monospacedDigit()
            }
            Button("Normalize This Icon", systemImage: "arrow.down.right.and.arrow.up.left") { onApply() }
                .buttonStyle(.borderedProminent)
            Text("Apps that already have a custom icon are skipped to preserve user changes.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(40)
    }

    private func preview(title: String, image: NSImage?) -> some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 18).fill(.quaternary)
                if let image {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fit).padding(20)
                }
            }
            .frame(width: 240, height: 240)
            Text(title).foregroundStyle(.secondary)
        }
    }
}
