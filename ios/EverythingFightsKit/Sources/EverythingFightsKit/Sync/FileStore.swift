import Foundation

/// The save file. One JSON file, written atomically so it's never half-written.
public struct FileStore: Sendable {
    public let url: URL

    public init(directory: URL) {
        url = directory.appendingPathComponent("game-state.json")
    }

    public func load() throws -> GameState {
        guard FileManager.default.fileExists(atPath: url.path) else { return GameState() }
        // default dates on purpose: ISO-8601 drops the sub-second part and breaks round trips
        return try JSONDecoder().decode(GameState.self, from: Data(contentsOf: url))
    }

    public func save(_ state: GameState) throws {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try e.encode(state).write(to: url, options: .atomic)
    }
}
