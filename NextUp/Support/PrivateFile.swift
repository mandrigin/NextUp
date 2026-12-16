import Foundation

/// Create the file with owner-only access before atomically replacing the old copy.
func writePrivateFile(_ data: Data, to url: URL) throws {
    let dir = url.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let tmp = dir.appendingPathComponent(UUID().uuidString)
    guard FileManager.default.createFile(atPath: tmp.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    defer { try? FileManager.default.removeItem(at: tmp) }
    if rename(tmp.path, url.path) != 0 { throw CocoaError(.fileWriteUnknown) }
}
