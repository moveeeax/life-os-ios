import SwiftUI
import UIKit

/// Design v3 (docs/design/brief.md): fog, paper, ink, honey for Ani alone,
/// and three data colours. Every colour has its dark twin; in the dark the
/// ink turns light so buttons and the active tab stay the strongest thing.
enum Palette {
    static let fog = dynamic(0xF2F2F6, 0x0E0F14)
    static let paper = dynamic(0xFFFFFF, 0x1A1C24)
    static let ink = dynamic(0x22263A, 0xE9EAF2)
    /// Text and icons on ink (buttons, the active tab).
    static let onInk = dynamic(0xFFFFFF, 0x14161E)
    static let ink2 = dynamic(0x6B6F80, 0x9A9DAD)
    static let ink3 = dynamic(0xA5A8B5, 0x5E6172)
    static let line = dynamic(0xE3E3EA, 0x2A2D38)
    static let hairline = dynamic(0xF0F0F4, 0x23262F)

    /// Only Ani: her avatar, her lines, her state.
    static let honey = dynamic(0xE2B35C, 0xEBC06E)
    static let honeySoft = dynamic(0xFBF1DC, 0x2E2718)
    /// Ani's dress, the dark of her avatar: the same in both themes.
    static let dress = Color(hex: 0x22263A)

    static let food = dynamic(0x4FA86B, 0x5CBF7C)
    static let money = dynamic(0x3F93A3, 0x52AFC0)
    static let body = dynamic(0x6B7FD7, 0x8A9AEB)
    static let alert = dynamic(0xD0564B, 0xEB7468)

    static let scrim = Color.black.opacity(0.35)

    private static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

/// Type: SF Pro for words, SF Rounded with tabular figures for numbers. The
/// number of the day is the largest thing on a screen.
enum Typo {
    static let title = Font.system(size: 30, weight: .semibold)
    static let section = Font.system(size: 20, weight: .semibold)
    static let body = Font.system(size: 16)
    static let bodyStrong = Font.system(size: 16, weight: .semibold)
    static let callout = Font.system(size: 15)
    static let meta = Font.system(size: 13)
    static let caption = Font.system(size: 11)

    /// The number of the day (Today, Food, Money).
    static let hero = number(44)
    /// Ledger numbers in two columns.
    static let ledger = number(26)
    static let row = number(16)
    static let small = number(13)

    static func number(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded).monospacedDigit()
    }
}

/// A 4-point grid: the screen edge is 20, cards pad 16, rows breathe 12.
enum Space {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let edge: CGFloat = 20
    static let block: CGFloat = 28
}

/// Corners, from the round to the square.
enum Radius {
    static let capsule: CGFloat = 999
    static let sheet: CGFloat = 32
    static let card: CGFloat = 22
    static let field: CGFloat = 18
    static let button: CGFloat = 16
    static let plus: CGFloat = 10
    /// The knob and the tab bar: 60 high.
    static let knob: CGFloat = 60
    static let tap: CGFloat = 44
}

extension Color {
    init(hex: UInt32) { self.init(uiColor: UIColor(hex: hex)) }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// Numbers as the site writes them: thousands apart by a narrow space.
enum Num {
    static func int(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = "\u{202F}"
        f.maximumFractionDigits = 0
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    /// An amount of money to the smallest unit of its currency: a whole
    /// number plain, a fiat one (2 decimals) with both, a crypto one with as
    /// many as it has and no trailing zeros (0,01 BTC, 0,00042 BTC).
    static func amount(_ n: Double, decimals: Int) -> String {
        let scale = pow(10, Double(decimals))
        let exact = (n * scale).rounded() / scale
        if exact.rounded() == exact { return dec(exact, 0) }
        if decimals <= 2 { return dec(exact, decimals) }
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = "\u{202F}"
        f.decimalSeparator = ","
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = decimals
        return f.string(from: NSNumber(value: exact)) ?? "\(exact)"
    }

    static func dec(_ n: Double, _ digits: Int = 1) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = "\u{202F}"
        f.decimalSeparator = ","
        f.minimumFractionDigits = digits
        f.maximumFractionDigits = digits
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }
}
