import DesignSystem
import Domain
import SwiftUI

@MainActor
enum ReservationPresentation {
    static func date(_ date: Date, zone: TimeZone = .current) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        formatter.timeZone = zone
        return formatter.string(from: date)
    }

    static func time(_ date: Date, zone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    static func date(from visit: Visit, zone: TimeZone = .current) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.date(from: visit.date + " " + visit.time)
    }

    static func error(_ error: Error, _ session: SessionStore) -> String {
        switch error {
        case AccountError.server("SLOT_TAKEN"):
            session.text("Столик больше недоступен. Выберите другое время.", "This table is no longer available. Choose another time.")
        case AccountError.server("BOOKING_LIMIT_REACHED"), AccountError.server("NO_SUBSCRIPTION"):
            session.text("Ресторан достиг лимита заявок.", "The restaurant has reached its booking limit.")
        case AccountError.server("INVALID_INPUT"):
            session.text("Проверьте данные формы.", "Check the form details.")
        case AccountError.server("CANCELLATION_UNAVAILABLE"):
            session.text("Срок отмены истёк или статус изменился.", "The cancellation deadline passed or the status changed.")
        case AccountError.server("INVALID_STATUS"):
            session.text("Статус заявки уже изменился.", "The reservation status has changed.")
        case AccountError.server("GUEST_BLACKLISTED"):
            session.text("Ресторан не может принять эту заявку.", "The restaurant cannot accept this reservation.")
        case AccountError.server("UNAUTHORIZED"):
            session.text("Сессия истекла. Войдите снова.", "Your session expired. Sign in again.")
        case is URLError:
            session.text("Сервер недоступен. Повторите попытку.", "The server is unavailable. Try again.")
        default:
            session.text("Не удалось выполнить действие.", "Could not complete the request.")
        }
    }

    static func visit(_ visit: Visit, _ session: SessionStore) -> String {
        "\(visit.date) · \(visit.time) · \(visit.guests) " + session.text("гост.", "guests")
    }
}

struct ReservationStatus: View {
    let status: Reservation.Status
    let session: SessionStore

    var body: some View {
        let (title, foreground, background) = presentation
        Label {
            Text(title)
        } icon: {
            Circle().fill(foreground).frame(width: 6, height: 6).accessibilityHidden(true)
        }
        .font(Brand.captionStrong)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .foregroundStyle(foreground)
        .background(background, in: Capsule())
    }

    private var presentation: (String, Color, Color) {
        switch status {
        case .pending: (session.text("Ожидает", "Pending"), Brand.pending, Brand.pendingBackground)
        case .confirmed: (session.text("Подтверждена", "Confirmed"), Brand.success, Brand.successBackground)
        case .rejected: (session.text("Отклонена", "Declined"), Brand.error, Brand.errorBackground)
        case .cancelled: (session.text("Отменена", "Cancelled"), Brand.neutral, Brand.neutralBackground)
        case .completed: (session.text("Визит состоялся", "Completed"), Brand.neutral, Brand.neutralBackground)
        }
    }
}

struct ReservationRow: View {
    let booking: Reservation
    let session: SessionStore
    let owner: Bool

    var body: some View {
        BrandPanel {
            HStack(alignment: .top, spacing: 16) {
                Text(booking.time).font(Brand.action.monospacedDigit()).foregroundStyle(Brand.wine)
                VStack(alignment: .leading, spacing: 6) {
                    Text(owner ? booking.guestName ?? session.text("Гость", "Guest")
                         : session.text(booking.restaurantNameRu, booking.restaurantNameEn))
                        .font(Brand.action)
                    Text(booking.date + " · " + session.text("\(booking.guests) гост.", "\(booking.guests) guests"))
                        .font(Brand.caption).foregroundStyle(Brand.muted)
                    ReservationStatus(status: booking.status, session: session)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(Brand.caption).foregroundStyle(Brand.wine)
                    .accessibilityHidden(true)
            }
            .padding(12)
            .contentShape(Rectangle())
        }
    }
}

struct VisitControls: View {
    @Binding var date: Date
    @Binding var guests: Int
    let session: SessionStore
    var zone: TimeZone = .current

    var body: some View {
        VStack(spacing: 12) {
            DatePicker(session.text("Дата", "Date"), selection: $date, displayedComponents: .date)
            DatePicker(session.text("Время", "Time"), selection: $date, displayedComponents: .hourAndMinute)
            Stepper(session.text("Гости · \(guests)", "Guests · \(guests)"), value: $guests, in: 1...20)
        }
        .environment(\.timeZone, zone)
        .font(Brand.label)
    }
}

struct RestaurantTile: View {
    let restaurant: RestaurantCard
    let session: SessionStore

    var body: some View {
        BrandPanel {
            RestaurantPhoto(url: restaurant.coverUrl, session: session)
            VStack(alignment: .leading, spacing: 6) {
                Text(session.text(restaurant.nameRu, restaurant.nameEn))
                    .font(Brand.cardTitle).foregroundStyle(Brand.wine)
                Text(session.text(restaurant.cuisineRu, restaurant.cuisineEn) + " · " +
                     session.text(restaurant.districtRu, restaurant.districtEn))
                    .font(Brand.label).foregroundStyle(Brand.muted)
                Label(restaurant.rating.formatted(), systemImage: "star")
                    .font(Brand.captionStrong).foregroundStyle(Brand.wine)
                if let relaxed = restaurant.relaxed, !relaxed.isEmpty {
                    Text(session.text("Ослаблены фильтры: ", "Relaxed filters: ") + relaxed.map { field in
                        switch field {
                        case "cuisine": session.text("кухня", "cuisine")
                        case "district": session.text("район", "district")
                        default: session.text("цена", "price")
                        }
                    }.joined(separator: ", "))
                    .font(Brand.caption).foregroundStyle(Brand.muted)
                }
            }
            .padding(12)
        }
    }
}

struct RestaurantPhoto: View {
    let url: URL?
    let session: SessionStore

    var body: some View {
        Color.clear.aspectRatio(16.0 / 9.0, contentMode: .fit)
            .overlay {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        ZStack {
                            Brand.neutralBackground
                            Label(session.text("Фото пока нет", "No photo yet"), systemImage: "photo")
                                .font(Brand.label).foregroundStyle(Brand.wine)
                        }
                    }
                }
            }
            .clipped()
    }
}
