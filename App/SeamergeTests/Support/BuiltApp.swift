import Foundation
import Testing

/// The app that the scheme builds next to the tests, which a test reads to check what ships.
func builtApp() throws -> URL {
  let app = Bundle(for: AppDelegate.self).bundleURL.deletingLastPathComponent()
    .appending(path: "Seamerge.app")
  try #require(FileManager.default.fileExists(atPath: app.path), "No app at \(app.path)")
  return app
}
