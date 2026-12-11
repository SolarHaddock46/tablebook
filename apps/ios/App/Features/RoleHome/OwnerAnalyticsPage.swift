import Charts
import DesignSystem
import Domain
import SwiftUI

struct OwnerAnalyticsPage: View {
    let session: SessionStore
    let restaurantID: String
    @State private var days = 30
    @State private var rows: [AnalyticsDay] = []
    @State private var failure = false
    @State private var busy = true

    var body: some View {
        BrandPage(session.text("Аналитика", "Analytics")) {
            Picker(session.text("Период", "Period"), selection: $days) {
                ForEach([7, 30, 90], id: \.self) { days in
                    Text(session.text("\(days) дн.", "\(days) days")).tag(days)
                }
            }
            .pickerStyle(.segmented)
            if busy {
                ProgressView()
            } else if failure {
                Button(session.text("Повторить", "Retry")) { Task { await load(days) } }
                    .buttonStyle(BrandButtonStyle(.secondary))
            } else if rows.isEmpty {
                StatusView(session.text("Нет данных", "No data"), symbol: "chart.bar")
            } else {
                summary
                BrandPanel {
                    Chart(rows) { row in
                        BarMark(x: .value(session.text("День", "Day"), row.day),
                                y: .value(session.text("Брони", "Bookings"), row.total))
                            .foregroundStyle(Brand.wine)
                    }
                    .chartXAxis(.hidden)
                    .frame(height: 180)
                    .accessibilityLabel(session.text("Брони по дням", "Bookings by day"))
                }
            }
        }
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task(id: days) { await load(days) }
    }

    private var summary: some View {
        let revenue = rows.compactMap(\.revenue)
        let peak = rows.compactMap(\.peak).max()
        let noData = session.text("Нет данных", "No data")
        return BrandPanel {
            BrandRow(session.text("Визиты", "Completed visits"),
                     detail: rows.reduce(0) { $0 + $1.completed }.formatted(), symbol: "checkmark.circle")
            BrandRow(session.text("Отмены", "Cancellations"),
                     detail: rows.reduce(0) { $0 + $1.cancelled }.formatted(), symbol: "xmark.circle")
            BrandRow(session.text("Внесённая выручка", "Reported revenue"),
                     detail: revenue.isEmpty ? noData : (Double(revenue.reduce(0, +)) / 100).formatted(.currency(code: "RUB")),
                     symbol: "rublesign.circle")
            BrandRow(session.text("Пиковая загрузка", "Peak occupancy"),
                     detail: peak.map { "\($0)%" } ?? noData, symbol: "chart.bar")
        }
    }

    private func load(_ period: Int) async {
        busy = true
        failure = false
        defer { if period == days { busy = false } }
        do {
            let loaded = try await session.analytics(id: restaurantID, days: period)
            if !Task.isCancelled { rows = loaded }
        } catch {
            if !Task.isCancelled { failure = true }
        }
    }
}

struct VisitRevenueForm: View {
    let session: SessionStore
    let booking: Reservation
    @State private var amount = ""
    @State private var busy = false
    @State private var message: String?
    @State private var failed = false

    @State private var reminderNotice: String?
    @State private var reminderFailed = false
    @State private var reminderBusy = false

    private var cents: Int? {
        let text = amount.replacingOccurrences(of: ",", with: ".")
        guard text.range(of: #"^\d{1,8}(\.\d{1,2})?$"#, options: .regularExpression) != nil,
              let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")),
              value * 100 <= Decimal(Int32.max) else { return nil }
        return NSDecimalNumber(decimal: value * 100).intValue
    }

    var body: some View {
        if session.access[booking.restaurantId]?.premium == true {
            BrandPanel(contentPadding: 16, spacing: 12) {
                BrandField(session.text("Выручка визита, ₽", "Visit revenue, RUB")) {
                    TextField("0,00", text: $amount).keyboardType(.decimalPad)
                }
                Button(session.text("Сохранить выручку", "Save revenue")) {
                    guard let cents else { return }
                    Task { await save(cents) }
                }
                .buttonStyle(BrandButtonStyle(.secondary))
                .disabled(cents == nil || busy)
                Button(session.text("Запланировать напоминание об отзыве", "Queue a review reminder")) {
                    Task { await enqueueReminder() }
                }
                .buttonStyle(BrandButtonStyle(.secondary))
                .disabled(reminderBusy || (reminderNotice != nil && !reminderFailed))
                if let reminderNotice { BrandNotice(reminderNotice, isError: reminderFailed) }
                if let message { BrandNotice(message, isError: failed) }
            }
        } else {
            Color.clear.frame(height: 0).task {
                try? await session.refreshPremium(id: booking.restaurantId)
            }
        }
    }

    private func enqueueReminder() async {
        reminderBusy = true
        defer { reminderBusy = false }
        do {
            try await session.enqueueReminder(id: booking.restaurantId, booking: booking.id)
            reminderFailed = false
            reminderNotice = session.text("Напоминание в очереди", "Reminder queued")
        } catch {
            reminderFailed = true
            reminderNotice = session.text("Не удалось запланировать напоминание", "Could not queue reminder")
        }
    }

    private func save(_ cents: Int) async {
        busy = true
        defer { busy = false }
        do {
            try await session.reportRevenue(id: booking.restaurantId, booking: booking.id, cents: cents)
            failed = false
            message = session.text("Выручка сохранена", "Revenue saved")
        } catch {
            failed = true
            message = session.text("Не удалось сохранить выручку", "Could not save revenue")
        }
    }
}
