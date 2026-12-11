import DesignSystem
import Domain
import SwiftUI

struct GuestBookingsView: View {
    let api: any Reservations
    let session: SessionStore
    let repeatBooking: (Reservation) -> Void
    let refreshID: Int
    @Environment(\.scenePhase) private var scenePhase
    @State private var past = false
    @State private var model = ReservationListModel<Reservation>()
    @State private var path: [Reservation] = []

    var body: some View {
        NavigationStack(path: $path) {
            BrandPage(session.text("Мои брони", "My bookings"), wordmark: session.text("ЗаСтолом", "TableBook")) {
                BrandSegment(session.text("Период", "Period"), options: [false, true], selection: $past,
                             accessibilityID: "booking-period") {
                    $0 ? session.text("Прошлые", "Past") : session.text("Предстоящие", "Upcoming")
                }
                BookingListContent(model: model, session: session, owner: false, load: load)
            }
            .toolbar(.hidden, for: .navigationBar)
            .toolbar(.hidden, for: .tabBar)
            .navigationDestination(for: Reservation.self) { booking in
                BookingDetails(api: api, session: session, initial: booking, owner: false,
                               repeatBooking: { path = []; repeatBooking($0) },
                               changed: { Task { await load(reset: true) } })
            }
            .task(id: RefreshKey(past: past, refreshID: refreshID)) { await load(reset: true) }
            .refreshable { await load(reset: true) }
        }
        .onChange(of: scenePhase) { if scenePhase == .active { Task { await load(reset: true) } } }
    }

    private func load(reset: Bool) async {
        let period = past
        await model.load(reset: reset) { try await api.guestBookings(past: period, offset: $0) }
    }

    private struct RefreshKey: Hashable {
        let past: Bool
        let refreshID: Int
    }
}

struct OwnerBookingsView: View {
    private enum Route: Hashable { case manual(OwnedRestaurant, Visit), detail(Reservation) }

    let api: any Reservations
    let session: SessionStore
    @State private var restaurants: [OwnedRestaurant] = []
    @State private var restaurant: OwnedRestaurant?
    @State private var date = Date.now
    @State private var filter = ReservationFilter.pending
    @State private var count = 0
    @State private var loadingRestaurants = true
    @State private var restaurantError: Error?
    @State private var model = ReservationListModel<Reservation>()
    @State private var path: [Route] = []

    private var zone: TimeZone {
        restaurant.flatMap { TimeZone(identifier: $0.timeZone) } ?? .current
    }

    var body: some View {
        NavigationStack(path: $path) {
            BrandPage(session.text("Заявки", "Requests"), wordmark: session.text("ЗаСтолом", "TableBook")) {
                if loadingRestaurants { ProgressView() }
                else if let restaurantError {
                    StatusView(ReservationPresentation.error(restaurantError, session), symbol: "wifi.slash",
                               retryTitle: session.text("Повторить", "Retry")) {
                        Task { await loadRestaurants() }
                    }
                } else if let restaurant {
                    if restaurants.count > 1 {
                        Menu {
                            ForEach(restaurants) { option in
                                Button(session.text(option.nameRu, option.nameEn)) { self.restaurant = option }
                            }
                        } label: {
                            Label(session.text(restaurant.nameRu, restaurant.nameEn), systemImage: "chevron.down")
                                .font(Brand.cardTitle).foregroundStyle(Brand.wine)
                        }
                    } else {
                        Text(session.text(restaurant.nameRu, restaurant.nameEn)).font(Brand.cardTitle).foregroundStyle(Brand.wine)
                    }
                    Text(session.text("Ожидают подтверждения: \(count)", "Awaiting confirmation: \(count)"))
                        .font(Brand.captionStrong).foregroundStyle(Brand.pending)
                    Button(session.text("Добавить бронь", "Add booking"), systemImage: "plus") {
                        let time = ReservationPresentation.time(.now.addingTimeInterval(3600), zone: zone)
                        path.append(.manual(restaurant, .init(date: ReservationPresentation.date(date, zone: zone),
                                                              time: time, guests: 2)))
                    }
                    .buttonStyle(BrandButtonStyle(.secondary))
                    DatePicker(session.text("Дата заявок", "Request date"), selection: $date, displayedComponents: .date)
                        .environment(\.timeZone, zone)
                    BrandSegment(session.text("Статус заявок", "Request status"), options: ReservationFilter.allCases,
                                 selection: $filter, accessibilityID: "request-status", label: filterTitle)
                    BookingListContent(model: model, session: session, owner: true, load: load) {
                        path.append(.detail($0))
                    }
                } else {
                    StatusView(session.text("У аккаунта пока нет ресторана", "No restaurant is linked to this account"),
                               symbol: "storefront",
                               detail: session.text("После подключения ресторана здесь появятся заявки.", "Requests will appear here once a restaurant is linked."))
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .toolbar(.hidden, for: .tabBar)
            .task { await loadRestaurants() }
            .task(id: QueueKey(id: restaurant?.id, day: ReservationPresentation.date(date, zone: zone), filter: filter)) {
                await load(reset: true)
            }
            .refreshable {
                await loadRestaurants()
                await load(reset: true)
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case let .manual(restaurant, visit):
                    BookingForm(api: api, session: session, restaurant: restaurant.id,
                                restaurantName: session.text(restaurant.nameRu, restaurant.nameEn),
                                timeZone: restaurant.timeZone, visit: visit, manual: true) {
                        path = [.detail($0)]
                        Task { await load(reset: true) }
                    }
                    .toolbar(.visible, for: .navigationBar)
                    .toolbar(.hidden, for: .tabBar)
                case .detail(let booking):
                    BookingDetails(api: api, session: session, initial: booking, owner: true,
                                   changed: { Task { await load(reset: true) } })
                }
            }
        }
    }

    private func filterTitle(_ filter: ReservationFilter) -> String {
        switch filter {
        case .pending: session.text("Ожидают", "Pending")
        case .confirmed: session.text("Приняты", "Confirmed")
        case .all: session.text("Все", "All")
        }
    }

    private func loadRestaurants() async {
        restaurantError = nil
        defer { loadingRestaurants = false }
        do {
            restaurants = try await api.ownedRestaurants()
            restaurant = restaurants.first { $0.id == restaurant?.id } ?? restaurants.first
        } catch { if !Task.isCancelled { restaurantError = error } }
    }

    private func load(reset: Bool) async {
        guard let restaurant else { return }
        let day = ReservationPresentation.date(date, zone: zone)
        let status = filter
        async let pending = api.pendingCount(id: restaurant.id)
        await model.load(reset: reset) {
            try await api.ownerBookings(id: restaurant.id, date: day, filter: status, offset: $0)
        }
        if let total = try? await pending, self.restaurant?.id == restaurant.id, !Task.isCancelled { count = total }
    }

    private struct QueueKey: Hashable {
        let id: String?
        let day: String
        let filter: ReservationFilter
    }
}

private struct BookingListContent: View {
    let model: ReservationListModel<Reservation>
    let session: SessionStore
    let owner: Bool
    let load: (Bool) async -> Void
    var select: ((Reservation) -> Void)?

    var body: some View {
        if let error = model.error {
            StatusView(ReservationPresentation.error(error, session), symbol: "exclamationmark.circle",
                       retryTitle: session.text("Повторить", "Retry")) {
                Task { await load(model.rows.isEmpty) }
            }
        }
        if !model.loading && model.rows.isEmpty && model.error == nil {
            StatusView(session.text("Заявок пока нет", "No bookings yet"), symbol: "calendar")
        }
        ForEach(model.rows) { booking in
            if let select {
                Button { select(booking) } label: { ReservationRow(booking: booking, session: session, owner: owner) }
                    .buttonStyle(.plain)
            } else {
                NavigationLink(value: booking) { ReservationRow(booking: booking, session: session, owner: owner) }
                    .buttonStyle(.plain)
            }
        }
        if model.loading { ProgressView() }
        else if model.nextOffset != nil {
            Button(session.text("Показать ещё", "Show more")) { Task { await load(false) } }
                .buttonStyle(BrandButtonStyle(.secondary))
        }
    }
}
