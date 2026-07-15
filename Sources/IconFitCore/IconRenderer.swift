import AppKit
import Foundation

public enum IconRendererError: LocalizedError {
    case unreadableImage(URL)
    case bitmapCreationFailed
    case emptyImage
    case pngEncodingFailed

    public var errorDescription: String? {
        switch self {
        case .unreadableImage(let url): "Could not read icon at \(url.path)."
        case .bitmapCreationFailed: "Could not create an RGBA bitmap."
        case .emptyImage: "The icon contains no visible pixels."
        case .pngEncodingFailed: "Could not encode the normalized icon as PNG."
        }
    }
}

public struct IconRenderer {
    public let canvasSize: Int
    public let alphaThreshold: UInt8

    public init(canvasSize: Int = 1024, alphaThreshold: UInt8 = 8) {
        self.canvasSize = canvasSize
        self.alphaThreshold = alphaThreshold
    }

    public func analyze(iconAt url: URL) throws -> IconAnalysis {
        let bitmap = try sourceBitmap(iconAt: url)
        return IconAnalysis(canvasSize: canvasSize, contentBounds: try visibleBounds(in: bitmap))
    }

    public func normalizedPNG(iconAt url: URL, targetOccupancy: Double = 0.83) throws -> Data {
        let target = min(max(targetOccupancy, 0.1), 1.0)
        let source = try sourceBitmap(iconAt: url)
        let bounds = try visibleBounds(in: source)
        let scale = min(1.0, target * Double(canvasSize) / Double(bounds.longestSide))

        guard let output = makeBitmap() else { throw IconRendererError.bitmapCreationFailed }
        let centerX = Double(bounds.x) + Double(bounds.width) / 2
        let centerY = Double(bounds.y) + Double(bounds.height) / 2
        let tx = Double(canvasSize) / 2 - centerX * scale
        let ty = Double(canvasSize) / 2 - centerY * scale

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: output)
        NSColor.clear.setFill()
        NSRect(x: 0, y: 0, width: canvasSize, height: canvasSize).fill()
        source.draw(in: NSRect(x: tx, y: ty, width: Double(canvasSize) * scale, height: Double(canvasSize) * scale))
        NSGraphicsContext.restoreGraphicsState()

        guard let data = output.representation(using: .png, properties: [:]) else {
            throw IconRendererError.pngEncodingFailed
        }
        return data
    }

    private func sourceBitmap(iconAt url: URL) throws -> NSBitmapImageRep {
        guard let image = NSImage(contentsOf: url) else { throw IconRendererError.unreadableImage(url) }
        guard let bitmap = makeBitmap() else { throw IconRendererError.bitmapCreationFailed }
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
        return bitmap
    }

    private func makeBitmap() -> NSBitmapImageRep? {
        NSBitmapImageRep(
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
        )
    }

    private func visibleBounds(in bitmap: NSBitmapImageRep) throws -> PixelBounds {
        guard let pixels = bitmap.bitmapData else { throw IconRendererError.bitmapCreationFailed }
        var minX = canvasSize
        var minY = canvasSize
        var maxX = -1
        var maxY = -1

        for y in 0..<canvasSize {
            for x in 0..<canvasSize {
                let alpha = pixels[y * bitmap.bytesPerRow + x * 4 + 3]
                if alpha > alphaThreshold {
                    minX = min(minX, x)
                    minY = min(minY, y)
                    maxX = max(maxX, x)
                    maxY = max(maxY, y)
                }
            }
        }
        guard maxX >= 0 else { throw IconRendererError.emptyImage }
        return PixelBounds(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }
}
