import SwiftUI
import UIKit

/// The few values that give the app its own character. Everything else comes from the system.
enum Theme {
    /// Blue-black writing ink, for what is selected and for the main action.
    static let accent = Color(light: 0x214A87, dark: 0x8FB5F2)
    /// The accent behind white text.
    static let filledAccent = Color(light: 0x214A87, dark: 0x3869B0)
    /// The red line down the side of ruled paper. Only for things that need a decision.
    static let margin = Color(light: 0xB03726, dark: 0xF2786B)
    static let quietText = Color(light: 0x605F5B, dark: 0xB0B0BA)
    /// What pages and notebooks lie on.
    static let desk = Color(light: 0xECEBE7, dark: 0x111111)
    static let paper = Color(light: 0xFFFFFF, dark: 0x1D1D1D)

    static let opening = Animation.spring(duration: 0.34, bounce: 0.18)

    /// SwiftUI has no setting for the font of a large title.
    static func applyToNavigationBars() {
        let descriptor = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .largeTitle)
            .addingAttributes([.traits: [UIFontDescriptor.TraitKey.weight: UIFont.Weight.semibold]])
        guard let serif = descriptor.withDesign(.serif) else { return }
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: UIFont(descriptor: serif, size: 0)]
    }

    /// A serif for what people have made: notebooks, and the title of the current place.
    static func title(_ style: Font.TextStyle) -> Font {
        .system(style, design: .serif, weight: .semibold)
    }
}

extension Color {
    fileprivate init(light: UInt32, dark: UInt32) {
        // Without `@Sendable`, this could only run on the main thread. SwiftUI also asks for colors on another one while it
        // draws an animation.
        let color = UIColor { @Sendable traits in
            traits.userInterfaceStyle == .dark ? UIColor(rgb: dark) : UIColor(rgb: light)
        }
        self.init(uiColor: color)
    }
}

extension UIColor {
    fileprivate nonisolated convenience init(rgb: UInt32) {
        let parts = [16, 8, 0].map { CGFloat(rgb >> $0 & 0xFF) / 255 }
        self.init(red: parts[0], green: parts[1], blue: parts[2], alpha: 1)
    }
}
