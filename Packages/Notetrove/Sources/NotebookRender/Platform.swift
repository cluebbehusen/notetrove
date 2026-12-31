#if canImport(UIKit)
    public import UIKit

    public typealias PlatformColor = UIColor
    typealias PlatformPath = UIBezierPath
#else
    public import AppKit

    public typealias PlatformColor = NSColor
    typealias PlatformPath = NSBezierPath
#endif

public import NotebookFormat
import PencilKit

extension PageColor {
    public init(_ color: PlatformColor) {
        self.init(color.cgColor)
    }

    /// Black if the color can't be expressed in sRGB, such as a pattern.
    init(_ color: CGColor) {
        let space = CGColorSpace(name: CGColorSpace.sRGB)
        let converted = space.flatMap { color.converted(to: $0, intent: .defaultIntent, options: nil) }
        guard let components = converted?.components, components.count == 4 else {
            self = .black
            return
        }
        self.init(
            rgba: components.reduce(0) { value, component in
                value << 8 | UInt32((min(max(component, 0), 1) * 255).rounded())
            }
        )
    }

    /// How ink of this color looks on dark paper.
    var asDarkInk: PageColor {
        #if canImport(UIKit)
            PageColor(PKInkingTool.convertColor(platformColor, from: .light, to: .dark))
        #else
            PageColor(PKInkingToolReference.invertColor(cgColor).takeUnretainedValue())
        #endif
    }

    var cgColor: CGColor {
        let parts = [24, 16, 8, 0].map { CGFloat(rgba >> $0 & 0xFF) / 255 }
        return CGColor(srgbRed: parts[0], green: parts[1], blue: parts[2], alpha: parts[3])
    }

    public var platformColor: PlatformColor {
        #if canImport(UIKit)
            PlatformColor(cgColor: cgColor)
        #else
            PlatformColor(cgColor: cgColor) ?? .black
        #endif
    }
}
