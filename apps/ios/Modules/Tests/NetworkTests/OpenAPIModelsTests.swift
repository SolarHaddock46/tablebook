import Foundation
@testable import Network
import Testing

@Test func decodesUnverifiedOwnerFromServerContract() throws {
    let payload = Data("""
    {"email":"owner@example.test","role":"restaurant_owner","email_verified":false,"locale":"ru"}
    """.utf8)
    let account = try JSONDecoder().decode(Components.Schemas.Account.self, from: payload)
    #expect(account.role.rawValue == "restaurant_owner")
    #expect(!account.email_verified)
}

@Test func decodesStructuredValidationErrors() throws {
    let payload = Data("""
    {"code":"INVALID_INPUT","requestId":"test","fieldErrors":{"email":["Invalid email"]}}
    """.utf8)
    let error = try JSONDecoder().decode(Components.Schemas.ErrorBody.self, from: payload)
    #expect(error.code == "INVALID_INPUT")
    #expect(error.requestId == "test")
}

@Test func decodesBookingResponsesWithServerTimestamps() throws {
    let decoder = JSONDecoder()
    let transcoder = APIDateTranscoder()
    decoder.dateDecodingStrategy = .custom { decoder in
        let value = try decoder.singleValueContainer().decode(String.self)
        return try transcoder.decode(value)
    }

    let booking = """
    {
      "id":"a", "restaurantId":"b", "restaurantNameRu":"Лён", "restaurantNameEn":"Linen",
      "timeZone":"Europe/Moscow", "tableId":"7", "date":"2026-12-09", "time":"15:00",
      "guests":2, "status":"pending", "startsAt":"2026-12-09T12:00:00.000Z",
      "cancellationDeadline":"2026-12-09T08:00:00Z", "canCancel":true, "canComplete":false,
      "isManual":false, "guestName":null, "guestPhone":null, "note":null, "rejectionReason":null
    }
    """
    let created = try decoder.decode(Components.Schemas.Reservation.self, from: Data(booking.utf8))
    let page = try decoder.decode(Components.Schemas.ReservationPage.self,
                                  from: Data("{\"items\":[\(booking)],\"nextOffset\":null}".utf8))
    #expect(page.items == [created])
    #expect(created.startsAt.timeIntervalSince(created.cancellationDeadline) == 4 * 3600)
}

@Test func profileReplacementOmitsClearedFields() throws {
    let update = Components.Schemas.ProfileUpdate(
        full_name: nil, phone: nil, locale: .en, preferred_cuisines: [],
        preferred_districts: [], preferred_price_level: nil
    )
    let object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(update)) as? [String: Any])
    #expect(object["full_name"] == nil)
    #expect(object["phone"] == nil)
    #expect(object["preferred_price_level"] == nil)
    #expect(object["locale"] as? String == "en")
}
