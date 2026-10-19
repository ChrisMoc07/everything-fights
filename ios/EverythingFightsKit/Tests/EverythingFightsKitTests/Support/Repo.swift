import Foundation

/// Files from the repo itself (the shared catalog, golden battles). Found by walking up from here.
enum Repo {
    static var root: URL? {
        var u = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while u.path != "/" {
            if FileManager.default.fileExists(atPath: u.appendingPathComponent("catalog/catalog.json").path) { return u }
            u.deleteLastPathComponent()
        }
        return nil
    }

    static func url(_ path: String) -> URL? { root?.appendingPathComponent(path) }
}
