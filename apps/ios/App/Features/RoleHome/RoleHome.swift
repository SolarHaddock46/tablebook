import DesignSystem
import Domain
import SwiftUI

struct RoleHome: View {
    private enum Route: Hashable { case account }
    private enum Tab: Hashable {
        case search, bookings, profile, requests, restaurant, reviews, premium

        var symbol: String {
            switch self {
            case .search: "magnifyingglass"
            case .bookings, .requests: "calendar"
            case .profile: "person"
            case .restaurant: "storefront"
            case .reviews: "star"
            case .premium: "diamond"
            }
        }
    }

    let model: SessionStore
    let isOwner: Bool
    @State private var selection: Tab
    @State private var bookingsRefresh = 0
    @State private var repeatedBooking: Reservation?
    @State private var repeatID = 0

    init(model: SessionStore, isOwner: Bool) {
        self.model = model
        self.isOwner = isOwner
        _selection = State(initialValue: isOwner ? .requests : .search)
    }

    private var tabs: [Tab] {
        isOwner ? [.requests, .restaurant, .reviews, .premium] : [.search, .bookings, .profile]
    }

    var body: some View {
        TabView(selection: $selection) {
            ForEach(tabs, id: \.self) { tab in
                destination(tab)
                .tabItem { Label(title(tab), systemImage: tab.symbol) }
                .tag(tab)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BrandTabBar(tabs: tabs, selection: $selection, title: title, symbol: { $0.symbol })
        }
        .background(Brand.paper.ignoresSafeArea())
    }

    @ViewBuilder private func destination(_ tab: Tab) -> some View {
        switch tab {
        case .search:
            DiscoveryView(api: model.reservations, session: model,
                          showBookings: { bookingsRefresh += 1; selection = .bookings },
                          repeated: repeatedBooking, repeatID: repeatID)
        case .bookings:
            GuestBookingsView(api: model.reservations, session: model,
                              repeatBooking: {
                                  repeatedBooking = $0
                                  repeatID += 1
                                  selection = .search
                              },
                              refreshID: bookingsRefresh)
        case .requests:
            OwnerBookingsView(api: model.reservations, session: model)
        case .reviews:
            NavigationStack { OwnerReviewsPage(session: model) }
        case .premium:
            NavigationStack { OwnerPremiumPage(session: model) }
        case .profile:
            NavigationStack { GuestProfilePage(session: model) }
        case .restaurant:
            NavigationStack {
                OwnerRestaurantsPage(session: model) {
                    NavigationLink(value: Route.account) {
                        BrandRow(model.text("Аккаунт", "Account"), detail: model.email,
                                 symbol: "person.crop.circle", showsChevron: true)
                    }
                    .buttonStyle(.plain)
                }
                .navigationDestination(for: Route.self) { _ in account }
            }
        }
    }

    private var account: some View {
        BrandPage(model.text("Аккаунт", "Account")) {
            BrandPanel {
                BrandRow("Email", detail: model.email, symbol: "envelope")
            }
            if let message = model.message { BrandNotice(message, isError: model.messageIsError) }
            Button {
                Task { await model.logout() }
            } label: {
                HStack(spacing: 8) {
                    if model.busy { ProgressView().tint(Brand.error).accessibilityHidden(true) }
                    Text(model.text("Выйти", "Sign out"))
                }
            }
            .buttonStyle(BrandButtonStyle(.destructive))
            .disabled(model.busy)
        }
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(Brand.paper, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
    }

    private func title(_ tab: Tab) -> String {
        switch tab {
        case .search: model.text("Поиск", "Search")
        case .bookings: model.text("Брони", "Bookings")
        case .profile: model.text("Профиль", "Profile")
        case .requests: model.text("Заявки", "Requests")
        case .restaurant: model.text("Ресторан", "Restaurant")
        case .reviews: model.text("Отзывы", "Reviews")
        case .premium: "Premium"
        }
    }
}

private struct GuestProfilePage: View {
    let session: SessionStore
    @State private var profile: GuestProfile?
    @State private var cuisines = ""
    @State private var districts = ""
    @State private var failure = false
    @State private var saved = false
    @State private var saving = false

    var body: some View {
        BrandPage(session.text("Профиль", "Profile"), wordmark: session.text("ЗаСтолом", "TableBook")) {
            BrandPanel {
                BrandRow("Email", detail: session.email, symbol: "envelope")
            }
            if let profile = Binding($profile) {
                fields(profile)
                Button(session.text("Сохранить", "Save")) {
                    Task { await save() }
                }
                .buttonStyle(BrandButtonStyle(.primary))
                .disabled(saving)
            } else if failure {
                Button(session.text("Повторить", "Retry")) { Task { await load() } }
                    .buttonStyle(BrandButtonStyle(.secondary))
            } else {
                ProgressView()
            }
            if failure {
                BrandNotice(session.text("Не удалось обновить профиль. Проверьте поля и подключение.",
                                         "Could not update your profile. Check the fields and connection."), isError: true)
            } else if saved {
                BrandNotice(session.text("Профиль сохранён", "Profile saved"), isError: false)
            }
            if let message = session.message { BrandNotice(message, isError: session.messageIsError) }
            Button(session.text("Выйти", "Sign out")) { Task { await session.logout() } }
                .buttonStyle(BrandButtonStyle(.destructive))
                .disabled(saving || session.busy)
        }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task { if profile == nil { await load() } }
    }

    private func fields(_ profile: Binding<GuestProfile>) -> some View {
        BrandPanel(contentPadding: 16, spacing: 12) {
            BrandField(session.text("Имя", "Name")) {
                TextField(session.text("Имя", "Name"), text: profile.name).textContentType(.name)
            }
            BrandField(session.text("Телефон", "Phone")) {
                TextField(session.text("Телефон", "Phone"), text: profile.phone)
                    .textContentType(.telephoneNumber).keyboardType(.phonePad)
            }
            BrandField(session.text("Кухни через запятую", "Cuisines, comma-separated")) {
                TextField(session.text("Кухни", "Cuisines"), text: $cuisines)
            }
            BrandField(session.text("Районы через запятую", "Districts, comma-separated")) {
                TextField(session.text("Районы", "Districts"), text: $districts)
            }
            Picker(session.text("Ценовой уровень", "Price level"), selection: profile.priceLevel) {
                Text(session.text("Любой", "Any")).tag(nil as Int?)
                ForEach(1...4, id: \.self) { level in
                    Text(String(repeating: "₽", count: level)).tag(Optional(level))
                }
            }
            Picker(session.text("Язык", "Language"), selection: profile.locale) {
                Text("Русский").tag("ru")
                Text("English").tag("en")
            }
        }
        .disabled(saving)
    }

    private func load() async {
        failure = false
        do {
            let loaded = try await session.profile()
            profile = loaded
            cuisines = loaded.cuisines.joined(separator: ", ")
            districts = loaded.districts.joined(separator: ", ")
        } catch { failure = true }
    }

    private func save() async {
        guard var profile, !saving else { return }
        saving = true
        failure = false
        saved = false
        defer { saving = false }
        profile.name = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
        profile.phone = profile.phone.trimmingCharacters(in: .whitespacesAndNewlines)
        profile.cuisines = preferences(cuisines)
        profile.districts = preferences(districts)
        do {
            try await session.saveProfile(profile)
            saved = true
        } catch { failure = true }
    }

    private func preferences(_ value: String) -> [String] {
        value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

private struct OwnerPremiumPage: View {
    let session: SessionStore
    @State private var restaurants: [OwnedRestaurant] = []
    @State private var restaurantID = ""
    @State private var loading = true
    @State private var failure = false
    @State private var saving = false
    @State private var checkout = false

    var body: some View {
        BrandPage("Premium", wordmark: session.text("ЗаСтолом", "TableBook")) {
            if restaurants.count > 1 {
                Picker(session.text("Ресторан", "Restaurant"), selection: $restaurantID) {
                    ForEach(restaurants, id: \.id) { restaurant in
                        Text(session.text(restaurant.nameRu, restaurant.nameEn)).tag(restaurant.id)
                    }
                }
                .disabled(saving)
            }
            if loading || saving {
                ProgressView()
            } else if let access = session.access[restaurantID] {
                BrandPanel {
                    BrandRow("Premium", detail: access.demo ? session.text("Демо-доступ активен", "Demo access active")
                             : access.premium ? session.text("Активен", "Active") : session.text("Не подключён", "Inactive"),
                             symbol: "diamond")
                }
                if access.premium {
                    NavigationLink {
                        OwnerAnalyticsPage(session: session, restaurantID: restaurantID)
                    } label: {
                        BrandRow(session.text("Аналитика", "Analytics"), symbol: "chart.bar", showsChevron: true)
                    }
                    .buttonStyle(.plain)
                    NavigationLink {
                        OwnerBlacklistPage(session: session, restaurantID: restaurantID)
                    } label: {
                        BrandRow(session.text("Чёрный список", "Blacklist"), symbol: "person.crop.circle.badge.xmark",
                                 showsChevron: true)
                    }
                    .buttonStyle(.plain)
                }
                if access.demo {
                    Button(session.text("Отключить демо", "Disable demo")) { Task { await update(false) } }
                        .buttonStyle(BrandButtonStyle(.secondary))
                } else if access.demoAvailable && !access.premium {
                    Button(session.text("Подключить", "Get Premium")) { checkout = true }
                        .buttonStyle(BrandButtonStyle(.primary))
                }
            } else if !failure {
                StatusView(session.text("Добавьте ресторан", "Add a restaurant"), symbol: "storefront")
            }
            if failure {
                BrandNotice(session.text("Не удалось обновить Premium", "Could not update Premium"), isError: true)
                Button(session.text("Повторить", "Retry")) { Task { await load() } }
                    .buttonStyle(BrandButtonStyle(.secondary))
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task { await load() }
        .onChange(of: restaurantID) { _, id in
            guard !id.isEmpty else { return }
            Task { await refresh(id) }
        }
        .sheet(isPresented: $checkout) {
            BrandPage(session.text("Подключение Premium", "Get Premium")) {
                Button(session.text("Включить демо-доступ", "Enable demo access")) {
                    checkout = false
                    Task { await update(true) }
                }
                .buttonStyle(BrandButtonStyle(.primary))
            }
        }
    }

    private func load() async {
        loading = true
        failure = false
        defer { loading = false }
        do {
            restaurants = try await session.reservations.ownedRestaurants()
            if !restaurants.contains(where: { $0.id == restaurantID }) {
                restaurantID = restaurants.first?.id ?? ""
            } else {
                await refresh(restaurantID)
            }
        } catch { failure = true }
    }

    private func refresh(_ id: String) async {
        loading = true
        failure = false
        defer { if id == restaurantID { loading = false } }
        do { try await session.refreshPremium(id: id) }
        catch { if id == restaurantID { failure = true } }
    }

    private func update(_ enabled: Bool) async {
        guard !saving else { return }
        saving = true
        failure = false
        defer { saving = false }
        do { try await session.setDemo(id: restaurantID, enabled: enabled) }
        catch { failure = true }
    }
}

private struct OwnerBlacklistPage: View {
    let session: SessionStore
    let restaurantID: String
    @State private var entries: [BlockedGuest] = []
    @State private var phone = ""
    @State private var busy = true
    @State private var error: String?
    @State private var loaded = false

    var body: some View {
        BrandPage(session.text("Чёрный список", "Blacklist")) {
            BrandPanel(contentPadding: 16, spacing: 12) {
                BrandField(session.text("Номер телефона", "Phone number")) {
                    TextField("+7", text: $phone).keyboardType(.phonePad).textContentType(.telephoneNumber)
                }
                Button(session.text("Заблокировать номер", "Block number")) {
                    Task { await run(.add(phone)) }
                }
                .buttonStyle(BrandButtonStyle(.primary))
                .disabled(busy || phone.isEmpty || !loaded)
            }
            if busy { ProgressView() }
            if let error { BrandNotice(error, isError: true) }
            if loaded && entries.isEmpty {
                StatusView(session.text("Заблокированных номеров нет", "No blocked numbers"), symbol: "phone")
            }
            ForEach(entries) { entry in
                BrandPanel {
                    BrandRow(entry.phone, symbol: "phone")
                    Button(session.text("Разблокировать", "Unblock")) {
                        Task { await run(.remove(entry.id)) }
                    }
                    .buttonStyle(BrandButtonStyle(.secondary))
                    .disabled(busy)
                }
            }
            if !loaded && !busy {
                Button(session.text("Повторить", "Retry")) { Task { await run(.load) } }
                    .buttonStyle(BrandButtonStyle(.secondary))
            }
        }
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task { await run(.load) }
    }

    private func run(_ change: BlacklistChange) async {
        busy = true
        error = nil
        defer { busy = false }
        do {
            entries = try await session.blacklist(id: restaurantID, change: change)
            loaded = true
            if case .add = change { phone = "" }
        } catch AccountError.server("INVALID_INPUT") {
            error = session.text("Проверьте номер", "Check the phone number")
        } catch {
            self.error = session.text("Не удалось обновить список", "Could not update the blacklist")
        }
    }
}
