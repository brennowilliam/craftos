import SwiftUI
import UIKit

/// Brand colors, card and button styles shared by every screen.
enum Theme {
    static let brand = dynamic(light: 0x2F4A3E, dark: 0x8DB8A2)
    /// Text and icons on top of `brand`.
    static let onBrand = dynamic(light: 0xFFFFFF, dark: 0x14201A)
    static let wood = dynamic(light: 0x96683C, dark: 0xD9AB7C)
    static let background = dynamic(light: 0xFAF8F4, dark: 0x121513)
    static let card = dynamic(light: 0xFFFFFF, dark: 0x1D221F)
    static let hairline = dynamic(light: 0xE7E2D8, dark: 0x303732)
    static let warning = dynamic(light: 0xA65300, dark: 0xF5A64F)
    static let good = dynamic(light: 0x2C7A4B, dark: 0x74CF98)
    /// The same in light and dark: the wall in drawings, the home header and the app icon.
    static let wall = Color(uiColor: UIColor(hex: 0x2F4A3E))
    static let trim = Color(uiColor: UIColor(hex: 0x587A6A))
    static let cream = Color(uiColor: UIColor(hex: 0xF3EBDD))

    static let padding: CGFloat = 16
    static let spacing: CGFloat = 16
    static let radius: CGFloat = 16

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// A titled white card.
struct Card<Content: View>: View {
    var title: String?
    var spacing: CGFloat = 14
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title).font(.headline).padding(.leading, 4).accessibilityAddTraits(.isHeader)
            }
            VStack(alignment: .leading, spacing: spacing) { content }
                .padding(Theme.padding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardBackground()
        }
    }
}

extension View {
    func cardBackground() -> some View {
        background(Theme.card, in: .rect(cornerRadius: Theme.radius))
            .overlay { RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(Theme.hairline, lineWidth: 1) }
            .shadow(color: .black.opacity(0.05), radius: 8, y: 3)
    }

    /// Brand background for lists and forms.
    func themedList() -> some View {
        scrollContentBackground(.hidden).background(Theme.background)
    }

    /// Brand background, with a solid title bar so scrolled drawings don't hide the title.
    func screenBackground() -> some View {
        background(Theme.background)
            .toolbarBackground(Theme.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
    }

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
            .background(fill, in: .rect(cornerRadius: 14))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

extension PrimaryButtonStyle {
    /// Cream, to stand out over any camera image.
    static let overCamera = PrimaryButtonStyle(fill: Theme.cream, label: Theme.wall)
}

struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .frame(minHeight: 50)
            .padding(.horizontal, 14)
            .foregroundStyle(Theme.brand)
            .background(Theme.brand.opacity(0.1), in: .rect(cornerRadius: 14))
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.4)
    }
}

/// A whole card that acts as a button.
struct CardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .cardBackground()
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}
