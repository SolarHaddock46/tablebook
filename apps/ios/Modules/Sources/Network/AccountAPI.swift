import Domain
import Foundation
import HTTPTypes
import OpenAPIRuntime
import OpenAPIURLSession

struct AccountAPI: Sendable {
    let baseURL: URL

    func client(token: String? = nil) -> Client {
        Client(serverURL: baseURL, configuration: .init(dateTranscoder: APIDateTranscoder()),
               transport: URLSessionTransport(),
               middlewares: token.map { [Authorization(token: $0)] } ?? [])
    }

    func login(email: String, password: String) async throws -> Components.Schemas.MobileSession {
        switch try await client().login(body: .json(.init(email: email, password: password))) {
        case .ok(let response): return try response.body.json
        case .default(_, let response): throw AccountError.server(try response.body.json.code)
        }
    }

    func register(email: String, password: String, role: Components.Schemas.Registration.rolePayload) async throws -> Components.Schemas.MobileSession {
        switch try await client().register(body: .json(.init(email: email, password: password, role: role))) {
        case .created(let response): return try response.body.json
        case .default(_, let response): throw AccountError.server(try response.body.json.code)
        }
    }

    func refresh(token: String) async throws -> Components.Schemas.MobileSession {
        switch try await client().refresh(body: .json(.init(token: token))) {
        case .ok(let response): return try response.body.json
        case .default(_, let response): throw AccountError.server(try response.body.json.code)
        }
    }

    func me(token: String) async throws -> Components.Schemas.Account {
        switch try await client(token: token).me() {
        case .ok(let response): return try response.body.json
        case .default(_, let response): throw AccountError.server(try response.body.json.code)
        }
    }

    func resendVerification(token: String) async throws {
        switch try await client(token: token).resendVerification() {
        case .ok(let response): guard try response.body.json.ok else { throw AccountError.invalidResponse }
        case .default(_, let response): throw AccountError.server(try response.body.json.code)
        }
    }

    func logout(token: String) async throws {
        switch try await client().logout(body: .json(.init(token: token))) {
        case .ok(let response): guard try response.body.json.ok else { throw AccountError.invalidResponse }
        case .default(_, let response): throw AccountError.server(try response.body.json.code)
        }
    }

    func confirmEmail(token: String) async throws {
        switch try await client().confirmEmail(body: .json(.init(token: token))) {
        case .ok(let response): guard try response.body.json.ok else { throw AccountError.invalidResponse }
        case .default(_, let response): throw AccountError.server(try response.body.json.code)
        }
    }

    func forgotPassword(email: String) async throws {
        switch try await client().forgotPassword(body: .json(.init(email: email))) {
        case .ok(let response): guard try response.body.json.ok else { throw AccountError.invalidResponse }
        case .default(_, let response): throw AccountError.server(try response.body.json.code)
        }
    }

    func resetPassword(token: String, password: String) async throws {
        switch try await client().resetPassword(body: .json(.init(token: token, password: password))) {
        case .ok(let response): guard try response.body.json.ok else { throw AccountError.invalidResponse }
        case .default(_, let response): throw AccountError.server(try response.body.json.code)
        }
    }

}

struct APIDateTranscoder: DateTranscoder {
    private let wholeSeconds = ISO8601DateTranscoder.iso8601
    private let fractionalSeconds = ISO8601DateTranscoder.iso8601WithFractionalSeconds

    func encode(_ date: Date) throws -> String {
        try fractionalSeconds.encode(date)
    }

    func decode(_ dateString: String) throws -> Date {
        if let date = try? fractionalSeconds.decode(dateString) { return date }
        return try wholeSeconds.decode(dateString)
    }
}

private struct Authorization: ClientMiddleware {
    let token: String

    func intercept(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String,
        next: @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        var request = request
        request.headerFields[.authorization] = "Bearer " + token
        return try await next(request, body, baseURL)
    }
}
