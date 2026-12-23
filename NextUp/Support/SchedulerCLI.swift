import Foundation

enum SchedulerProvider: String, CaseIterable, Identifiable {
    case codex, pi
    static let preference = "schedulerProvider"
    var id: String { rawValue }
    var name: String { self == .codex ? "Codex" : "Pi" }
    var model: String { self == .codex ? "GPT-6 Luna" : "Pi’s configured model" }

    var executable: URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let directories = [home.appendingPathComponent(".local/bin").path, "/opt/homebrew/bin",
                           "/usr/local/bin", home.appendingPathComponent(".npm-global/bin").path,
                           "/Applications/Codex.app/Contents/Resources"]
        return directories.map { URL(fileURLWithPath: $0).appendingPathComponent(rawValue) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    var arguments: [String] {
        switch self {
        case .codex:
            return ["exec", "--ephemeral", "--ignore-user-config", "--ignore-rules", "--no-subagents",
                    "--sandbox", "read-only", "--skip-git-repo-check", "--color", "never",
                    "--model", "gpt-6-luna", "-c", "model_reasoning_effort=\"low\"",
                    "-c", "approval_policy=\"never\"", "-c", "web_search=\"disabled\"",
                    "-c", "project_doc_max_bytes=0", "-c", "memories.use_memories=false",
                    "-c", "memories.generate_memories=false",
                    "--disable", "shell_tool", "--disable", "shell_snapshot", "--disable", "apps",
                    "--disable", "plugins", "--disable", "hooks", "--disable", "memories",
                    "--disable", "view_image", "--disable", "browser_use", "--disable", "image_generation", "-"]
        case .pi:
            return ["--print", "--mode", "text", "--no-session", "--no-tools", "--no-mcp",
                    "--no-extensions", "--no-skills", "--no-prompt-templates", "--no-context-files",
                    "--no-approve", "--offline", "--system-prompt", "You are a read-only scheduling assistant. Return only the requested JSON."]
        }
    }
}

enum SchedulerCLI {
    enum Failure: Error { case unavailable, invalidReply, timeout, tooLarge, conflict }

    // The local CLIs retain their own sign-in. Deny access to NextUp's private data
    // and ambient instruction files, in addition to the CLI-specific tool restrictions.
    static let profile = """
    (version 1)
    (allow default)
    (deny file-read*
      (subpath (string-append (param "HOME_DIR") "/Library/Application Support/NextUp"))
      (subpath (string-append (param "HOME_DIR") "/Library/Calendars"))
      (subpath (string-append (param "HOME_DIR") "/Library/Group Containers/group.com.apple.calendar"))
      (literal (string-append (param "HOME_DIR") "/Library/Preferences/com.mandrigin.NextUp.plist"))
      (subpath (string-append (param "HOME_DIR") "/.agents/skills"))
      (subpath (string-append (param "HOME_DIR") "/.codex/skills"))
      (subpath (string-append (param "HOME_DIR") "/.codex/memories"))
      (literal (string-append (param "HOME_DIR") "/.codex/AGENTS.md"))
      (literal (string-append (param "HOME_DIR") "/.codex/AGENTS.override.md"))
      (literal (string-append (param "HOME_DIR") "/.pi/agent/SYSTEM.md"))
      (literal (string-append (param "HOME_DIR") "/.pi/agent/APPEND_SYSTEM.md")))
    """

    static func chat(_ request: SchedulerPrompt, using provider: SchedulerProvider) async throws -> SchedulerReply {
        guard let executable = provider.executable else { throw Failure.unavailable }
        return try await run(request, provider: provider, executable: executable)
    }

    static func run(_ request: SchedulerPrompt, provider: SchedulerProvider, executable: URL,
                    timeout: Duration = .seconds(45)) async throws -> SchedulerReply {
        try Task.checkCancellation()
        let files = FileManager.default
        let home = files.homeDirectoryForCurrentUser.path
        let directory = URL(fileURLWithPath: "/private/tmp/NextUp-" + UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: directory) }

        let process = Process()
        process.currentDirectoryURL = directory
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
        process.arguments = ["-D", "HOME_DIR=\(home)", "-p", profile, executable.path] + provider.arguments
        process.environment = [
            "HOME": home, "LANG": "en_US.UTF-8", "TERM": "dumb", "TMPDIR": directory.path,
            "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        ]
        // Keep prompts off the command line and disk. Start both streams after spawn
        // so larger weeks and responses cannot deadlock on a full pipe.
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let writer = Task.detached {
            let handle = input.fileHandleForWriting
            defer { try? handle.close() }
            _ = fcntl(handle.fileDescriptor, F_SETNOSIGPIPE, 1)
            try handle.write(contentsOf: Data(request.prompt.utf8))
        }
        let reader = Task.detached {
            let handle = output.fileHandleForReading
            defer { try? handle.close() }
            var body = Data()
            while let next = try handle.read(upToCount: 8193), !next.isEmpty {
                body.append(next)
                if body.count > 8192 { throw Failure.invalidReply }
            }
            return body
        }
        defer {
            if process.isRunning { process.terminate() }
            reader.cancel()
            writer.cancel()
        }
        let deadline = ContinuousClock.now + timeout
        while process.isRunning {
            if ContinuousClock.now >= deadline { throw Failure.timeout }
            try await Task.sleep(for: .milliseconds(100))
        }
        try Task.checkCancellation()
        guard process.terminationStatus == 0 else { throw Failure.unavailable }
        try await writer.value
        let data = try await reader.value
        try Task.checkCancellation()
        return try SchedulerReply.decode(data)
    }
}
