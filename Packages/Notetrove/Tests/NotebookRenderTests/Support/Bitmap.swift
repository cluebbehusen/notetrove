import CoreGraphics
import PencilKit
import Testing

@testable import NotebookRender

/// The pixels of an image on white paper, as gray values.
struct Bitmap {
    let pixels: [UInt8]

    init(_ image: CGImage) throws {
        var pixels = [UInt8](repeating: 255, count: image.width * image.height)
        try pixels.withUnsafeMutableBytes { buffer in
            let context = try #require(
                CGContext(
                    data: buffer.baseAddress,
                    width: image.width,
                    height: image.height,
                    bitsPerComponent: 8,
                    bytesPerRow: image.width,
                    space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGImageAlphaInfo.none.rawValue
                )
            )
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        self.pixels = pixels
    }

    @InkRendering init(_ drawing: PKDrawing, size: CGSize, scale: CGFloat = 2) throws {
        try self.init(
            try #require(drawing.cgImage(from: CGRect(origin: .zero, size: size), scale: scale, isDark: false))
        )
    }
}
