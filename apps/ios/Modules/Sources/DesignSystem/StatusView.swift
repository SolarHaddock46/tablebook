import SwiftUI

public struct StatusView: View {
    private let title: String
    private let symbol: String
    private let detail: String?
    private let retryTitle: String?
    private let retry: (() -> Void)?

    public init(_ title: String, symbol: String, detail: String? = nil,
                retryTitle: String? = nil, retry: (() -> Void)? = nil) {
        self.title = title
        self.symbol = symbol
        self.detail = detail
        self.retryTitle = retryTitle
        self.retry = retry
    }

    public var body: some View {
        BrandPanel {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: symbol)
                    .font(Brand.cardTitle)
                    .foregroundStyle(Brand.wine)
                    .accessibilityHidden(true)
                Text(title)
                    .font(Brand.cardTitle)
                    .foregroundStyle(Brand.ink)
                    .accessibilityAddTraits(.isHeader)
                if let detail {
                    Text(detail).font(Brand.body).foregroundStyle(Brand.muted)
                }
                if let retry, let retryTitle {
                    Button(retryTitle, action: retry)
                        .buttonStyle(BrandButtonStyle())
                        .padding(.top, 4)
                }
            }
            .padding(16)
        }
    }
}
