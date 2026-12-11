import SwiftUI

public struct BrandButtonStyle: ButtonStyle {
    public enum Variant { case primary, secondary, text, destructive, destructiveProminent }

    private let variant: Variant
    @Environment(\.isEnabled) private var isEnabled

    public init(_ variant: Variant = .primary) {
        self.variant = variant
    }

    public func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Brand.controlRadius)
        configuration.label
            .font(Brand.action)
            .multilineTextAlignment(.center)
            .foregroundStyle(foreground)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: variant == .text ? Brand.tapTarget : Brand.fieldHeight)
            .background(fill(pressed: configuration.isPressed), in: shape)
            .overlay {
                if variant == .secondary || variant == .destructive {
                    shape.strokeBorder(variant == .destructive ? Brand.error : Brand.controlBorder)
                }
            }
            .contentShape(shape)
            .opacity(isEnabled ? 1 : 0.6)
    }

    private var foreground: Color {
        switch variant {
        case .primary, .destructiveProminent: Brand.onWine
        case .destructive: Brand.error
        case .secondary, .text: Brand.wine
        }
    }

    private func fill(pressed: Bool) -> Color {
        switch (variant, pressed) {
        case (.primary, false): Brand.wine
        case (.primary, true): Brand.winePressed
        case (.destructiveProminent, _): Brand.error.opacity(pressed ? 0.88 : 1)
        case (.destructive, true): Brand.errorBackground
        case (_, true): Brand.selection
        case (.text, false): .clear
        default: Brand.surface
        }
    }
}

public struct BrandField<Input: View>: View {
    private let title: String
    private let error: String?
    private let input: Input

    public init(_ title: String, error: String? = nil, @ViewBuilder input: () -> Input) {
        self.title = title
        self.error = error
        self.input = input()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(Brand.label)
                .accessibilityHidden(true)
            input
                .font(Brand.body)
                .textFieldStyle(.plain)
                .accessibilityLabel(title)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(minHeight: Brand.fieldHeight)
                .background(Brand.surface, in: border)
                .overlay {
                    border.strokeBorder(error == nil ? Brand.controlBorder : Brand.error)
                        .allowsHitTesting(false)
                }
            if let error {
                Text(error)
                    .font(Brand.caption)
                    .foregroundStyle(Brand.error)
            }
        }
    }

    private var border: RoundedRectangle { RoundedRectangle(cornerRadius: Brand.controlRadius) }
}

public struct BrandSegment<Value: Hashable>: View {
    private let title: String
    private let accessibilityID: String
    private let options: [Value]
    private let label: (Value) -> String
    @Binding private var selection: Value
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.isEnabled) private var isEnabled

    public init(_ title: String, options: [Value], selection: Binding<Value>,
                accessibilityID: String, label: @escaping (Value) -> String) {
        self.title = title
        self.accessibilityID = accessibilityID
        self.options = options
        self._selection = selection
        self.label = label
    }

    public var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        let shape = RoundedRectangle(cornerRadius: Brand.controlRadius)
        layout {
            ForEach(options, id: \.self) { option in
                let selected = option == selection
                Button {
                    selection = option
                } label: {
                    Text(label(option))
                        .font(selected ? Brand.captionStrong : Brand.label)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(selected ? Brand.wine : Brand.ink)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, minHeight: Brand.tapTarget)
                        .background(selected ? Brand.surface : .clear, in: shape)
                        .overlay { shape.strokeBorder(selected ? Brand.controlBorder : .clear) }
                        .contentShape(shape)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Brand.neutralBackground, in: shape)
        .overlay { shape.strokeBorder(Brand.divider) }
        .opacity(isEnabled ? 1 : 0.6)
        .accessibilityRepresentation {
            Picker(title, selection: $selection) {
                ForEach(options, id: \.self) { option in
                    Text(label(option)).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier(accessibilityID)
        }
    }
}
