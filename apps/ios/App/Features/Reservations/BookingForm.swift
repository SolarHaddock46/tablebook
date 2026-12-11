import DesignSystem
import Domain
import SwiftUI

struct BookingForm: View {
    let api: any Reservations
    let session: SessionStore
    let restaurant: String
    let restaurantName: String
    let timeZone: String
    let alternative: Bool
    let manual: Bool
    let alternatives: ((Visit) -> Void)?
    let completed: (Reservation) -> Void
    @State private var date: Date
    @State private var guests: Int
    @State private var name = ""
    @State private var phone = ""
    @State private var note = ""
    @State private var retry = 0
    @State private var model = ReservationFormModel()

    init(api: any Reservations, session: SessionStore, restaurant: String, restaurantName: String,
         timeZone: String, visit: Visit, alternative: Bool = false, manual: Bool,
         alternatives: ((Visit) -> Void)? = nil, completed: @escaping (Reservation) -> Void) {
        self.api = api
        self.session = session
        self.restaurant = restaurant
        self.restaurantName = restaurantName
        self.timeZone = timeZone
        self.alternative = alternative
        self.manual = manual
        self.alternatives = alternatives
        self.completed = completed
        _date = State(initialValue: ReservationPresentation.date(from: visit, zone: TimeZone(identifier: timeZone) ?? .current) ?? .now)
        _guests = State(initialValue: visit.guests)
    }

    private var zone: TimeZone { TimeZone(identifier: timeZone) ?? .current }
    private var visit: Visit {
        Visit(date: ReservationPresentation.date(date, zone: zone),
              time: ReservationPresentation.time(date, zone: zone), guests: guests)
    }

    var body: some View {
        BrandPage(manual ? session.text("Ручная бронь", "Manual booking") : session.text("Выбрать столик", "Choose a table")) {
            Text(restaurantName).font(Brand.cardTitle).foregroundStyle(Brand.wine)
            Text(session.text("По местному времени ресторана", "Restaurant local time") + " · " + timeZone)
                .font(Brand.label).foregroundStyle(Brand.muted)
            if manual {
                BrandField(session.text("Имя гостя", "Guest name")) {
                    TextField(session.text("Имя", "Name"), text: $name)
                }
                BrandField(session.text("Телефон", "Phone")) {
                    TextField(session.text("Номер телефона", "Phone number"), text: $phone)
                        .keyboardType(.phonePad)
                }
                BrandField(session.text("Заметка", "Note")) {
                    TextField(session.text("Необязательно", "Optional"), text: $note)
                }
            }
            BrandPanel {
                VisitControls(date: $date, guests: $guests, session: session, zone: zone).padding(14)
            }
            if model.loading { ProgressView() }
            if let error = model.error {
                BrandNotice(ReservationPresentation.error(error, session), isError: true)
                Button(session.text("Обновить столики", "Refresh tables")) { retry += 1 }
                    .buttonStyle(BrandButtonStyle(.secondary))
            }
            if !model.loading && model.options.isEmpty && model.error == nil {
                StatusView(session.text("На это время нет столиков", "No tables at this time"), symbol: "calendar")
            }
            ForEach(model.options) { table in
                let selected = model.table == table
                Button {
                    model.table = table
                } label: {
                    BrandRow(session.text("Столик ", "Table ") + table.id,
                             detail: session.text(table.zoneRu, table.zoneEn) + " · " +
                                session.text("до \(table.capacity) гост.", "up to \(table.capacity) guests"),
                             symbol: selected ? "checkmark.circle.fill" : "circle")
                }
                .buttonStyle(BrandButtonStyle(.secondary))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Button(manual ? session.text("Добавить бронь", "Add booking") : session.text("Отправить заявку", "Send request")) {
                let guest = manual ? ManualGuest(name: name, phone: phone, note: note) : nil
                Task { await model.submit(api: api, restaurant: restaurant, visit: visit, guest: guest, alternative: alternative) }
            }
            .buttonStyle(BrandButtonStyle())
            .disabled(model.table == nil || model.loading || (manual && (name.isEmpty || phone.isEmpty)))
            if let alternatives {
                Button(session.text("Посмотреть альтернативы", "See alternatives")) { alternatives(visit) }
                    .buttonStyle(BrandButtonStyle(.text))
            }
        }
        .disabled(model.sending)
        .task(id: LoadKey(visit: visit, retry: retry)) { await model.load(api: api, restaurant: restaurant, visit: visit) }
        .onChange(of: model.booking) { if let booking = model.booking { completed(booking) } }
    }

    private struct LoadKey: Hashable {
        let visit: Visit
        let retry: Int
    }
}
