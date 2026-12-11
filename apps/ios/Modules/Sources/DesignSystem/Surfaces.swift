import SwiftUI

public struct BrandPage<Content: View>: View {
    private let title: String
    private let wordmark: String?
    private let content: Content

    public init(_ title: String, wordmark: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.wordmark = wordmark
        self.content = content()
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let wordmark {
                    BrandWordmark(wordmark)
                        .frame(minHeight: Brand.tapTarget)
                }
                Text(title)
                    .font(Brand.title)
                    .foregroundStyle(Brand.wine)
                    .accessibilityAddTraits(.isHeader)
                content
            }
            .frame(maxWidth: 520, alignment: .leading)
            .padding(.horizontal, Brand.screenInset)
            .padding(.top, 4)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .font(Brand.body)
        .foregroundStyle(Brand.ink)
        .background(Brand.paper.ignoresSafeArea())
    }
}

public struct BrandPanel<Content: View>: View {
    private let content: Content
    private let contentPadding: CGFloat
    private let spacing: CGFloat

    public init(contentPadding: CGFloat = 0, spacing: CGFloat = 0, @ViewBuilder content: () -> Content) {
        self.contentPadding = contentPadding
        self.spacing = spacing
        self.content = content()
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: Brand.cardRadius)
        VStack(alignment: .leading, spacing: spacing) { content }
            .padding(contentPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Brand.surface, in: shape)
            .clipShape(shape)
            .overlay { shape.strokeBorder(Brand.divider).allowsHitTesting(false) }
    }
}

public struct BrandRow: View {
    private let title: String
    private let detail: String?
    private let symbol: String
    private let showsChevron: Bool

    public init(_ title: String, detail: String? = nil, symbol: String, showsChevron: Bool = false) {
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.showsChevron = showsChevron
    }

    public var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(Brand.wine).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(Brand.action).foregroundStyle(Brand.ink)
                if let detail {
                    Text(detail)
                        .font(Brand.label)
                        .foregroundStyle(Brand.muted)
                        .textSelection(.enabled)
                }
            }
            Spacer(minLength: 0)
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(Brand.captionStrong)
                    .foregroundStyle(Brand.wine)
                    .accessibilityHidden(true)
            }
        }
        .padding(12)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

public struct BrandNotice: View {
    private let message: String
    private let isError: Bool

    public init(_ message: String, isError: Bool = false) {
        self.message = message
        self.isError = isError
    }

    public var body: some View {
        Label {
            Text(message).frame(maxWidth: .infinity, alignment: .leading)
        } icon: {
            Image(systemName: isError ? "exclamationmark.circle" : "checkmark.circle")
                .accessibilityHidden(true)
        }
        .font(Brand.label)
        .padding(12)
        .foregroundStyle(isError ? Brand.error : Brand.success)
        .background(isError ? Brand.errorBackground : Brand.successBackground,
                    in: RoundedRectangle(cornerRadius: Brand.controlRadius))
    }
}
