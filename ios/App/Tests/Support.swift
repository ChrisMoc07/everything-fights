import Foundation

/// A fresh, empty folder for one test's save file.
func tempDir() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("ef-app-\(UUID().uuidString)")
}
