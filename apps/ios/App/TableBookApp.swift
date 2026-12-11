import DesignSystem
import Domain
import Network
import SwiftUI

@main
struct TableBookApp: App {
    @State private var session: SessionStore?

    var body: some Scene {
        WindowGroup {
            Group {
                if let session {
                    AccountRoot(model: session)
                        .onOpenURL { url in Task { await session.open(url) } }
                } else {
                    BrandPage("ЗаСтолом") {
                        StatusView("Проверьте адрес API в настройках сборки", symbol: "gear")
                    }
                }
            }
            .tint(Brand.wine)
            .preferredColorScheme(.light)
        }
    }

    init() {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "TableBookAPIURL") as? String,
              let url = URL(string: value), let host = url.host, !host.isEmpty,
              let scheme = url.scheme, ["http", "https"].contains(scheme) else { return }
        var service = (Bundle.main.bundleIdentifier ?? "tablebook") + "." + value
        #if DEBUG
        if let testSession = ProcessInfo.processInfo.environment["TABLEBOOK_UI_TEST_SESSION"] {
            service += "." + testSession
        }
        #endif
        let remote = RemoteAccounts(baseURL: url, keychainService: service)
        _session = State(initialValue: SessionStore(accounts: remote, reservations: remote))
    }
}
