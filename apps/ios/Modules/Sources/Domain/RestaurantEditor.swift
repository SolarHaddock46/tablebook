import Foundation

public struct EditorTable: Identifiable, Sendable {
    public var id: String
    public var zoneRu: String
    public var zoneEn: String
    public var capacity: Int

    public init(id: String = UUID().uuidString, zoneRu: String = "", zoneEn: String = "", capacity: Int = 2) {
        self.id = id
        self.zoneRu = zoneRu
        self.zoneEn = zoneEn
        self.capacity = capacity
    }
}

public struct RestaurantEditor: Sendable {
    public var id: String?
    public var nameRu = ""
    public var nameEn = ""
    public var cuisineRu = ""
    public var cuisineEn = ""
    public var districtRu = ""
    public var districtEn = ""
    public var priceLevel = 2
    public var latitude: Double?
    public var longitude: Double?
    public var timeZone = TimeZone.current.identifier
    public var available = false
    public var tables: [EditorTable] = []

    public init() {}
}

public struct EditorPhoto: Identifiable, Sendable {
    public let id: String
    public let url: URL?
    public let cover: Bool

    public init(id: String, url: URL?, cover: Bool) {
        self.id = id
        self.url = url
        self.cover = cover
    }
}

public enum PhotoChange: Sendable {
    case load, upload(Data), cover(String), delete(String), order([String])
}
