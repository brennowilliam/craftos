import SwiftUI
import CraftCore
import UIKit

/// Restrained colors in the style of professional tools: system backgrounds, near-black text and
/// one deep green accent, used sparingly.
enum Theme {
    static let brand = dynamic(light: 0x2F4A3E, dark: 0x8DB8A2)
    static let onBrand = dynamic(light: 0xFFFFFF, dark: 0x14201A)
    static let warning = dynamic(light: 0xA65300, dark: 0xF5A64F)
    static let good = dynamic(light: 0x2C7A4B, dark: 0x74CF98)
    /// The same in light and dark: used over the camera and in the app icon.
    static let wall = Color(uiColor: UIColor(hex: 0x2F4A3E))
    static let cream = Color(uiColor: UIColor(hex: 0xF3EBDD))

    static let padding: CGFloat = 16

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// A small colored status label.
struct StatusBadge: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .semibold)).tracking(0.4)
            .foregroundStyle(color)
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(color.opacity(0.12), in: .rect(cornerRadius: 4))
    }
}

extension JobStatus {
    var color: Color {
        switch self {
        case .measuring: return .secondary
        case .designing: return .blue
        case .quoted: return Theme.warning
        case .won: return Theme.good
        case .lost: return .red
        }
    }
}

extension View {
    /// Brand-free grouped background for lists and forms.
    func themedList() -> some View { self }

    /// For screens inside a job, which have their own bottom bar or use the whole screen.
    func hidesTabBar() -> some View { toolbar(.hidden, for: .tabBar) }

    /// Blurred pill used over the camera.
    func hudPill() -> some View {
        padding(.horizontal, 14).padding(.vertical, 9).background(.ultraThinMaterial, in: .capsule)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var fill = Theme.brand
    var label = Theme.onBrand
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, 12)
            .foregroundStyle(label)
            .background(fill, in: .rect(cornerRadius: 12))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
    }
}

extension PrimaryButtonStyle {
    /// Cream, to stand out over any camera image.
    static let overCamera = PrimaryButtonStyle(fill: Theme.cream, label: Theme.wall)
}

extension WallSpec {
    var sizeText: String {
        "\(width.value.formattedFeetInches(denominator: 4)) × \(height.value.formattedFeetInches(denominator: 4))"
    }
}
