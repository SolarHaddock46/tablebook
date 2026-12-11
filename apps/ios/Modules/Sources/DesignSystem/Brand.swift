import CoreText
import SwiftUI

public enum Brand {
    public static let paper = color(0xF7F3EB)
    public static let surface = color(0xFFFDF8)
    public static let ink = color(0x26221E)
    public static let muted = color(0x675E54)
    public static let divider = color(0xD9CEC0)
    public static let controlBorder = color(0x9B8776)
    public static let wine = color(0x562439)
    public static let winePressed = color(0x71324A)
    public static let onWine = color(0xFFFAF0)
    public static let selection = color(0xECDEE2)
    public static let pending = color(0x73481C)
    public static let pendingBackground = color(0xF3E5CD)
    public static let success = color(0x295439)
    public static let successBackground = color(0xE1EADC)
    public static let error = color(0x8B2E2D)
    public static let errorBackground = color(0xF4DFDC)
    public static let neutral = color(0x574D44)
    public static let neutralBackground = color(0xECE6DC)

    public static let screenInset: CGFloat = 20
    public static let cardRadius: CGFloat = 16
    public static let controlRadius: CGFloat = 12
    public static let tapTarget: CGFloat = 44
    public static let fieldHeight: CGFloat = 48

    public static var title: Font { font("TableBookDisplay-SemiBold", 36, .largeTitle) }
    public static var cardTitle: Font { font("TableBookDisplay-SemiBold", 24, .title2) }
    public static var wordmark: Font { font("TableBookDisplay-SemiBold", 20, .headline) }
    public static var body: Font { font("GolosText-Regular", 16, .body) }
    public static var action: Font { font("GolosText-SemiBold", 16, .body) }
    public static var label: Font { font("GolosText-Regular", 14, .subheadline) }
    public static var caption: Font { font("GolosText-Regular", 13, .footnote) }
    public static var captionStrong: Font { font("GolosText-SemiBold", 13, .footnote) }

    private static let registeredFonts: Void = {
        for name in ["TableBookDisplay-SemiBold", "GolosText-Regular", "GolosText-SemiBold"] {
            if let url = Bundle.module.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }()

    private static func font(_ name: String, _ size: CGFloat, _ style: Font.TextStyle) -> Font {
        _ = registeredFonts
        return .custom(name, size: size, relativeTo: style)
    }

    private static func color(_ hex: UInt32) -> Color {
        Color(red: Double(hex >> 16) / 255,
              green: Double((hex >> 8) & 255) / 255,
              blue: Double(hex & 255) / 255)
    }
}

public struct TableMark: Shape {
    public init() {}

    public func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 26
        let center = CGPoint(x: rect.midX, y: rect.midY)
        var path = Path(roundedRect: CGRect(x: center.x - 10 * scale, y: center.y - 5 * scale,
                                           width: 20 * scale, height: 10 * scale),
                        cornerRadius: 4 * scale)
        for offset in [-10.0, 10.0] {
            path.move(to: CGPoint(x: center.x - 4 * scale, y: center.y + offset * scale))
            path.addLine(to: CGPoint(x: center.x + 4 * scale, y: center.y + offset * scale))
        }
        return path
    }
}

public struct BrandWordmark: View {
    private let name: String
    @ScaledMetric(relativeTo: .headline) private var markSize = 22.0

    public init(_ name: String) { self.name = name }

    public var body: some View {
        HStack(spacing: 6) {
            TableMark()
                .stroke(lineWidth: 1.4)
                .frame(width: markSize, height: markSize)
                .accessibilityHidden(true)
            Text(name).font(Brand.wordmark)
        }
        .foregroundStyle(Brand.wine)
    }
}
