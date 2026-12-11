import Domain
import Foundation
import Observation

@MainActor @Observable
final class ReservationListModel<Item: Decodable & Sendable> {
    private(set) var rows: [Item] = []
    private(set) var nextOffset: Int?
    private(set) var loading = false
    private(set) var error: Error?
    private var generation = UUID()

    func load(reset: Bool, fetch: (Int) async throws -> ReservationPage<Item>) async {
        if reset {
            generation = UUID()
            rows = []
            nextOffset = nil
        } else if loading || nextOffset == nil {
            return
        }
        let request = generation
        loading = true
        error = nil
        defer { if generation == request { loading = false } }
        do {
            let page = try await fetch(reset ? 0 : nextOffset ?? 0)
            guard !Task.isCancelled, generation == request else { return }
            rows.append(contentsOf: page.items)
            nextOffset = page.nextOffset
        } catch {
            if !Task.isCancelled && generation == request { self.error = error }
        }
    }
}

@MainActor @Observable
final class ReservationFormModel {
    private struct Draft: Equatable {
        let restaurant: String
        let visit: Visit
        let table: String
        let guest: ManualGuest?
        let alternative: Bool
    }

    var table: AvailableTable?
    private(set) var options: [AvailableTable] = []
    private(set) var loading = false
    private(set) var sending = false
    private(set) var error: Error?
    private(set) var booking: Reservation?
    private var draft: Draft?
    private var key = UUID()
    private var request = UUID()

    func load(api: any Reservations, restaurant: String, visit: Visit) async {
        let generation = UUID()
        request = generation
        loading = true
        error = nil
        table = nil
        options = []
        defer { if request == generation { loading = false } }
        do {
            let available = try await api.availability(id: restaurant, visit: visit)
            if !Task.isCancelled && request == generation { options = available.tables }
        } catch {
            if !Task.isCancelled && request == generation { self.error = error }
        }
    }

    func submit(api: any Reservations, restaurant: String, visit: Visit, guest: ManualGuest? = nil,
                alternative: Bool = false) async {
        guard let table, !sending else { return }
        let proposed = Draft(restaurant: restaurant, visit: visit, table: table.id, guest: guest, alternative: alternative)
        if draft != proposed {
            draft = proposed
            key = UUID()
        }
        sending = true
        error = nil
        defer { sending = false }
        do {
            booking = try await api.create(id: restaurant, table: table.id, visit: visit, key: key,
                                           alternative: alternative, guest: guest)
        } catch {
            self.error = error
        }
    }
}

@MainActor @Observable
final class ReservationDetailModel {
    var booking: Reservation
    private(set) var error: Error?
    private(set) var working = false
    private var revision = 0

    init(_ booking: Reservation) { self.booking = booking }

    func refresh(api: any Reservations) async {
        guard !working else { return }
        let currentRevision = revision
        do {
            let current = try await api.booking(id: booking.id)
            guard !Task.isCancelled, revision == currentRevision else { return }
            booking = current
            error = nil
        } catch {
            if !Task.isCancelled && revision == currentRevision { self.error = error }
        }
    }

    func change(api: any Reservations, action: ReservationAction, reason: String? = nil) async {
        guard !working else { return }
        revision += 1
        working = true
        error = nil
        defer { working = false }
        do { booking = try await api.change(id: booking.id, action: action, reason: reason) }
        catch {
            let failure = error
            if let current = try? await api.booking(id: booking.id) { booking = current }
            self.error = failure
        }
    }
}
