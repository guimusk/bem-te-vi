import Foundation

/// Asks `gh` for the login already on this Mac. The token stays in memory: it is never saved or printed.
public actor GHToken {
    private var current: Task<String, Error>?

    public init() {}

    func token() async throws -> String {
        if let current { return try await current.value }
        let task = Task.detached { try Self.askGH() }
        current = task
        do { return try await task.value } catch {
            current = nil
            throw error
        }
    }

    /// Drops the refused token, unless another request has already replaced it.
    func discard(_ rejected: String) async {
        if let current, (try? await current.value) == rejected { self.current = nil }
    }

    private static func askGH() throws -> String {
        let home = NSHomeDirectory()
        // An app opened from Finder doesn't get the terminal's PATH.
        let places = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "\(home)/.local/bin/gh", "/usr/bin/gh"]
        guard let path = places.first(where: FileManager.default.isExecutableFile(atPath:)) else {
            throw FetchError.ghMissing
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["auth", "token", "--hostname", "github.com"]
        var environment = ProcessInfo.processInfo.environment
        environment["GH_PROMPT_DISABLED"] = "1"
        process.environment = environment
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { throw FetchError.ghMissing }
        let limit = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 15, execute: limit)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        limit.cancel()
        let token = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard process.terminationStatus == 0, !token.isEmpty else { throw FetchError.ghLoggedOut }
        return token
    }
}
