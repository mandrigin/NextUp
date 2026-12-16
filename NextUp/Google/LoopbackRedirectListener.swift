import Foundation
import Network

enum RedirectResult: Equatable, Sendable {
    case code(String)
    case error(String)
}

final class LoopbackRedirectListener: @unchecked Sendable {
    private static let successHTML = """
    <!doctype html><html><head><meta charset="utf-8"><title>NextUp</title><style>\
    body{font-family:-apple-system,system-ui,sans-serif;background:#0a0a0e;color:#fff;display:grid;place-items:center;height:100vh;margin:0}\
    h1{font-size:44px;margin:0 0 14px}p{color:#9a9aa6;font-size:22px;margin:0}</style></head>\
    <body><div style="text-align:center"><h1>You're signed in</h1><p>Go back to NextUp. You can close this tab.</p></div></body></html>
    """

    private let expectedState: String
    private let queue = DispatchQueue(label: "com.mandrigin.NextUp.loopback", qos: .userInitiated)
    private let lock = NSLock()
    private var listener: NWListener?
    private var continuation: CheckedContinuation<RedirectResult, Error>?
    private var finished: Result<RedirectResult, Error>?

    private(set) var port: UInt16 = 0

    var redirectURI: String { "http://127.0.0.1:\(port)" }

    init(expectedState: String) {
        self.expectedState = expectedState
    }

    func start() async throws {
        var lastError: Error = OAuthError.cancelled
        for _ in 0..<10 {
            let candidate = UInt16.random(in: 20000...60000)
            do {
                try await startListener(on: candidate)
                port = candidate
                return
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    func waitForResult(timeout: TimeInterval) async throws -> RedirectResult {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let stored = lock.withLock { () -> Result<RedirectResult, Error>? in
                    if let finished { return finished }
                    self.continuation = continuation
                    return nil
                }
                if let stored { continuation.resume(with: stored); return }
                queue.asyncAfter(deadline: .now() + timeout) { [weak self] in
                    self?.finish(.failure(OAuthError.timedOut))
                }
            }
        } onCancel: {
            self.finish(.failure(OAuthError.cancelled))
        }
    }

    func cancel() {
        finish(.failure(OAuthError.cancelled))
    }

    private func startListener(on port: UInt16) async throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
        parameters.allowLocalEndpointReuse = true
        let listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return }
            connection.start(queue: self.queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, _, _ in
                guard let data, let request = String(data: data, encoding: .utf8) else {
                    connection.cancel()
                    return
                }
                self.handle(request: request, on: connection)
            }
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let once = ResumeOnce()
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    once.resume { continuation.resume() }
                case .failed(let error):
                    once.resume { continuation.resume(throwing: error) }
                case .waiting(let error):
                    once.resume { continuation.resume(throwing: error) }
                default:
                    break
                }
            }
            listener.start(queue: queue)
        }
        lock.withLock { self.listener = listener }
    }

    private func finish(_ result: Result<RedirectResult, Error>) {
        let (continuation, listener) = lock.withLock { () -> (CheckedContinuation<RedirectResult, Error>?, NWListener?) in
            let continuation = self.continuation
            self.continuation = nil
            if finished == nil { finished = result }
            let listener = self.listener
            self.listener = nil
            return (continuation, listener)
        }
        listener?.cancel()
        continuation?.resume(with: result)
    }

    private func handle(request: String, on connection: NWConnection) {
        let target = request.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
        let normalized = target.replacingOccurrences(of: "+", with: "%20")
        let items = URLComponents(string: "http://127.0.0.1\(normalized)")?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }

        if value("state") != expectedState {
            respond(status: 400, body: "Unexpected state parameter. Ignore this tab.", on: connection)
            return
        }
        if let error = value("error") {
            let reason = [error, value("error_description")].compactMap { $0 }.joined(separator: " — ")
            respond(status: 200, body: "Access was denied. Return to NextUp for details.", on: connection)
            finish(.success(.error(reason)))
            return
        }
        guard let code = value("code") else {
            respond(status: 404, body: "Not found", on: connection)
            return
        }
        respond(status: 200, body: Self.successHTML, on: connection)
        finish(.success(.code(code)))
    }

    private func respond(status: Int, body: String, on connection: NWConnection) {
        let reason = status == 200 ? "OK" : "Error"
        let head = "HTTP/1.1 \(status) \(reason)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data((head + body).utf8), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}

private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    func resume(_ body: () -> Void) {
        let first = lock.withLock { () -> Bool in
            defer { done = true }
            return !done
        }
        if first { body() }
    }
}

struct SignInFlow: Sendable {
    static let timeout: TimeInterval = 600

    let auth: GoogleAuth

    func run(openURL: @Sendable (URL) -> Void) async throws -> String {
        let state = PKCE.randomToken(count: 32)
        let pkce = PKCE.generate()
        let listener = LoopbackRedirectListener(expectedState: state)
        try await listener.start()
        defer { listener.cancel() }
        openURL(auth.authorizationURL(redirectURI: listener.redirectURI, state: state, pkce: pkce))
        let result = try await listener.waitForResult(timeout: Self.timeout)
        switch result {
        case .error(let reason):
            throw OAuthError.accessDenied(reason)
        case .code(let code):
            let tokens = try await auth.exchangeCode(code, redirectURI: listener.redirectURI, pkce: pkce)
            guard let refreshToken = tokens.refreshToken else { throw OAuthError.noRefreshToken }
            return refreshToken
        }
    }
}
