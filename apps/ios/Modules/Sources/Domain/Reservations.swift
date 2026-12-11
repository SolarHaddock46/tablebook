import Foundation

public struct Visit: Codable, Hashable, Sendable {
    public var date: String
    public var time: String
    public var guests: Int

    public init(date: String, time: String, guests: Int) {
        self.date = date
        self.time = time
        self.guests = guests
    }
}

public struct ReservationPage<Item: Decodable & Sendable>: Decodable, Sendable {
    public let items: [Item]
    public let nextOffset: Int?

    public init(items: [Item], nextOffset: Int?) {
        self.items = items
        self.nextOffset = nextOffset
    }
}

public struct RestaurantCard: Decodable, Identifiable, Hashable, Sendable {
    public let id: String
    public let nameRu: String
    public let nameEn: String
    public let cuisineRu: String
    public let cuisineEn: String
    public let districtRu: String
    public let districtEn: String
    public let priceLevel: Int
    public let rating: Double
    public let timeZone: String
    public let coverUrl: URL?
    public let relaxed: [String]?
    public let photos: [URL]?

    public init(id: String, nameRu: String, nameEn: String,
                cuisineRu: String, cuisineEn: String, districtRu: String,
                districtEn: String, priceLevel: Int, rating: Double,
                timeZone: String, coverUrl: URL?, relaxed: [String]?,
                photos: [URL]?) {
        self.id = id
        self.nameRu = nameRu
        self.nameEn = nameEn
        self.cuisineRu = cuisineRu
        self.cuisineEn = cuisineEn
        self.districtRu = districtRu
        self.districtEn = districtEn
        self.priceLevel = priceLevel
        self.rating = rating
        self.timeZone = timeZone
        self.coverUrl = coverUrl
        self.relaxed = relaxed
        self.photos = photos
    }
}

public struct OwnedRestaurant: Decodable, Identifiable, Hashable, Sendable {
    public let id: String
    public let nameRu: String
    public let nameEn: String
    public let timeZone: String

    public init(id: String, nameRu: String, nameEn: String,
                timeZone: String) {
        self.id = id
        self.nameRu = nameRu
        self.nameEn = nameEn
        self.timeZone = timeZone
    }
}

public struct AvailableTable: Decodable, Identifiable, Hashable, Sendable {
    public let id: String
    public let zoneRu: String
    public let zoneEn: String
    public let capacity: Int

    public init(id: String, zoneRu: String, zoneEn: String,
                capacity: Int) {
        self.id = id
        self.zoneRu = zoneRu
        self.zoneEn = zoneEn
        self.capacity = capacity
    }
}

public struct AvailableTables: Decodable, Sendable {
    public let timeZone: String
    public let tables: [AvailableTable]

    public init(timeZone: String, tables: [AvailableTable]) {
        self.timeZone = timeZone
        self.tables = tables
    }
}

public struct Reservation: Decodable, Identifiable, Hashable, Sendable {
    public enum Status: String, Decodable, Sendable {
        case pending, confirmed, rejected, cancelled, completed
    }

    public let id: String
    public let restaurantId: String
    public let restaurantNameRu: String
    public let restaurantNameEn: String
    public let timeZone: String
    public let tableId: String
    public let date: String
    public let time: String
    public let guests: Int
    public let status: Status
    public let startsAt: Date
    public let cancellationDeadline: Date
    public let canCancel: Bool
    public let canComplete: Bool
    public let rejectionReason: String?
    public let guestName: String?
    public let guestPhone: String?
    public let note: String?

    public var visit: Visit { Visit(date: date, time: time, guests: guests) }

    public init(id: String, restaurantId: String, restaurantNameRu: String,
                restaurantNameEn: String, timeZone: String, tableId: String,
                date: String, time: String, guests: Int,
                status: Status, startsAt: Date, cancellationDeadline: Date,
                canCancel: Bool, canComplete: Bool, rejectionReason: String?,
                guestName: String?, guestPhone: String?, note: String?) {
        self.id = id
        self.restaurantId = restaurantId
        self.restaurantNameRu = restaurantNameRu
        self.restaurantNameEn = restaurantNameEn
        self.timeZone = timeZone
        self.tableId = tableId
        self.date = date
        self.time = time
        self.guests = guests
        self.status = status
        self.startsAt = startsAt
        self.cancellationDeadline = cancellationDeadline
        self.canCancel = canCancel
        self.canComplete = canComplete
        self.rejectionReason = rejectionReason
        self.guestName = guestName
        self.guestPhone = guestPhone
        self.note = note
    }
}

public struct ManualGuest: Encodable, Hashable, Sendable {
    public var name: String
    public var phone: String
    public var note: String

    public init(name: String, phone: String, note: String) {
        self.name = name
        self.phone = phone
        self.note = note
    }
}

public enum ReservationAction: String, Encodable, Sendable { case confirm, reject, cancel, complete }
public enum ReservationFilter: String, CaseIterable, Sendable { case pending, confirmed, all }

public protocol Reservations: Sendable {
    func search(visit: Visit, cuisine: String?, excluding: String?, offset: Int) async throws -> ReservationPage<RestaurantCard>
    func restaurant(id: String) async throws -> RestaurantCard
    func availability(id: String, visit: Visit) async throws -> AvailableTables
    func create(id: String, table: String, visit: Visit, key: UUID, alternative: Bool, guest: ManualGuest?) async throws -> Reservation
    func guestBookings(past: Bool, offset: Int) async throws -> ReservationPage<Reservation>
    func ownerBookings(id: String, date: String, filter: ReservationFilter, offset: Int) async throws -> ReservationPage<Reservation>
    func booking(id: String) async throws -> Reservation
    func change(id: String, action: ReservationAction, reason: String?) async throws -> Reservation
    func ownedRestaurants() async throws -> [OwnedRestaurant]
    func pendingCount(id: String) async throws -> Int
}
