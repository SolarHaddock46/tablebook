import DesignSystem
import Domain
import SwiftUI

struct BookingDetails: View {
    let api: any Reservations
    let session: SessionStore
    let owner: Bool
    let repeatBooking: ((Reservation) -> Void)?
    let changed: () -> Void
    @State private var model: ReservationDetailModel
    @State private var confirmingCancellation = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var rejecting = false
    @State private var reason = ""

    init(api: any Reservations, session: SessionStore, initial: Reservation, owner: Bool,
         repeatBooking: ((Reservation) -> Void)? = nil, changed: @escaping () -> Void) {
        self.api = api
        self.session = session
        self.owner = owner
        self.repeatBooking = repeatBooking
        self.changed = changed
        _model = State(initialValue: ReservationDetailModel(initial))
    }

    var body: some View {
        let booking = model.booking
        BrandPage(owner ? session.text("Детали заявки", "Request details") : session.text("Детали брони", "Booking details")) {
            Text(owner ? booking.guestName ?? session.text("Гость", "Guest")
                 : session.text(booking.restaurantNameRu, booking.restaurantNameEn))
                .font(Brand.cardTitle).foregroundStyle(Brand.wine)
            ReservationStatus(status: booking.status, session: session)
            BrandPanel {
                BrandRow(session.text("Визит", "Visit"),
                         detail: ReservationPresentation.visit(booking.visit, session), symbol: "calendar")
                Divider()
                BrandRow(session.text("Столик", "Table"), detail: booking.tableId, symbol: "rectangle")
                Divider()
                BrandRow(session.text("Часовой пояс", "Time zone"), detail: booking.timeZone, symbol: "clock")
                if owner, let phone = booking.guestPhone, !phone.isEmpty {
                    Divider()
                    BrandRow(session.text("Телефон", "Phone"), detail: phone, symbol: "phone")
                }
                if owner, let note = booking.note, !note.isEmpty {
                    Divider()
                    BrandRow(session.text("Заметка", "Note"), detail: note, symbol: "note.text")
                }
            }
            if owner && booking.status == .completed {
                VisitRevenueForm(session: session, booking: booking)
            }
            if let rejection = booking.rejectionReason {
                BrandNotice(rejection == "slot_taken"
                    ? session.text("Столик на это время заняли.", "The table is taken for this time.")
                    : rejection, isError: true)
            }
            if let error = model.error {
                BrandNotice(ReservationPresentation.error(error, session), isError: true)
            }
            if model.working { ProgressView() }
            if owner {
                ownerActions
            } else {
                guestActions
            }
        }
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task { await model.refresh(api: api) }
        .refreshable { await model.refresh(api: api) }
        .task(id: confirmingCancellation) {
            guard confirmingCancellation else { return }
            do {
                try await Task.sleep(for: .seconds(5))
                confirmingCancellation = false
            } catch {}
        }
        .onDisappear { confirmingCancellation = false }
        .alert(session.text("Причина отказа", "Reason for declining"), isPresented: $rejecting) {
            TextField(session.text("Причина видна гостю", "The guest will see the reason"), text: $reason)
            Button(session.text("Назад", "Back"), role: .cancel) {}
            Button(session.text("Отклонить", "Decline"), role: .destructive) {
                change(.reject, reason: reason.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            .disabled(reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    @ViewBuilder private var ownerActions: some View {
        Group {
            if model.booking.status == .pending {
                Button(session.text("Подтвердить заявку", "Confirm request")) { change(.confirm) }
                    .buttonStyle(BrandButtonStyle())
                Button(session.text("Отклонить заявку", "Decline request")) { reason = ""; rejecting = true }
                    .buttonStyle(BrandButtonStyle(.destructive))
            }
            if model.booking.canComplete {
                Button(session.text("Отметить визит состоявшимся", "Mark visit completed")) { change(.complete) }
                    .buttonStyle(BrandButtonStyle(.secondary))
            }
        }
        .disabled(model.working)
    }

    @ViewBuilder private var guestActions: some View {
        let booking = model.booking
        Group {
            if booking.status == .confirmed {
                let deadline = booking.cancellationDeadline
                Text(session.text("Отмена доступна до ", "Cancel by ") +
                    ReservationPresentation.date(deadline, zone: TimeZone(identifier: booking.timeZone) ?? .current) + " · " +
                    ReservationPresentation.time(deadline, zone: TimeZone(identifier: booking.timeZone) ?? .current))
                    .font(Brand.caption).foregroundStyle(Brand.muted)
            }
            if let repeatBooking {
                Button(session.text("Повторить бронь", "Book again")) { repeatBooking(booking) }
                    .buttonStyle(BrandButtonStyle(.secondary))
            }
            if booking.canCancel {
                Button {
                    if confirmingCancellation {
                        confirmingCancellation = false
                        change(.cancel)
                    } else {
                        confirmingCancellation = true
                    }
                } label: {
                    if confirmingCancellation {
                        Label(session.text("Подтвердить отмену", "Confirm cancellation"),
                              systemImage: "exclamationmark.triangle")
                    } else {
                        Text(session.text("Отменить бронь", "Cancel booking"))
                    }
                }
                .buttonStyle(BrandButtonStyle(confirmingCancellation ? .destructiveProminent : .destructive))
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: confirmingCancellation)
            }
        }
        .disabled(model.working)
    }

    private func change(_ action: ReservationAction, reason: String? = nil) {
        Task {
            await model.change(api: api, action: action, reason: reason)
            changed()
        }
    }
}
