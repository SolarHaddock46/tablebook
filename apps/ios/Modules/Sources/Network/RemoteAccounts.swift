import Domain
import Foundation

public actor RemoteAccounts: Accounts, Reservations {
    private let api: AccountAPI
    private let reservations: ReservationAPI
    private let keychain: Keychain
    private var session: Components.Schemas.MobileSession?
    private var refreshing: Task<Components.Schemas.MobileSession, Error>?

    public init(baseURL: URL, keychainService: String) {
        let accounts = AccountAPI(baseURL: baseURL)
        api = accounts
        reservations = ReservationAPI(accounts: accounts)
        keychain = Keychain(service: keychainService)
    }

    public func restore() async throws -> Account? {
        guard try keychain.read() != nil else { return nil }
        do {
            if session == nil { return try await refresh().user.account }
            return try await authorized { token in try await api.me(token: token) }.account
        } catch AccountError.server("UNAUTHORIZED") {
            try keychain.clear()
            session = nil
            return nil
        }
    }

    public func login(email: String, password: String) async throws -> Account {
        try save(await api.login(email: email, password: password)).user.account
    }

    public func register(email: String, password: String, role: AccountRole) async throws -> Account {
        guard let registrationRole = Components.Schemas.Registration.rolePayload(rawValue: role.rawValue) else {
            throw AccountError.server("INVALID_INPUT")
        }
        return try save(await api.register(email: email, password: password, role: registrationRole)).user.account
    }

    public func resendVerification() async throws {
        try await authorized { token in try await api.resendVerification(token: token) }
    }

    public func confirmEmail(token: String) async throws { try await api.confirmEmail(token: token) }
    public func forgotPassword(email: String) async throws { try await api.forgotPassword(email: email) }

    public func resetPassword(token: String, password: String) async throws {
        try await api.resetPassword(token: token, password: password)
        try keychain.clear()
        session = nil
    }

    public func restaurantEditor(id: String) async throws -> RestaurantEditor {
        try await authorized { token in
            switch try await api.client(token: token).getRestaurantEditor(path: .init(id: id)) {
            case .ok(let response): return try response.body.json.model
            case .default(_, let response): throw AccountError.server(try response.body.json.code)
            }
        }
    }

    public func saveRestaurant(_ editor: RestaurantEditor) async throws -> RestaurantEditor {
        guard let latitude = editor.latitude, let longitude = editor.longitude else {
            throw AccountError.server("INVALID_INPUT")
        }
        let input = Components.Schemas.RestaurantEditorInput(
            nameRu: editor.nameRu, nameEn: editor.nameEn, cuisineRu: editor.cuisineRu, cuisineEn: editor.cuisineEn,
            districtRu: editor.districtRu, districtEn: editor.districtEn, timeZone: editor.timeZone,
            priceLevel: editor.priceLevel, latitude: latitude, longitude: longitude, available: editor.available,
            tables: editor.tables.map { .init(id: $0.id, zoneRu: $0.zoneRu, zoneEn: $0.zoneEn, capacity: $0.capacity) }
        )
        return try await authorized { token in
            let client = api.client(token: token)
            if let id = editor.id {
                switch try await client.updateRestaurant(path: .init(id: id), body: .json(input)) {
                case .ok(let response): return try response.body.json.model
                case .default(_, let response): throw AccountError.server(try response.body.json.code)
                }
            }
            switch try await client.createRestaurant(body: .json(input)) {
            case .created(let response): return try response.body.json.model
            case .default(_, let response): throw AccountError.server(try response.body.json.code)
            }
        }
    }

    public func photos(id: String, change: PhotoChange) async throws -> [EditorPhoto] {
        try await authorized { token in
            let client = api.client(token: token)
            let items: [Components.Schemas.EditorPhoto]
            switch change {
            case .load:
                switch try await client.getEditorPhotos(path: .init(id: id)) {
                case .ok(let response): items = try response.body.json
                case .default(_, let response): throw AccountError.server(try response.body.json.code)
                }
            case .upload(let data):
                switch try await client.uploadEditorPhoto(path: .init(id: id), body: .binary(.init(data))) {
                case .ok(let response): items = try response.body.json
                case .default(_, let response): throw AccountError.server(try response.body.json.code)
                }
            default:
                let edit: Operations.editEditorPhotos.Input.Body.jsonPayload
                switch change {
                case .cover(let id): edit = .init(action: .cover, photoId: id)
                case .delete(let id): edit = .init(action: .delete, photoId: id)
                case .order(let ids): edit = .init(action: .order, photoIds: ids)
                case .load, .upload: throw AccountError.invalidResponse
                }
                switch try await client.editEditorPhotos(path: .init(id: id), body: .json(edit)) {
                case .ok(let response): items = try response.body.json
                case .default(_, let response): throw AccountError.server(try response.body.json.code)
                }
            }
            return items.map { EditorPhoto(id: $0.id, url: URL(string: $0.url, relativeTo: api.baseURL)?.absoluteURL, cover: $0.cover) }
        }
    }

    public func analytics(id: String, days: Int) async throws -> [AnalyticsDay] {
        try await authorized { token in
            switch try await api.client(token: token).readAnalytics(path: .init(id: id), query: .init(days: days)) {
            case .ok(let response):
                return try response.body.json.map {
                    AnalyticsDay(day: $0.day, total: $0.total, completed: $0.completed,
                                 cancelled: $0.cancelled, revenue: $0.revenue, peak: $0.peak)
                }
            case .default(_, let response): throw AccountError.server(try response.body.json.code)
            }
        }
    }

    public func enqueueReminder(id: String, booking: String) async throws {
        try await authorized { token in
            switch try await api.client(token: token).enqueueReminder(
                path: .init(id: id), body: .json(.init(bookingId: booking))
            ) {
            case .ok(let response):
                guard try response.body.json.ok else { throw AccountError.invalidResponse }
            case .default(_, let response): throw AccountError.server(try response.body.json.code)
            }
        }
    }

    public func reportRevenue(id: String, booking: String, cents: Int) async throws {
        try await authorized { token in
            switch try await api.client(token: token).reportRevenue(
                path: .init(id: id), body: .json(.init(bookingId: booking, revenueCents: cents))
            ) {
            case .ok(let response):
                guard try response.body.json.ok else { throw AccountError.invalidResponse }
            case .default(_, let response): throw AccountError.server(try response.body.json.code)
            }
        }
    }

    public func reviewDestination(token link: String) async throws -> String {
        try await authorized { token in
            switch try await api.client(token: token).resolveReviewLink(body: .json(.init(token: link))) {
            case .ok(let response): return try response.body.json.restaurantId
            case .default(_, let response): throw AccountError.server(try response.body.json.code)
            }
        }
    }

    public func reviews(id: String, change: ReviewChange) async throws -> RestaurantReviews {
        try await authorized { token in
            let client = api.client(token: token)
            let page: Components.Schemas.ReviewsPage
            switch change {
            case .load:
                switch try await client.listReviews(path: .init(id: id)) {
                case .ok(let response): page = try response.body.json
                case .default(_, let response): throw AccountError.server(try response.body.json.code)
                }
            case .save(let rating, let body):
                switch try await client.saveReview(path: .init(id: id), body: .json(.init(rating: rating, body: body))) {
                case .ok(let response): page = try response.body.json
                case .default(_, let response): throw AccountError.server(try response.body.json.code)
                }
            case .delete:
                switch try await client.deleteReview(path: .init(id: id)) {
                case .ok(let response): page = try response.body.json
                case .default(_, let response): throw AccountError.server(try response.body.json.code)
                }
            }
            return RestaurantReviews(items: page.items.map(\.review), own: page.own?.review, canReview: page.canReview)
        }
    }

    public func blacklist(id: String, change: BlacklistChange) async throws -> [BlockedGuest] {
        try await authorized { token in
            let client = api.client(token: token)
            let entries: [Components.Schemas.BlockedGuest]
            switch change {
            case .load:
                switch try await client.listBlacklist(path: .init(id: id)) {
                case .ok(let response): entries = try response.body.json
                case .default(_, let response): throw AccountError.server(try response.body.json.code)
                }
            case .add(let phone):
                switch try await client.addBlacklist(path: .init(id: id), body: .json(.init(guest_phone: phone))) {
                case .ok(let response): entries = try response.body.json
                case .default(_, let response): throw AccountError.server(try response.body.json.code)
                }
            case .remove(let entry):
                switch try await client.removeBlacklist(path: .init(id: id), query: .init(entry: entry)) {
                case .ok(let response): entries = try response.body.json
                case .default(_, let response): throw AccountError.server(try response.body.json.code)
                }
            }
            return entries.map { BlockedGuest(id: $0.id, phone: $0.guest_phone) }
        }
    }

    public func premium(id: String) async throws -> PremiumAccess {
        try await authorized { token in
            switch try await api.client(token: token).getPremium(path: .init(id: id)) {
            case .ok(let response): return try response.body.json.access
            case .default(_, let response): throw AccountError.server(try response.body.json.code)
            }
        }
    }

    public func setDemo(id: String, enabled: Bool) async throws -> PremiumAccess {
        try await authorized { token in
            switch try await api.client(token: token).setPremiumDemo(path: .init(id: id), body: .json(.init(enabled: enabled))) {
            case .ok(let response): return try response.body.json.access
            case .default(_, let response): throw AccountError.server(try response.body.json.code)
            }
        }
    }

    public func profile() async throws -> GuestProfile {
        try await authorized { token in try await api.me(token: token).profile }
    }

    public func saveProfile(_ profile: GuestProfile) async throws -> GuestProfile {
        try await authorized { token in
            let body = Components.Schemas.ProfileUpdate(
                full_name: profile.name.isEmpty ? nil : profile.name,
                phone: profile.phone.isEmpty ? nil : profile.phone,
                locale: profile.locale == "en" ? .en : .ru,
                preferred_cuisines: profile.cuisines,
                preferred_districts: profile.districts,
                preferred_price_level: profile.priceLevel
            )
            switch try await api.client(token: token).updateProfile(body: .json(body)) {
            case .ok(let response): return try response.body.json.profile
            case .default(_, let response): throw AccountError.server(try response.body.json.code)
            }
        }
    }

    public func logout() async throws {
        if let token = try keychain.read() { try await api.logout(token: token) }
        try keychain.clear()
        session = nil
    }

    public func search(visit: Visit, cuisine: String?, excluding: String?, offset: Int) async throws -> ReservationPage<RestaurantCard> {
        try await authorized { token in
            try await reservations.search(token: token, visit: visit, cuisine: cuisine, excluding: excluding, offset: offset)
        }
    }

    public func restaurant(id: String) async throws -> RestaurantCard {
        try await authorized { token in try await reservations.restaurant(token: token, id: id) }
    }

    public func availability(id: String, visit: Visit) async throws -> AvailableTables {
        try await authorized { token in try await reservations.availability(token: token, id: id, visit: visit) }
    }

    public func create(id: String, table: String, visit: Visit, key: UUID, alternative: Bool, guest: ManualGuest?) async throws -> Reservation {
        try await authorized { token in
            try await reservations.create(token: token, id: id, table: table, visit: visit, key: key,
                                          alternative: alternative, guest: guest)
        }
    }

    public func guestBookings(past: Bool, offset: Int) async throws -> ReservationPage<Reservation> {
        try await authorized { token in
            try await reservations.bookings(token: token, query: .init(offset: offset, period: past ? .past : .upcoming))
        }
    }

    public func ownerBookings(id: String, date: String, filter: ReservationFilter, offset: Int) async throws -> ReservationPage<Reservation> {
        try await authorized { token in
            try await reservations.bookings(token: token, query: .init(offset: offset, restaurantId: id, date: date,
                                                                       filter: .init(rawValue: filter.rawValue)))
        }
    }

    public func booking(id: String) async throws -> Reservation {
        try await authorized { token in try await reservations.booking(token: token, id: id) }
    }

    public func change(id: String, action: ReservationAction, reason: String?) async throws -> Reservation {
        try await authorized { token in try await reservations.change(token: token, id: id, action: action, reason: reason) }
    }

    public func ownedRestaurants() async throws -> [OwnedRestaurant] {
        try await authorized { token in try await reservations.ownedRestaurants(token: token) }
    }

    public func pendingCount(id: String) async throws -> Int {
        try await authorized { token in try await reservations.pendingCount(token: token, id: id) }
    }

    private func authorized<Result>(_ operation: (String) async throws -> Result) async throws -> Result {
        let current: Components.Schemas.MobileSession
        if let session { current = session } else { current = try await refresh() }
        do {
            return try await operation(current.accessToken)
        } catch AccountError.server("UNAUTHORIZED") {
            let renewed: Components.Schemas.MobileSession
            if let session, session.accessToken != current.accessToken {
                renewed = session
            } else {
                renewed = try await refresh()
            }
            return try await operation(renewed.accessToken)
        }
    }

    private func refresh() async throws -> Components.Schemas.MobileSession {
        if let refreshing { return try await refreshing.value }
        guard let token = try keychain.read() else { throw AccountError.server("UNAUTHORIZED") }
        let task = Task { try save(await api.refresh(token: token)) }
        refreshing = task
        defer { refreshing = nil }
        return try await task.value
    }

    private func save(_ newSession: Components.Schemas.MobileSession) throws -> Components.Schemas.MobileSession {
        try keychain.write(newSession.refreshToken)
        session = newSession
        return newSession
    }
}

private extension Components.Schemas.Account {
    var profile: GuestProfile {
        GuestProfile(name: full_name ?? "", phone: phone ?? "", locale: locale.rawValue,
                     cuisines: preferred_cuisines ?? [], districts: preferred_districts ?? [],
                     priceLevel: preferred_price_level)
    }

    var account: Account {
        Account(email: email, role: AccountRole(rawValue: role.rawValue) ?? .admin,
                emailVerified: email_verified, locale: locale.rawValue)
    }
}

private extension Components.Schemas.PremiumStatus {
    var access: PremiumAccess {
        PremiumAccess(premium: premium, demo: demo, demoAvailable: demoAvailable)
    }
}

private extension Components.Schemas.GuestReview {
    var review: GuestReview { GuestReview(id: id, rating: rating, body: body, author: author) }
}

private extension Components.Schemas.RestaurantEditorResult {
    var model: RestaurantEditor {
        var result = RestaurantEditor()
        result.id = id
        result.nameRu = editor.nameRu
        result.nameEn = editor.nameEn
        result.cuisineRu = editor.cuisineRu
        result.cuisineEn = editor.cuisineEn
        result.districtRu = editor.districtRu
        result.districtEn = editor.districtEn
        result.priceLevel = editor.priceLevel
        result.latitude = editor.latitude
        result.longitude = editor.longitude
        result.timeZone = editor.timeZone
        result.available = editor.available
        result.tables = editor.tables.map {
            EditorTable(id: $0.id, zoneRu: $0.zoneRu, zoneEn: $0.zoneEn, capacity: $0.capacity)
        }
        return result
    }
}
