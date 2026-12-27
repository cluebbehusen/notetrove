import SwiftUI
import Testing
import UIKit

@testable import NotebookUI

@MainActor
@Suite struct ThemeTests {
    /// SwiftUI asks for colors on another thread while it draws an animation.
    @Test(arguments: [UIUserInterfaceStyle.light, .dark])
    func colorsCanBeResolvedOnAnyThread(_ style: UIUserInterfaceStyle) async {
        let colors = [Theme.accent, Theme.filledAccent, Theme.margin, Theme.quietText, Theme.desk, Theme.paper]
        let reds = await Task.detached {
            let traits = UITraitCollection(userInterfaceStyle: style)
            return colors.map { color in
                var red: CGFloat = 0
                UIColor(color).resolvedColor(with: traits).getRed(&red, green: nil, blue: nil, alpha: nil)
                return (red * 255).rounded()
            }
        }.value
        #expect(
            reds == (style == .light ? [0x21, 0x21, 0xB0, 0x60, 0xEC, 0xFF] : [0x8F, 0x38, 0xF2, 0xB0, 0x11, 0x1D])
        )
    }
}
