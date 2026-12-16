import Foundation

enum OAuthError: Error, LocalizedError, Sendable {
    case clientFileMissing
    case invalidClientFile
    case timedOut
    case cancelled
    case accessDenied(String)
    case tokenRequestFailed(String)
    case api(Int, String)
    case noRefreshToken
    case keychain(OSStatus)

    var errorDescription: String? {
        switch self {
        case .clientFileMissing: "No OAuth client JSON found."
        case .invalidClientFile: "Choose a Desktop app OAuth client JSON from Google Cloud."
        case .timedOut: "Sign-in timed out."
        case .cancelled: "Sign-in cancelled."
        case .accessDenied(let reason): "Google denied access: \(reason)"
        case .tokenRequestFailed(let reason): "Token request failed: \(reason)"
        case .api(let status, let message): "Google Calendar API error \(status): \(message)"
        case .noRefreshToken: "Google didn't return a refresh token."
        case .keychain(let status): "Keychain error \(status)."
        }
    }

    var isAuthFailure: Bool {
        switch self {
        case .accessDenied: true
        case .api(401, _): true
        default: false
        }
    }
}

struct OAuthClient: Decodable, Sendable {
    let clientID: String
    let clientSecret: String
    let authURI: String
    let tokenURI: String
    let projectID: String?

    enum CodingKeys: String, CodingKey {
        case clientID = "client_id"
        case clientSecret = "client_secret"
        case authURI = "auth_uri"
        case tokenURI = "token_uri"
        case projectID = "project_id"
    }

    var consentScreenURL: URL? {
        var components = URLComponents(string: "https://console.cloud.google.com/apis/credentials/consent")
        if let projectID { components?.queryItems = [URLQueryItem(name: "project", value: projectID)] }
        return components?.url
    }

    static func parse(_ data: Data) throws -> OAuthClient {
        struct File: Decodable { let installed: OAuthClient? }
        let file = try JSONDecoder().decode(File.self, from: data)
        // A downloaded file must never redirect a stored refresh token to another host.
        guard let client = file.installed,
              !client.clientID.isEmpty, !client.clientSecret.isEmpty,
              ["https://accounts.google.com/o/oauth2/auth", "https://accounts.google.com/o/oauth2/v2/auth"].contains(client.authURI),
              client.tokenURI == "https://oauth2.googleapis.com/token" else {
            throw OAuthError.invalidClientFile
        }
        return client
    }
}

enum ClientFile {
    static let environmentVariable = "NEXTUP_GOOGLE_CLIENT_JSON"

    static var installedLocation: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("NextUp/client_secret.json")
    }

    static func find() throws -> OAuthClient {
        if let path = ProcessInfo.processInfo.environment[environmentVariable], !path.isEmpty {
            return try OAuthClient.parse(try Data(contentsOf: URL(fileURLWithPath: path)))
        }
        let location = installedLocation
        guard FileManager.default.fileExists(atPath: location.path) else { throw OAuthError.clientFileMissing }
        return try OAuthClient.parse(try Data(contentsOf: location))
    }

    static func install(from source: URL) throws -> OAuthClient {
        let data = try Data(contentsOf: source)
        let client = try OAuthClient.parse(data)
        let destination = installedLocation
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try writePrivateFile(data, to: destination)
        return client
    }
}
