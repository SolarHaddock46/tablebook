import SwiftUI

public struct BrandTabBar<Tab: Hashable>: View {
    private let tabs: [Tab]
    private let title: (Tab) -> String
    private let symbol: (Tab) -> String
    @Binding private var selection: Tab
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(tabs: [Tab], selection: Binding<Tab>, title: @escaping (Tab) -> String,
                symbol: @escaping (Tab) -> String) {
        self.tabs = tabs
        self._selection = selection
        self.title = title
        self.symbol = symbol
    }

    public var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4),
                            count: typeSize.isAccessibilitySize ? min(2, tabs.count) : tabs.count)
        LazyVGrid(columns: columns, spacing: 4) {
            ForEach(tabs, id: \.self) { tab in
                let selected = tab == selection
                Button {
                    selection = tab
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: symbol(tab)).font(Brand.label).accessibilityHidden(true)
                        Text(title(tab))
                            .font(selected ? Brand.captionStrong : Brand.caption)
                            .multilineTextAlignment(.center)
                    }
                    .foregroundStyle(selected ? Brand.wine : Brand.muted)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, minHeight: Brand.tapTarget)
                    .background(selected ? Brand.selection : .clear,
                                in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
        .background(Brand.paper)
        .overlay(alignment: .top) { Rectangle().fill(Brand.divider).frame(height: 1) }
    }
}
