import Foundation

struct OAuthTokens: Decodable, Sendable {
    let accessToken: String
    let expiresIn: Int
    let refreshToken: String?
    let scope: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case expiresIn = "expires_in"
        case refreshToken = "refresh_token"
        case scope
    }
}

private struct TokenFailure: Decodable {
    let error: String?
    let errorDescription: String?

    enum CodingKeys: String, CodingKey {
        case error
        case errorDescription = "error_description"
    }
}

struct GoogleAuth: Sendable {
    static let calendarScope = "https://www.googleapis.com/auth/calendar.readonly"
    static let responseScope = "https://www.googleapis.com/auth/calendar.events.owned"

    static let productionSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }()

    let client: OAuthClient
    let session: URLSession
    var replyAccount: String? = nil

    func authorizationURL(redirectURI: String, state: String, pkce: PKCE) -> URL {
        var components = URLComponents(string: client.authURI)!
        var parameters = [
            "client_id": client.clientID,
            "redirect_uri": redirectURI,
            "response_type": "code",
            "scope": Self.calendarScope,
            "code_challenge": pkce.challenge,
            "code_challenge_method": "S256",
            "state": state,
            "access_type": "offline",
            "prompt": "select_account consent",
        ]
        if let replyAccount {
            parameters["scope"] = Self.calendarScope + " " + Self.responseScope
            parameters["login_hint"] = replyAccount
            parameters["prompt"] = "consent"
        }
        components.percentEncodedQuery = String(data: Self.formBody(parameters), encoding: .utf8)
        return components.url!
    }

    func exchangeCode(_ code: String, redirectURI: String, pkce: PKCE) async throws -> OAuthTokens {
        try await requestToken([
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": redirectURI,
            "code_verifier": pkce.verifier,
        ])
    }

    func refreshToken(_ token: String) async throws -> OAuthTokens {
        try await requestToken(["grant_type": "refresh_token", "refresh_token": token])
    }

    private static let unreserved = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
    static func formBody(_ params: [String: String]) -> Data {
        func encode(_ text: String) -> String { text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? text }
        let query = params.sorted { $0.key < $1.key }.map { "\(encode($0.key))=\(encode($0.value))" }.joined(separator: "&")
        return Data(query.utf8)
    }

    private func requestToken(_ params: [String: String]) async throws -> OAuthTokens {
        var params = params
        params["client_id"] = client.clientID
        params["client_secret"] = client.clientSecret
        var request = URLRequest(url: URL(string: client.tokenURI)!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.formBody(params)
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let failure = try? JSONDecoder().decode(TokenFailure.self, from: data)
            let reason = [failure?.error, failure?.errorDescription].compactMap { $0 }.joined(separator: " — ")
            if failure?.error == "invalid_grant" {
                throw OAuthError.accessDenied(reason.isEmpty ? "invalid_grant" : reason)
            }
            throw OAuthError.tokenRequestFailed(reason.isEmpty ? "HTTP \(status)" : reason)
        }
        return try JSONDecoder().decode(OAuthTokens.self, from: data)
    }
}
