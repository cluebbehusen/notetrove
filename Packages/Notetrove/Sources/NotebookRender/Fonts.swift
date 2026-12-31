import CoreText
import NotebookFormat

#if canImport(UIKit)
    import UIKit

    private typealias SystemFont = UIFont
    private typealias Descriptor = UIFontDescriptor
#else
    import AppKit

    private typealias SystemFont = NSFont
    private typealias Descriptor = NSFontDescriptor
#endif

extension ItemText.Font {
    /// The font of the system with this design.
    func font(size: Double, isBold: Bool, isItalic: Bool) -> CTFont {
        let usual = SystemFont.systemFont(ofSize: size, weight: isBold ? .semibold : .regular)
        let design: Descriptor.SystemDesign =
            switch self {
            case .sans: .default
            case .serif: .serif
            case .mono: .monospaced
            case .rounded: .rounded
            }
        let descriptor = usual.fontDescriptor.withDesign(design) ?? usual.fontDescriptor
        #if canImport(UIKit)
            let italic = descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(.traitItalic))
            return SystemFont(descriptor: isItalic ? italic ?? descriptor : descriptor, size: size)
        #else
            let italic = descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(.italic))
            return SystemFont(descriptor: isItalic ? italic : descriptor, size: size) ?? usual
        #endif
    }
}
