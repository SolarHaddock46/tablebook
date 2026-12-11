import DesignSystem
import Domain
import PhotosUI
import SwiftUI

struct OwnerRestaurantsPage<AccountLink: View>: View {
    let session: SessionStore
    @ViewBuilder let accountLink: () -> AccountLink
    @State private var restaurants: [OwnedRestaurant] = []
    @State private var loading = true
    @State private var failed = false

    var body: some View {
        BrandPage(session.text("Ресторан", "Restaurant"), wordmark: session.text("ЗаСтолом", "TableBook")) {
            BrandPanel { accountLink() }
            ForEach(restaurants) { restaurant in
                BrandPanel {
                    NavigationLink {
                        RestaurantEditorPage(session: session, restaurantID: restaurant.id, didSave: load)
                    } label: {
                        BrandRow(session.text(restaurant.nameRu, restaurant.nameEn), symbol: "storefront",
                                 showsChevron: true)
                    }
                    .buttonStyle(.plain)
                }
            }
            if loading { ProgressView() }
            if failed {
                BrandNotice(session.text("Не удалось загрузить рестораны", "Could not load restaurants"), isError: true)
                Button(session.text("Повторить", "Retry")) { Task { await load() } }
                    .buttonStyle(BrandButtonStyle(.secondary))
            }
            NavigationLink {
                RestaurantEditorPage(session: session, restaurantID: nil, didSave: load)
            } label: {
                Text(session.text("Создать заведение", "Add a restaurant"))
            }
            .buttonStyle(BrandButtonStyle(.primary))
        }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task { await load() }
    }

    private func load() async {
        loading = true
        failed = false
        defer { loading = false }
        do { restaurants = try await session.reservations.ownedRestaurants() }
        catch { if !Task.isCancelled { failed = true } }
    }
}

private struct RestaurantEditorPage: View {
    let session: SessionStore
    let restaurantID: String?
    let didSave: () async -> Void
    @State private var editor = RestaurantEditor()
    @State private var loading = true
    @State private var saving = false
    @State private var loaded = false
    @State private var notice: String?
    @State private var failed = false

    var body: some View {
        BrandPage(session.text("Карточка ресторана", "Restaurant details")) {
            if loading { ProgressView() }
            if loaded {
                details
                tables
                if let id = editor.id {
                    NavigationLink {
                        RestaurantPhotosPage(session: session, restaurantID: id)
                    } label: {
                        BrandRow(session.text("Фотографии", "Photos"), symbol: "photo", showsChevron: true)
                    }
                    .buttonStyle(.plain)
                }
                Button(session.text("Сохранить", "Save")) { Task { await save() } }
                    .buttonStyle(BrandButtonStyle(.primary))
                    .disabled(saving)
            } else if !loading {
                Button(session.text("Повторить", "Retry")) { Task { await load() } }
                    .buttonStyle(BrandButtonStyle(.secondary))
            }
            if let notice { BrandNotice(notice, isError: failed) }
        }
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task { if !loaded { await load() } }
    }

    private var details: some View {
        BrandPanel(contentPadding: 16, spacing: 12) {
            field(session.text("Название (RU)", "Name (RU)"), $editor.nameRu)
            field(session.text("Название (EN)", "Name (EN)"), $editor.nameEn)
            field(session.text("Кухня (RU)", "Cuisine (RU)"), $editor.cuisineRu)
            field(session.text("Кухня (EN)", "Cuisine (EN)"), $editor.cuisineEn)
            field(session.text("Район (RU)", "District (RU)"), $editor.districtRu)
            field(session.text("Район (EN)", "District (EN)"), $editor.districtEn)
            Picker(session.text("Ценовой уровень", "Price level"), selection: $editor.priceLevel) {
                ForEach(1...4, id: \.self) { Text(String(repeating: "₽", count: $0)).tag($0) }
            }
            BrandField(session.text("Широта", "Latitude")) {
                TextField("55.75", value: $editor.latitude, format: .number).keyboardType(.numbersAndPunctuation)
            }
            BrandField(session.text("Долгота", "Longitude")) {
                TextField("37.62", value: $editor.longitude, format: .number).keyboardType(.numbersAndPunctuation)
            }
            field(session.text("Часовой пояс", "Time zone"), $editor.timeZone).disabled(editor.id != nil)
            Toggle(session.text("Принимать брони", "Accept bookings"), isOn: $editor.available)
        }
        .disabled(saving)
    }

    private var tables: some View {
        BrandPanel(contentPadding: 16, spacing: 12) {
            Text(session.text("Столики", "Tables")).font(Brand.cardTitle)
            ForEach($editor.tables) { $table in
                field(session.text("Зона (RU)", "Area (RU)"), $table.zoneRu)
                field(session.text("Зона (EN)", "Area (EN)"), $table.zoneEn)
                Stepper(session.text("Мест: \(table.capacity)", "Seats: \(table.capacity)"),
                        value: $table.capacity, in: 1...20)
                Button(session.text("Деактивировать столик", "Deactivate table")) {
                    let id = table.id
                    editor.tables.removeAll { $0.id == id }
                    if editor.tables.isEmpty { editor.available = false }
                }
                .buttonStyle(BrandButtonStyle(.destructive))
                Divider()
            }
            Button(session.text("Добавить столик", "Add table")) { editor.tables.append(EditorTable()) }
                .buttonStyle(BrandButtonStyle(.secondary))
        }
        .disabled(saving)
    }

    private func field(_ title: String, _ text: Binding<String>) -> some View {
        BrandField(title) { TextField(title, text: text) }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            if let restaurantID { editor = try await session.restaurantEditor(id: restaurantID) }
            loaded = true
            notice = nil
        } catch {
            failed = true
            notice = session.text("Не удалось открыть карточку", "Could not open restaurant details")
        }
    }

    private func save() async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        do {
            editor = try await session.saveRestaurant(editor)
            failed = false
            notice = session.text("Изменения сохранены", "Changes saved")
            await didSave()
        } catch AccountError.server("TABLE_REQUIRED") {
            failed = true
            notice = session.text("Добавьте столик, чтобы принимать брони", "Add a table to accept bookings")
        } catch {
            failed = true
            notice = session.text("Не удалось сохранить карточку. Проверьте поля и подключение.",
                                  "Could not save. Check the fields and connection.")
        }
    }
}

private struct RestaurantPhotosPage: View {
    let session: SessionStore
    let restaurantID: String
    @State private var photos: [EditorPhoto] = []
    @State private var selected: PhotosPickerItem?
    @State private var busy = true
    @State private var errorText: String?

    var body: some View {
        BrandPage(session.text("Фотографии", "Photos")) {
            PhotosPicker(selection: $selected, matching: .images) {
                Text(session.text("Загрузить фото", "Upload photo"))
            }
            .buttonStyle(BrandButtonStyle(.primary))
            .disabled(busy)
            if busy { ProgressView() }
            if let errorText {
                BrandNotice(errorText, isError: true)
                Button(session.text("Обновить список", "Refresh photos")) { Task { await run(.load) } }
                    .buttonStyle(BrandButtonStyle(.secondary))
            } else if photos.isEmpty && !busy {
                StatusView(session.text("Фотографий пока нет", "No photos yet"), symbol: "photo")
            }
            ForEach(Array(photos.enumerated()), id: \.element.id) { index, photo in
                BrandPanel {
                    RestaurantPhoto(url: photo.url, session: session)
                    if photo.cover {
                        Text(session.text("Обложка", "Cover")).font(Brand.label)
                    } else {
                        Button(session.text("Сделать обложкой", "Set as cover")) { Task { await run(.cover(photo.id)) } }
                            .buttonStyle(BrandButtonStyle(.secondary))
                    }
                    HStack {
                        Button(session.text("Выше", "Move up")) { move(index, by: -1) }.disabled(index == 0)
                        Button(session.text("Ниже", "Move down")) { move(index, by: 1) }
                            .disabled(index == photos.count - 1)
                    }
                    .buttonStyle(BrandButtonStyle(.text))
                    Button(session.text("Удалить", "Delete")) { Task { await run(.delete(photo.id)) } }
                        .buttonStyle(BrandButtonStyle(.destructive))
                }
                .disabled(busy)
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .task { await run(.load) }
        .onChange(of: selected) { _, item in
            guard let item else { return }
            Task { await upload(item) }
        }
    }

    private func move(_ from: Int, by offset: Int) {
        var ids = photos.map(\.id)
        let to = from + offset
        guard ids.indices.contains(from), ids.indices.contains(to) else { return }
        ids.swapAt(from, to)
        Task { await run(.order(ids)) }
    }

    private func upload(_ item: PhotosPickerItem) async {
        busy = true
        defer { selected = nil; busy = false }
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data), let jpeg = image.jpegData(compressionQuality: 0.8) else {
                throw AccountError.invalidResponse
            }
            await run(.upload(jpeg))
        } catch {
            errorText = session.text("Не удалось прочитать фотографию", "Could not read the photo")
        }
    }

    private func run(_ change: PhotoChange) async {
        busy = true
        errorText = nil
        defer { busy = false }
        do { photos = try await session.photos(id: restaurantID, change: change) }
        catch AccountError.server("PHOTO_TOO_LARGE") {
            errorText = session.text("Размер фотографии превышает 8 МБ", "The photo exceeds 8 MB")
        } catch {
            errorText = session.text("Не удалось обновить фотографии", "Could not update photos")
        }
    }
}
