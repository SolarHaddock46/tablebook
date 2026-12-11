import Domain
import Foundation
import Observation

@MainActor @Observable
final class SessionStore {
    enum Screen: Equatable {
        case startup, retry, login, register, verify, forgot, reset, guest, owner
    }

    private(set) var screen: Screen = .startup
    private(set) var busy = false
    private(set) var message: String?
    private(set) var messageIsError = false
    var email = ""
    var password = ""
    var role = AccountRole.user
    var russian = true

    let reservations: any Reservations
    private let accounts: any Accounts
    private var resetToken: String?
    private var reviewToken: String?
    var reviewDestination: ReviewDestination?
    var reviewLinkError: String?

    struct ReviewDestination: Identifiable {
        let id: String
    }

    init(accounts: any Accounts, reservations: any Reservations) {
        self.accounts = accounts
        self.reservations = reservations
    }

    func text(_ russianText: String, _ englishText: String) -> String {
        russian ? russianText : englishText
    }

    func move(to next: Screen) {
        screen = next
        password = ""
        message = nil
        messageIsError = false
    }

    func start() async {
        await run(onError: screen == .verify ? nil : .retry) {
            apply(try await accounts.restore())
        }
    }

    func submit() async {
        await run {
            let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
            switch screen {
            case .login: apply(try await accounts.login(email: address, password: password))
            case .register: apply(try await accounts.register(email: address, password: password, role: role))
            case .verify:
                try await accounts.resendVerification()
                message = text("Письмо отправлено", "Email sent")
            case .forgot:
                try await accounts.forgotPassword(email: address)
                message = text("Если аккаунт существует, мы отправили письмо.", "If the account exists, we sent an email.")
            case .reset:
                guard let resetToken else { return }
                try await accounts.resetPassword(token: resetToken, password: password)
                self.resetToken = nil
                move(to: .login)
                message = text("Пароль обновлён", "Password updated")
            default: break
            }
        }
    }

    private(set) var access: [String: PremiumAccess] = [:]

    func restaurantEditor(id: String) async throws -> RestaurantEditor {
        try await accounts.restaurantEditor(id: id)
    }

    func saveRestaurant(_ editor: RestaurantEditor) async throws -> RestaurantEditor {
        try await accounts.saveRestaurant(editor)
    }

    func photos(id: String, change: PhotoChange) async throws -> [EditorPhoto] {
        try await accounts.photos(id: id, change: change)
    }

    func analytics(id: String, days: Int) async throws -> [AnalyticsDay] {
        try await accounts.analytics(id: id, days: days)
    }

    func enqueueReminder(id: String, booking: String) async throws {
        try await accounts.enqueueReminder(id: id, booking: booking)
    }

    func reportRevenue(id: String, booking: String, cents: Int) async throws {
        try await accounts.reportRevenue(id: id, booking: booking, cents: cents)
    }

    func reviews(id: String, change: ReviewChange) async throws -> RestaurantReviews {
        try await accounts.reviews(id: id, change: change)
    }

    func resolveReviewLink() async {
        guard let token = reviewToken, screen == .guest || screen == .owner else { return }
        reviewToken = nil
        reviewLinkError = nil
        do {
            reviewDestination = ReviewDestination(id: try await accounts.reviewDestination(token: token))
        } catch AccountError.server("WRONG_ACCOUNT") {
            reviewToken = token
            reviewLinkError = text("Войдите под аккаунтом гостя, которому отправили письмо",
                                   "Sign in with the guest account that received the email")
        } catch AccountError.server("INVALID_TOKEN") {
            reviewLinkError = text("Ссылка недействительна или устарела", "This link is invalid or expired")
        } catch {
            reviewLinkError = text("Не удалось открыть ссылку", "Could not open the link")
        }
    }

    func blacklist(id: String, change: BlacklistChange) async throws -> [BlockedGuest] {
        try await accounts.blacklist(id: id, change: change)
    }

    func refreshPremium(id: String) async throws {
        access[id] = try await accounts.premium(id: id)
    }

    func setDemo(id: String, enabled: Bool) async throws {
        access[id] = try await accounts.setDemo(id: id, enabled: enabled)
    }

    func profile() async throws -> GuestProfile {
        try await accounts.profile()
    }

    func saveProfile(_ profile: GuestProfile) async throws {
        let saved = try await accounts.saveProfile(profile)
        russian = saved.locale != "en"
    }

    func logout() async {
        await run {
            try await accounts.logout()
            access = [:]
            email = ""
            move(to: .login)
        }
    }

    func open(_ url: URL) async {
        guard url.scheme == "tablebook", let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.user == nil, components.password == nil, components.port == nil,
              components.path.isEmpty, let query = components.queryItems, query.count == 1,
              query[0].name == "token", let token = query[0].value,
              !token.isEmpty, token.utf8.count <= 2048 else { return }
        guard !busy else {
            pendingLink = url
            return
        }
        switch components.host {
        case "review":
            reviewToken = token
            await resolveReviewLink()
        case "reset-password":
            resetToken = token
            move(to: .reset)
        case "verify-email":
            await run {
                try await accounts.confirmEmail(token: token)
                apply(try await accounts.restore())
                message = text("Email подтверждён", "Email verified")
            }
        default: break
        }
    }

    private var pendingLink: URL?

    private func apply(_ user: Account?) {
        guard let user else { move(to: .login); return }
        email = user.email
        russian = user.locale != "en"
        if user.role == .admin {
            move(to: .login)
            messageIsError = true
            message = text("Эта роль недоступна на iPhone", "This role is unavailable on iPhone")
        } else if !user.emailVerified {
            move(to: .verify)
        } else {
            move(to: user.role == .restaurantOwner ? .owner : .guest)
        }
    }

    private func run(onError: Screen? = nil, _ operation: () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        message = nil
        messageIsError = false
        do {
            try await operation()
        } catch {
            if let onError { screen = onError }
            messageIsError = true
            message = switch error {
            case AccountError.server("INVALID_CREDENTIALS"): text("Неверный email или пароль", "Incorrect email or password")
            case AccountError.server("INVALID_INPUT"): text("Проверьте поля формы", "Check the form fields")
            case AccountError.server("EMAIL_IN_USE"): text("Этот email уже используется", "This email is already in use")
            case AccountError.server("INVALID_TOKEN"): text("Ссылка недействительна или устарела", "This link is invalid or expired")
            case AccountError.server("RATE_LIMITED"): text("Повторите попытку позже", "Try again later")
            case is URLError: text("Не удалось подключиться к серверу", "Could not connect to the server")
            default: text("Не удалось выполнить действие", "Could not complete the request")
            }
        }
        busy = false
        if let link = pendingLink {
            pendingLink = nil
            await open(link)
        }
    }
}
