import Darwin
import Foundation
import Testing

@testable import SessionStorage

/// The watcher of a file on its own: what it tells of a file written, replaced, removed and put
/// back, and that letting go of it ends the watching, also while the file changes.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct FileWatcherTests {
  /// A folder of its own for each test, with one file in it, removed when the test lets go of it.
  private final class Folder: Sendable {
    let url: URL

    init() throws {
      url = FileManager.default.temporaryDirectory.appending(
        path: "FileWatcherTests-\(UUID().uuidString)", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
      try Data("one\n".utf8).write(to: file)
    }

    deinit {
      #expect(throws: Never.self) { try FileManager.default.removeItem(at: url) }
    }

    /// The file the tests watch.
    var file: URL { url.appending(path: "watched.txt") }

    /// The text of the file now, or an empty text while there is none.
    var text: String {
      String(decoding: FileManager.default.contents(atPath: file.path) ?? Data(), as: UTF8.self)
    }

    /// How many descriptors this process holds open on the folder or on anything in it.
    func openDescriptorCount() throws -> Int {
      // The name of the folder is unique; its path differs from the one the system reports,
      // which resolves the link from /var to /private/var.
      let folderName = "/" + url.lastPathComponent
      var count = 0
      for entry in try FileManager.default.contentsOfDirectory(atPath: "/dev/fd") {
        guard let descriptor = Int32(entry) else { continue }
        var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        // A descriptor closed since the listing, or one without a path, such as a socket, fails.
        guard fcntl(descriptor, F_GETPATH, &path) == 0 else { continue }
        let opened = String(
          decoding: path.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
        if opened.hasSuffix(folderName) || opened.contains(folderName + "/") {
          count += 1
        }
      }
      return count
    }

    /// Appends `line` to the file in place, as a log or a tool that keeps the file open does.
    func append(_ line: String) throws {
      let handle = try FileHandle(forWritingTo: file)
      try handle.seekToEnd()
      try handle.write(contentsOf: Data(line.utf8))
      try handle.close()
    }
  }

  @Test func watcherTellsOfWritingReplacingRemovingAndPuttingBack() async throws {
    let folder = try Folder()
    let (events, continuation) = AsyncStream.makeStream(of: Void.self)
    let watcher = FileWatcher(url: folder.file) { continuation.yield() }
    var iterator = events.makeAsyncIterator()

    try folder.append("two\n")
    #expect(await iterator.next() != nil)
    try Data("replaced\n".utf8).write(to: folder.file, options: .atomic)
    #expect(await iterator.next() != nil)
    try FileManager.default.removeItem(at: folder.file)
    #expect(await iterator.next() != nil)
    try Data("back\n".utf8).write(to: folder.file)
    #expect(await iterator.next() != nil)
    withExtendedLifetime(watcher) {}
  }

  /// A watcher follows a file to its replacement and tells of writing to it in place.
  ///
  /// Writing in place changes nothing in the folder, so only a watcher of the new file tells.
  /// Each round waits for a change that shows the line written last, which a late report of the
  /// replacement may show at most for the first rounds.
  @Test func watcherFollowsAReplacedFileAndTellsOfWritingInPlace() async throws {
    let folder = try Folder()
    let (contents, continuation) = AsyncStream.makeStream(of: String.self)
    let watcher = FileWatcher(url: folder.file) { continuation.yield(folder.text) }
    var iterator = contents.makeAsyncIterator()
    try Data("replaced\n".utf8).write(to: folder.file, options: .atomic)
    #expect(await iterator.next() != nil)

    for round in 1...6 {
      try folder.append("line \(round)\n")
      while let content = await iterator.next(), !content.contains("line \(round)\n") {}
    }
    withExtendedLifetime(watcher) {}
  }

  /// Letting go of a watcher closes what it watched with: the file and its folder.
  ///
  /// Dispatch closes them on the queue of the watcher once their sources are cancelled, a little
  /// later; a watcher that never cancels them keeps them open, until the time limit of the suite
  /// cancels the test.
  @Test func watcherLetGoClosesTheFileAndTheFolderItWatched() async throws {
    let folder = try Folder()
    do {
      let watcher = FileWatcher(url: folder.file) {}
      #expect(try folder.openDescriptorCount() == 2)
      withExtendedLifetime(watcher) {}
    }

    while try folder.openDescriptorCount() > 0 {
      try Task.checkCancellation()
      await Task.yield()
    }
  }

  /// Letting go of a watcher while the file is being written ends the watching: the
  /// watcher goes away with the action it calls, though events of the file reach its queue at
  /// the same time.
  @Test(arguments: 1...5)
  func watcherLetGoWhileTheFileChangesEndsAndLetsGoOfItsAction(round: Int) async throws {
    let folder = try Folder()
    let file = folder.file
    let (released, releasing) = AsyncStream.makeStream(of: Void.self)
    let (events, continuation) = AsyncStream.makeStream(of: Void.self)
    let writer: Task<Void, any Error>
    do {
      // Only the watcher holds the action, so that the action goes once the watcher lets go.
      let watcher = FileWatcher(url: file) {
        [
          action = Action {
            continuation.yield()
          } released: {
            releasing.yield()
          }
        ] in
        action.call()
      }
      writer = Task.detached {
        for line in 1...200 {
          let handle = try FileHandle(forWritingTo: file)
          try handle.seekToEnd()
          try handle.write(contentsOf: Data("line \(line) of round \(round)\n".utf8))
          try handle.close()
        }
      }
      var iterator = events.makeAsyncIterator()
      #expect(await iterator.next() != nil)
      withExtendedLifetime(watcher) {}
    }

    var releases = released.makeAsyncIterator()
    #expect(await releases.next() != nil)
    try await writer.value
  }
}

/// The action of a watcher, which says when it goes away.
private final class Action: Sendable {
  private let body: @Sendable () -> Void
  private let released: @Sendable () -> Void

  init(_ body: @escaping @Sendable () -> Void, released: @escaping @Sendable () -> Void) {
    self.body = body
    self.released = released
  }

  deinit {
    released()
  }

  func call() {
    body()
  }
}
