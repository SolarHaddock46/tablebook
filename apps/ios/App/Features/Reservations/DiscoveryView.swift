import DesignSystem
import Domain
import SwiftUI

struct DiscoveryView: View {
    private enum Route: Hashable {
        case results(Visit, String?, String?)
        case restaurant(RestaurantCard, Visit, Bool)
        case availability(RestaurantCard, Visit, Bool)
        case receipt(Reservation)
    }

    let api: any Reservations
    let session: SessionStore
    let showBookings: () -> Void
    let repeated: Reservation?
    let repeatID: Int
    @State private var date = Date.now.addingTimeInterval(3600)
    @State private var guests = 2
    @State private var cuisine = ""
    @State private var path: [Route] = []
    @State private var repeatError: Error?

    var body: some View {
        NavigationStack(path: $path) {
            BrandPage(session.text("Найти столик", "Find a table"),
                      wordmark: session.text("ЗаСтолом", "TableBook")) {
                if let repeatError { BrandNotice(ReservationPresentation.error(repeatError, session), isError: true) }
                BrandPanel {
                    VisitControls(date: $date, guests: $guests, session: session).padding(14)
                }
                BrandField(session.text("Кухня", "Cuisine")) {
                    TextField(session.text("Любая", "Any cuisine"), text: $cuisine)
                }
                Button(session.text("Найти рестораны", "Find restaurants"), systemImage: "magnifyingglass") {
                    let visit = Visit(date: ReservationPresentation.date(date), time: ReservationPresentation.time(date), guests: guests)
                    path.append(.results(visit, cuisine.isEmpty ? nil : cuisine, nil))
                }
                .buttonStyle(BrandButtonStyle())
            }
            .toolbar(.hidden, for: .navigationBar)
            .toolbar(.hidden, for: .tabBar)
            .navigationDestination(for: Route.self, destination: destination)
        }
        .task(id: repeatID) {
            guard let repeated else { return }
            repeatError = nil
            let zone = TimeZone(identifier: repeated.timeZone) ?? .current
            let originalStart = ReservationPresentation.date(from: repeated.visit, zone: zone)
            var day = repeated.date
            if originalStart.map({ $0 <= .now }) ?? true {
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = zone
                let tomorrow = calendar.date(byAdding: .day, value: 1, to: .now) ?? .now
                day = ReservationPresentation.date(tomorrow, zone: zone)
            }
            let visit = Visit(date: day, time: repeated.time, guests: repeated.guests)
            guests = visit.guests
            date = ReservationPresentation.date(from: visit) ?? .now
            path = []
            do {
                let card = try await api.restaurant(id: repeated.restaurantId)
                guard !Task.isCancelled else { return }
                path = [.restaurant(card, visit, false)]
            } catch {
                if !Task.isCancelled { repeatError = error }
            }
        }
    }

    @ViewBuilder private func destination(_ route: Route) -> some View {
        Group {
            switch route {
            case let .results(visit, cuisine, excluded):
                SearchResults(api: api, session: session, visit: visit, cuisine: cuisine, excluded: excluded) {
                    path.append(.restaurant($0, visit, excluded != nil))
                }
            case let .restaurant(card, visit, alternative):
                RestaurantDetails(api: api, session: session, card: card) {
                    path.append(.availability(card, visit, alternative))
                }
            case let .availability(card, visit, alternative):
                BookingForm(api: api, session: session, restaurant: card.id, restaurantName: session.text(card.nameRu, card.nameEn),
                            timeZone: card.timeZone, visit: visit, alternative: alternative, manual: false,
                            alternatives: { path.append(.results($0, nil, card.id)) },
                            completed: { path.append(.receipt($0)) })
            case let .receipt(booking):
                BrandPage(session.text("Заявка отправлена", "Request sent")) {
                    StatusView(session.text("Ресторан получил заявку", "The restaurant received your request"),
                               symbol: "checkmark", detail: session.text("Проверьте ответ в разделе «Брони».", "Check the response in Bookings."))
                    BrandPanel {
                        BrandRow(session.text(booking.restaurantNameRu, booking.restaurantNameEn),
                                 detail: ReservationPresentation.visit(booking.visit, session), symbol: "calendar")
                    }
                    ReservationStatus(status: booking.status, session: session)
                    Button(session.text("Мои брони", "My bookings")) { path = []; showBookings() }
                        .buttonStyle(BrandButtonStyle())
                    Button(session.text("Вернуться к поиску", "Back to search")) { path = [] }
                        .buttonStyle(BrandButtonStyle(.secondary))
                }
                .navigationBarBackButtonHidden()
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .toolbar(.visible, for: .navigationBar)
    }
}

private struct SearchResults: View {
    let api: any Reservations
    let session: SessionStore
    let visit: Visit
    let cuisine: String?
    let excluded: String?
    let select: (RestaurantCard) -> Void
    @State private var model = ReservationListModel<RestaurantCard>()

    var body: some View {
        BrandPage(excluded == nil ? session.text("Рестораны", "Restaurants") : session.text("Альтернативы", "Alternatives")) {
            Text(ReservationPresentation.visit(visit, session)).foregroundStyle(Brand.muted)
            if let error = model.error {
                StatusView(ReservationPresentation.error(error, session), symbol: "exclamationmark.circle",
                           retryTitle: session.text("Повторить", "Retry")) {
                    Task { await load(reset: model.rows.isEmpty) }
                }
            }
            if model.rows.isEmpty && !model.loading && model.error == nil {
                StatusView(session.text("Нет свободных столиков", "No tables available"), symbol: "calendar",
                           detail: session.text("Измените время или число гостей.", "Change the time or party size."))
            }
            ForEach(model.rows) { card in
                Button { select(card) } label: { RestaurantTile(restaurant: card, session: session) }
                    .buttonStyle(.plain)
            }
            if model.loading { ProgressView() }
            else if model.nextOffset != nil {
                Button(session.text("Показать ещё", "Show more")) { Task { await load(reset: false) } }
                    .buttonStyle(BrandButtonStyle(.secondary))
            }
        }
        .task { await load(reset: true) }
    }

    private func load(reset: Bool) async {
        await model.load(reset: reset) { offset in
            try await api.search(visit: visit, cuisine: cuisine, excluding: excluded, offset: offset)
        }
    }
}

private struct RestaurantDetails: View {
    let api: any Reservations
    let session: SessionStore
    let card: RestaurantCard
    let select: () -> Void
    @State private var details: RestaurantCard?
    @State private var error: Error?

    var body: some View {
        BrandPage(session.text(card.nameRu, card.nameEn)) {
            RestaurantTile(restaurant: details ?? card, session: session)
            Text(session.text("Часовой пояс: ", "Time zone: ") + card.timeZone)
                .font(Brand.label).foregroundStyle(Brand.muted)
            if let error { BrandNotice(ReservationPresentation.error(error, session), isError: true) }
            ForEach(Array((details?.photos ?? []).enumerated()), id: \.offset) { _, url in
                RestaurantPhoto(url: url, session: session)
                    .clipShape(RoundedRectangle(cornerRadius: Brand.cardRadius))
            }
            NavigationLink {
                RestaurantReviewsPage(session: session, restaurantID: card.id, guest: true)
            } label: {
                BrandRow(session.text("Отзывы", "Reviews"), symbol: "star", showsChevron: true)
            }
            .buttonStyle(.plain)
            Button(session.text("Выбрать столик", "Choose a table"), action: select)
                .buttonStyle(BrandButtonStyle())
        }
        .task {
            do { details = try await api.restaurant(id: card.id) }
            catch { if !Task.isCancelled { self.error = error } }
        }
    }
}
