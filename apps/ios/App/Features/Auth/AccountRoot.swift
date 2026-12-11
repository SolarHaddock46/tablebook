import DesignSystem
import Domain
import SwiftUI

struct AccountRoot: View {
    private enum Field: Hashable { case email, password }

    @Bindable var model: SessionStore
    @FocusState private var focusedField: Field?

    var body: some View {
        Group {
            switch model.screen {
            case .guest: RoleHome(model: model, isOwner: false).id(false)
            case .owner: RoleHome(model: model, isOwner: true).id(true)
            default: auth
            }
        }
        .task {
            if model.screen == .startup { await model.start() }
        }
        .task(id: model.screen) { await model.resolveReviewLink() }
        .onChange(of: model.screen) { focusedField = nil }
        .sheet(item: $model.reviewDestination) { destination in
            NavigationStack {
                RestaurantReviewsPage(session: model, restaurantID: destination.id, guest: true)
            }
        }
        .alert(model.text("Ссылка на отзыв", "Review link"), isPresented: Binding(
            get: { model.reviewLinkError != nil },
            set: { if !$0 { model.reviewLinkError = nil } }
        )) {
            Button("OK") { model.reviewLinkError = nil }
        } message: {
            Text(model.reviewLinkError ?? "")
        }
    }

    private var auth: some View {
        NavigationStack {
            BrandPage(title) {
                switch model.screen {
                case .startup:
                    ProgressView(model.text("Восстанавливаем сессию", "Restoring your session"))
                        .tint(Brand.wine)
                case .retry:
                    StatusView(model.message ?? model.text("Сервер недоступен", "Server unavailable"),
                               symbol: "wifi.slash",
                               detail: model.text("Проверьте подключение и повторите попытку.",
                                                  "Check your connection and try again."),
                               retryTitle: model.text("Повторить", "Retry")) {
                        Task { await model.start() }
                    }
                    .disabled(model.busy)
                    if model.busy { ProgressView().tint(Brand.wine) }
                case .verify:
                    verification
                default:
                    form
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) { header }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            if [.register, .forgot, .reset].contains(model.screen) {
                Button {
                    model.move(to: .login)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(Brand.action)
                        .frame(minWidth: Brand.tapTarget, minHeight: Brand.tapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.text("Ко входу", "Back to sign-in"))
                .disabled(model.busy)
            } else {
                BrandWordmark(model.text("ЗаСтолом", "TableBook"))
            }
            Spacer(minLength: 0)
            Button {
                model.russian.toggle()
            } label: {
                Text(model.russian ? "EN" : "RU")
                    .font(Brand.captionStrong)
                    .frame(minWidth: Brand.tapTarget, minHeight: Brand.tapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.text("Switch to English", "Переключить на русский"))
            .disabled(model.busy)
        }
        .foregroundStyle(Brand.wine)
        .padding(.horizontal, Brand.screenInset)
        .background(Brand.paper)
    }

    private var title: String {
        switch model.screen {
        case .startup: model.text("ЗаСтолом", "TableBook")
        case .retry: model.text("Подключение", "Connection")
        case .register: model.text("Регистрация", "Create account")
        case .verify: model.text("Подтвердите email", "Verify your email")
        case .forgot: model.text("Сброс пароля", "Reset password")
        case .reset: model.text("Новый пароль", "New password")
        default: model.text("Войти", "Sign in")
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch model.screen {
            case .login:
                Text(model.text("Введите email и пароль", "Enter your email and password"))
                    .foregroundStyle(Brand.muted)
            case .register:
                BrandSegment(model.text("Роль", "Role"), options: [AccountRole.user, .restaurantOwner],
                             selection: $model.role, accessibilityID: "registration-role") { role in
                    role == .user ? model.text("Гость", "Guest") : model.text("Владелец", "Owner")
                }
            case .forgot:
                Text(model.text("Укажите email аккаунта.", "Enter the email address for your account."))
                    .foregroundStyle(Brand.muted)
            default:
                EmptyView()
            }

            if model.screen != .reset { emailField }
            if model.screen != .forgot { passwordField }

            notice
            VStack(spacing: 8) {
                Button(action: submit) {
                    HStack(spacing: 8) {
                        if model.busy { ProgressView().tint(Brand.onWine).accessibilityHidden(true) }
                        Text(actionTitle)
                    }
                }
                .buttonStyle(BrandButtonStyle())

                switch model.screen {
                case .login:
                    Button(model.text("Создать аккаунт", "Create account")) { model.move(to: .register) }
                        .buttonStyle(BrandButtonStyle(.secondary))
                    Button(model.text("Забыли пароль?", "Forgot password?")) { model.move(to: .forgot) }
                        .buttonStyle(BrandButtonStyle(.text))
                case .reset:
                    Button(model.text("Запросить новую ссылку", "Request a new link")) { model.move(to: .forgot) }
                        .buttonStyle(BrandButtonStyle(.text))
                default:
                    EmptyView()
                }
            }
            .padding(.top, 4)
        }
        .disabled(model.busy)
    }

    private var emailField: some View {
        BrandField("Email") {
            TextField("Email", text: $model.email, prompt: Text("name@example.com").foregroundStyle(Brand.muted))
                .textContentType(model.screen == .login ? .username : .emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focusedField, equals: .email)
                .submitLabel(model.screen == .forgot ? .go : .next)
                .onSubmit {
                    if model.screen == .forgot { submit() }
                    else { focusedField = .password }
                }
        }
    }

    private var passwordField: some View {
        let label = model.screen == .reset ? model.text("Новый пароль", "New password") : model.text("Пароль", "Password")
        return BrandField(label) {
            SecureField(label, text: $model.password, prompt: Text(label).foregroundStyle(Brand.muted))
                .textContentType(model.screen == .login ? .password : .newPassword)
                .focused($focusedField, equals: .password)
                .submitLabel(.go)
                .onSubmit(submit)
        }
    }

    private var verification: some View {
        VStack(alignment: .leading, spacing: 12) {
            StatusView(model.text("Проверьте почту", "Check your inbox"),
                       symbol: "envelope",
                       detail: model.text("Откройте ссылку из письма и вернитесь в приложение.",
                                          "Open the link in your email, then return to the app."))
            notice
            if model.busy { ProgressView().tint(Brand.wine) }
            VStack(spacing: 8) {
                Button(model.text("Проверить статус", "Check status")) { Task { await model.start() } }
                    .buttonStyle(BrandButtonStyle())
                Button(actionTitle, action: submit)
                    .buttonStyle(BrandButtonStyle(.secondary))
                Button(model.text("Выйти", "Sign out")) { Task { await model.logout() } }
                    .buttonStyle(BrandButtonStyle(.text))
            }
        }
        .disabled(model.busy)
    }

    @ViewBuilder private var notice: some View {
        if let message = model.message { BrandNotice(message, isError: model.messageIsError) }
    }

    private func submit() {
        focusedField = nil
        Task { await model.submit() }
    }

    private var actionTitle: String {
        switch model.screen {
        case .register: model.text("Создать аккаунт", "Create account")
        case .verify: model.text("Отправить письмо снова", "Resend email")
        case .forgot: model.text("Отправить ссылку", "Send link")
        case .reset: model.text("Сохранить пароль", "Save password")
        default: model.text("Войти", "Sign in")
        }
    }
}
