import UIKit
import SwiftUI

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }

    static func dyn(_ light: UIColor, _ dark: UIColor) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? dark : light }
    }
}

/// Sand by day, Night in the dark – same colours as Pelû on the Mac.
enum P {
    static let paper = UIColor.dyn(UIColor(hex: 0xFAF9F5), UIColor(hex: 0x262624))
    static let side = UIColor.dyn(UIColor(hex: 0xF1EEE7), UIColor(hex: 0x1F1F1D))
    static let ink = UIColor.dyn(UIColor(hex: 0x2B2A27), UIColor(hex: 0xE6E3DB))
    static let accent = UIColor.dyn(UIColor(hex: 0xC4613F), UIColor(hex: 0xE0896A))
    static let tabOn = UIColor.dyn(UIColor(hex: 0xFFFFFF), UIColor(hex: 0x3A3936))
    static let gutter = UIColor.dyn(UIColor(hex: 0xB4AFA6), UIColor(hex: 0x6A665F))
    static let line = UIColor.dyn(UIColor(hex: 0x2B2A27, alpha: 0.05), UIColor(hex: 0xFFFFFF, alpha: 0.05))
    static let word = UIColor.dyn(UIColor(hex: 0xFFD866), UIColor(hex: 0xF2C14E))
    static let comment = UIColor.dyn(UIColor(hex: 0x9A958C), UIColor(hex: 0x7E7A72))
    static let keyword = UIColor.dyn(UIColor(hex: 0xC4613F), UIColor(hex: 0xE0896A))
    static let string = UIColor.dyn(UIColor(hex: 0x5D7D4A), UIColor(hex: 0xA9C48F))
    static let variable = UIColor.dyn(UIColor(hex: 0x3F6CA8), UIColor(hex: 0x8FB0DC))
    static let command = UIColor.dyn(UIColor(hex: 0x8A5BB0), UIColor(hex: 0xC0A6E0))
    static let number = UIColor.dyn(UIColor(hex: 0xB7791F), UIColor(hex: 0xE2B86B))
    static let added = UIColor.dyn(UIColor(hex: 0x2EA043, alpha: 0.16), UIColor(hex: 0x2EA043, alpha: 0.22))
    static let removed = UIColor.dyn(UIColor(hex: 0xE5534B, alpha: 0.16), UIColor(hex: 0xE5534B, alpha: 0.22))
}

extension Color {
    static let pAccent = Color(uiColor: P.accent)
    static let pPaper = Color(uiColor: P.paper)
    static let pSide = Color(uiColor: P.side)
    static let pTabOn = Color(uiColor: P.tabOn)
}

func editorFont(_ size: CGFloat) -> UIFont {
    UIFont(name: "JetBrainsMono-Regular", size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular)
}
