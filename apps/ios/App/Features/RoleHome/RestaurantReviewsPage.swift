import DesignSystem
import Domain
import SwiftUI

struct RestaurantReviewsPage: View {
    let session: SessionStore
    let restaurantID: String
    let guest: Bool
    @State private var page: RestaurantReviews?
    @State private var rating = 5
    @State private var comment = ""
    @State private var busy = true
    @State private var failure = false
    @State private var deleting = false

    var body: some View {
        BrandPage(session.text("Отзывы", "Reviews")) {
            if let page {
                if guest && page.canReview { editor }
                if page.items.isEmpty {
                    StatusView(session.text("Отзывов пока нет", "No reviews yet"), symbol: "star")
                }
                ForEach(page.items) { review in
                    BrandPanel {
                        BrandRow(review.author ?? session.text("Гость", "Guest"),
                                 detail: "\(review.rating) / 5", symbol: "star")
                        if let body = review.body {
                            Text(body).font(Brand.body).foregroundStyle(Brand.ink)
                        }
                    }
                }
            }
            if busy { ProgressView() }
            if failure {
                BrandNotice(session.text("Не удалось обновить отзывы", "Could not update reviews"), isError: true)
                Button(session.text("Повторить", "Retry")) { Task { await run(.load) } }
                    .buttonStyle(BrandButtonStyle(.secondary))
            }
        }
        .task(id: restaurantID) { await run(.load) }
        .toolbar(.hidden, for: .tabBar)
        .confirmationDialog(session.text("Удалить отзыв?", "Delete review?"), isPresented: $deleting, titleVisibility: .visible) {
            Button(session.text("Удалить отзыв", "Delete review"), role: .destructive) {
                Task { await run(.delete) }
            }
        }
    }

    private var editor: some View {
        BrandPanel(contentPadding: 16, spacing: 12) {
            Picker(session.text("Оценка", "Rating"), selection: $rating) {
                ForEach(1...5, id: \.self) { score in Text("\(score) / 5").tag(score) }
            }
            BrandField(session.text("Комментарий", "Comment")) {
                TextField(session.text("Комментарий", "Comment"), text: $comment, axis: .vertical)
                    .lineLimit(3...6)
            }
            Button(session.text("Сохранить отзыв", "Save review")) {
                Task { await run(.save(rating: rating, body: comment)) }
            }
            .buttonStyle(BrandButtonStyle(.primary))
            .disabled(comment.count > 2000)
            if page?.own != nil {
                Button(session.text("Удалить отзыв", "Delete review")) { deleting = true }
                    .buttonStyle(BrandButtonStyle(.destructive))
            }
        }
        .disabled(busy)
    }

    private func run(_ change: ReviewChange) async {
        busy = true
        failure = false
        defer { busy = false }
        do {
            let loaded = try await session.reviews(id: restaurantID, change: change)
            guard !Task.isCancelled else { return }
            page = loaded
            rating = loaded.own?.rating ?? 5
            comment = loaded.own?.body ?? ""
        } catch {
            if !Task.isCancelled { failure = true }
        }
    }
}

struct OwnerReviewsPage: View {
    let session: SessionStore
    @State private var restaurants: [OwnedRestaurant] = []
    @State private var error = false
    @State private var loading = true

    var body: some View {
        BrandPage(session.text("Отзывы", "Reviews"), wordmark: session.text("ЗаСтолом", "TableBook")) {
            ForEach(restaurants) { restaurant in
                BrandPanel {
                    NavigationLink {
                        RestaurantReviewsPage(session: session, restaurantID: restaurant.id, guest: false)
                    } label: {
                        BrandRow(session.text(restaurant.nameRu, restaurant.nameEn), symbol: "star", showsChevron: true)
                    }
                    .buttonStyle(.plain)
                }
            }
            if loading {
                ProgressView()
            } else if error {
                Button(session.text("Повторить", "Retry")) { Task { await load() } }
                    .buttonStyle(BrandButtonStyle(.secondary))
            } else if restaurants.isEmpty {
                StatusView(session.text("Добавьте ресторан", "Add a restaurant"), symbol: "storefront")
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task { await load() }
    }

    private func load() async {
        loading = true
        error = false
        defer { loading = false }
        do { restaurants = try await session.reservations.ownedRestaurants() }
        catch { self.error = true }
    }
}
