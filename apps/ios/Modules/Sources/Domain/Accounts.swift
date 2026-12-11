import Foundation

public enum AccountRole: String, Codable, Sendable {
    case user
    case restaurantOwner = "restaurant_owner"
    case admin
}

public struct Account: Sendable {
    public let email: String
    public let role: AccountRole
    public let emailVerified: Bool
    public let locale: String

    public init(email: String, role: AccountRole, emailVerified: Bool, locale: String) {
        self.email = email
        self.role = role
        self.emailVerified = emailVerified
        self.locale = locale
    }
}

public protocol Accounts: Sendable {
    func restore() async throws -> Account?
    func login(email: String, password: String) async throws -> Account
    func register(email: String, password: String, role: AccountRole) async throws -> Account
    func resendVerification() async throws
    func confirmEmail(token: String) async throws
    func forgotPassword(email: String) async throws
    func resetPassword(token: String, password: String) async throws
    func restaurantEditor(id: String) async throws -> RestaurantEditor
    func saveRestaurant(_ editor: RestaurantEditor) async throws -> RestaurantEditor
    func photos(id: String, change: PhotoChange) async throws -> [EditorPhoto]
    func analytics(id: String, days: Int) async throws -> [AnalyticsDay]
    func enqueueReminder(id: String, booking: String) async throws
    func reportRevenue(id: String, booking: String, cents: Int) async throws
    func reviews(id: String, change: ReviewChange) async throws -> RestaurantReviews
    func reviewDestination(token: String) async throws -> String
    func blacklist(id: String, change: BlacklistChange) async throws -> [BlockedGuest]
    func premium(id: String) async throws -> PremiumAccess
    func setDemo(id: String, enabled: Bool) async throws -> PremiumAccess
    func profile() async throws -> GuestProfile
    func saveProfile(_ profile: GuestProfile) async throws -> GuestProfile
    func logout() async throws
}

public enum AccountError: Error, Sendable {
    case server(String)
    case invalidResponse
    case storage(OSStatus)
}

public struct GuestProfile: Sendable {
    public var name: String
    public var phone: String
    public var locale: String
    public var cuisines: [String]
    public var districts: [String]
    public var priceLevel: Int?

    public init(name: String, phone: String, locale: String, cuisines: [String], districts: [String], priceLevel: Int?) {
        self.name = name
        self.phone = phone
        self.locale = locale
        self.cuisines = cuisines
        self.districts = districts
        self.priceLevel = priceLevel
    }
}

public struct PremiumAccess: Sendable {
    public let premium: Bool
    public let demo: Bool
    public let demoAvailable: Bool

    public init(premium: Bool, demo: Bool, demoAvailable: Bool) {
        self.premium = premium
        self.demo = demo
        self.demoAvailable = demoAvailable
    }
}

public struct BlockedGuest: Identifiable, Sendable {
    public let id: String
    public let phone: String

    public init(id: String, phone: String) {
        self.id = id
        self.phone = phone
    }
}

public enum BlacklistChange: Sendable {
    case load, add(String), remove(String)
}

public struct GuestReview: Identifiable, Sendable {
    public let id: String
    public let rating: Int
    public let body: String?
    public let author: String?

    public init(id: String, rating: Int, body: String?, author: String?) {
        self.id = id
        self.rating = rating
        self.body = body
        self.author = author
    }
}

public struct RestaurantReviews: Sendable {
    public let items: [GuestReview]
    public let own: GuestReview?
    public let canReview: Bool

    public init(items: [GuestReview], own: GuestReview?, canReview: Bool) {
        self.items = items
        self.own = own
        self.canReview = canReview
    }
}

public enum ReviewChange: Sendable {
    case load, save(rating: Int, body: String), delete
}

public struct AnalyticsDay: Identifiable, Sendable {
    public var id: String { day }
    public let day: String
    public let total: Int
    public let completed: Int
    public let cancelled: Int
    public let revenue: Int?
    public let peak: Int?

    public init(day: String, total: Int, completed: Int, cancelled: Int, revenue: Int?, peak: Int?) {
        self.day = day
        self.total = total
        self.completed = completed
        self.cancelled = cancelled
        self.revenue = revenue
        self.peak = peak
    }
}
