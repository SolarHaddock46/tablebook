import Domain
import Foundation

struct ReservationAPI: Sendable {
    let accounts: AccountAPI

    func search(token: String, visit: Visit, cuisine: String?, excluding: String?, offset: Int) async throws -> ReservationPage<RestaurantCard> {
        let query = Operations.searchReservationsCatalog.Input.Query(
            date: visit.date, time: visit.time, guests: visit.guests, offset: offset, cuisine: cuisine, exclude: excluding
        )
        switch try await accounts.client(token: token).searchReservationsCatalog(query: query) {
        case .ok(let response):
            let page = try response.body.json
            return ReservationPage(items: page.items.map { $0.card(relativeTo: accounts.baseURL) }, nextOffset: page.nextOffset)
        case .default(_, let response): throw AccountError.server(try response.body.json.code)
        }
    }

    func restaurant(token: String, id: String) async throws -> RestaurantCard {
        switch try await accounts.client(token: token).getReservationRestaurant(path: .init(id: id)) {
        case .ok(let response): return try response.body.json.card(relativeTo: accounts.baseURL)
        case .default(_, let response): throw AccountError.server(try response.body.json.code)
        }
    }

    func availability(token: String, id: String, visit: Visit) async throws -> AvailableTables {
        let query = Operations.getReservationAvailability.Input.Query(date: visit.date, time: visit.time, guests: visit.guests)
        switch try await accounts.client(token: token).getReservationAvailability(path: .init(id: id), query: query) {
        case .ok(let response):
            let result = try response.body.json
            return AvailableTables(timeZone: result.timeZone, tables: result.tables.map {
                AvailableTable(id: $0.id, zoneRu: $0.zoneRu, zoneEn: $0.zoneEn, capacity: $0.capacity)
            })
        case .default(_, let response): throw AccountError.server(try response.body.json.code)
        }
    }

    func create(token: String, id: String, table: String, visit: Visit, key: UUID, alternative: Bool,
                guest: ManualGuest?) async throws -> Reservation {
        let body = Components.Schemas.ReservationCreate(
            date: visit.date, time: visit.time, guests: visit.guests, restaurantId: id, tableId: table,
            source: alternative ? .ai_hyphen_alternative : .direct,
            manual: guest.map { .init(name: $0.name, phone: $0.phone, note: $0.note) }
        )
        switch try await accounts.client(token: token).createReservation(
            headers: .init(Idempotency_hyphen_Key: key.uuidString), body: .json(body)
        ) {
        case .created(let response): return try response.body.json.reservation()
        case .default(_, let response): throw AccountError.server(try response.body.json.code)
        }
    }

    func bookings(token: String, query: Operations.listReservations.Input.Query) async throws -> ReservationPage<Reservation> {
        switch try await accounts.client(token: token).listReservations(query: query) {
        case .ok(let response):
            let page = try response.body.json
            return try ReservationPage(items: page.items.map { try $0.reservation() }, nextOffset: page.nextOffset)
        case .default(_, let response): throw AccountError.server(try response.body.json.code)
        }
    }

    func booking(token: String, id: String) async throws -> Reservation {
        switch try await accounts.client(token: token).getReservation(path: .init(id: id)) {
        case .ok(let response): return try response.body.json.reservation()
        case .default(_, let response): throw AccountError.server(try response.body.json.code)
        }
    }

    func change(token: String, id: String, action: ReservationAction, reason: String?) async throws -> Reservation {
        guard let command = Components.Schemas.ReservationMutation.actionPayload(rawValue: action.rawValue) else {
            throw AccountError.invalidResponse
        }
        switch try await accounts.client(token: token).mutateReservation(path: .init(id: id), body: .json(.init(action: command, reason: reason))) {
        case .ok(let response): return try response.body.json.reservation()
        case .default(_, let response): throw AccountError.server(try response.body.json.code)
        }
    }

    func ownedRestaurants(token: String) async throws -> [OwnedRestaurant] {
        switch try await accounts.client(token: token).getReservationOwnerRestaurants() {
        case .ok(let response):
            return try response.body.json.map {
                OwnedRestaurant(id: $0.id, nameRu: $0.nameRu, nameEn: $0.nameEn, timeZone: $0.timeZone)
            }
        case .default(_, let response): throw AccountError.server(try response.body.json.code)
        }
    }

    func pendingCount(token: String, id: String) async throws -> Int {
        switch try await accounts.client(token: token).getReservationPendingCount(path: .init(id: id)) {
        case .ok(let response): return try response.body.json.count
        case .default(_, let response): throw AccountError.server(try response.body.json.code)
        }
    }
}

private extension Components.Schemas.ReservationHit {
    func card(relativeTo baseURL: URL) -> RestaurantCard {
        RestaurantCard(id: id, nameRu: nameRu, nameEn: nameEn, cuisineRu: cuisineRu, cuisineEn: cuisineEn,
                       districtRu: districtRu, districtEn: districtEn, priceLevel: priceLevel, rating: rating,
                       timeZone: timeZone, coverUrl: coverUrl.flatMap { URL(string: $0, relativeTo: baseURL)?.absoluteURL },
                       relaxed: relaxed.map(\.rawValue), photos: nil)
    }
}

private extension Components.Schemas.ReservationRestaurant {
    func card(relativeTo baseURL: URL) -> RestaurantCard {
        RestaurantCard(id: id, nameRu: nameRu, nameEn: nameEn, cuisineRu: cuisineRu, cuisineEn: cuisineEn,
                       districtRu: districtRu, districtEn: districtEn, priceLevel: priceLevel, rating: rating,
                       timeZone: timeZone, coverUrl: coverUrl.flatMap { URL(string: $0, relativeTo: baseURL)?.absoluteURL },
                       relaxed: nil, photos: photos.compactMap { URL(string: $0, relativeTo: baseURL)?.absoluteURL })
    }
}

private extension Components.Schemas.Reservation {
    func reservation() throws -> Reservation {
        guard let status = Reservation.Status(rawValue: status.rawValue) else { throw AccountError.invalidResponse }
        return Reservation(id: id, restaurantId: restaurantId, restaurantNameRu: restaurantNameRu,
                           restaurantNameEn: restaurantNameEn, timeZone: timeZone, tableId: tableId, date: date,
                           time: time, guests: guests, status: status, startsAt: startsAt,
                           cancellationDeadline: cancellationDeadline, canCancel: canCancel, canComplete: canComplete,
                           rejectionReason: rejectionReason, guestName: guestName, guestPhone: guestPhone, note: note)
    }
}
