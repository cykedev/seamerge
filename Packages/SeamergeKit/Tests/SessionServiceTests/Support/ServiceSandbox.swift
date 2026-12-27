import AppKit
import FolderCompare
import Foundation
import SeamergeUI
import SessionIPC
import SessionService
import SessionStorage
import Testing

/// A temporary folder for one test of the coordinator: its socket, its user defaults and the
/// files it merges.
///
/// From the first sandbox on, every window the process shows is transparent, so that the
/// windows of the tests stay out of sight, and none of them animates.
@MainActor
final class ServiceSandbox {
  let folder: URL
  let defaults: UserDefaults
  /// The settings of the app in the test, kept in its user defaults.
  let settings: UserSettings
  /// The requirement the coordinator in the test sets for the programs it serves: the code of
  /// the test itself, whose clients run in the same process.
  let clientRequirement: String
  /// The errors the coordinator would show, in the order it showed them.
  private(set) var presentedErrors: [any Error] = []
  private let suiteName = "app.eiden.seamerge.tests.\(UUID().uuidString)"

  init() throws {
    TransparentWindows.turnOn()
    WindowAnimations.turnOff()
    // Socket paths are limited to 103 bytes, so the folder name stays short.
    folder = FileManager.default.temporaryDirectory.appending(
      path: "SM-\(UUID().uuidString.prefix(8))", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defaults = try #require(UserDefaults(suiteName: suiteName))
    settings = UserSettings(defaults: defaults)
    clientRequirement = try requirementOfTheTestProcess()
  }

  isolated deinit {
    defaults.removePersistentDomain(forName: suiteName)
    do {
      try FileManager.default.removeItem(at: folder)
    } catch {
      Issue.record(error, "The sandbox could not be removed")
    }
  }

  /// Where the coordinator in the test keeps the copies of collected files.
  var collectionCache: CollectionCache {
    CollectionCache(folder: folder.appending(path: "Collections", directoryHint: .isDirectory))
  }

  /// The copies of collected files that the coordinator in the test keeps, each collection in a
  /// folder of its own.
  var keptCollectionCopies: [String] {
    get throws {
      let url = collectionCache.folder
      guard FileManager.default.fileExists(atPath: url.path) else { return [] }
      return try FileManager.default.contentsOfDirectory(atPath: url.path)
    }
  }

  /// Where the coordinator in the test keeps the work of unfinished merges, which the sandbox
  /// removes with its folder.
  lazy var workStore = MergeWorkStore(
    folder: folder.appending(path: "Merges", directoryHint: .isDirectory))

  /// The files in the folder of work of the coordinator in the test.
  var keptWorkFiles: [String] {
    get throws {
      let url = folder.appending(path: "Merges", directoryHint: .isDirectory)
      guard FileManager.default.fileExists(atPath: url.path) else { return [] }
      return try FileManager.default.contentsOfDirectory(atPath: url.path)
    }
  }

  /// Where the coordinator in the test keeps the copies of the patches it shows.
  var patchCache: PatchCache {
    PatchCache(folder: folder.appending(path: "Patch", directoryHint: .isDirectory))
  }

  /// The copies of patches that the coordinator in the test keeps, each in a folder of its own.
  var keptPatches: [String] {
    get throws {
      let url = folder.appending(path: "Patch", directoryHint: .isDirectory)
      guard FileManager.default.fileExists(atPath: url.path) else { return [] }
      return try FileManager.default.contentsOfDirectory(atPath: url.path)
    }
  }

  /// Where the coordinator in the test keeps the copies of the sides of files with conflict
  /// markers.
  var conflictCache: ConflictCache {
    ConflictCache(folder: folder.appending(path: "Conflicts", directoryHint: .isDirectory))
  }

  /// The copies of the sides of files with conflict markers that the coordinator in the test
  /// keeps, each in a folder of its own.
  var keptConflictCopies: [String] {
    get throws {
      let url = folder.appending(path: "Conflicts", directoryHint: .isDirectory)
      guard FileManager.default.fileExists(atPath: url.path) else { return [] }
      return try FileManager.default.contentsOfDirectory(atPath: url.path)
    }
  }

  /// Where the coordinator in the test listens for the helper.
  var socketURL: URL { folder.appending(path: "s.sock") }

  /// Records the errors the coordinator would show.
  var presentError: (any Error) -> Void {
    { [weak self] error in self?.presentedErrors.append(error) }
  }

  /// A coordinator that listens at the socket of the sandbox, with `recorder`, which it does not
  /// keep, as its delegate, and names `app` as the copy of Seamerge that runs, by default that
  /// of the main bundle.
  func startCoordinator(
    recorder: WindowRecorder? = nil, app: SeamergeCopy? = SeamergeCopy(appIn: .main)
  ) throws -> SessionCoordinator {
    let coordinator = SessionCoordinator(
      socketURL: socketURL, clientRequirement: clientRequirement, cache: collectionCache,
      patchCache: patchCache, conflictCache: conflictCache, settings: settings,
      workStore: workStore, app: app, presentError: presentError)
    coordinator.delegate = recorder
    try coordinator.start()
    return coordinator
  }

  /// Writes `text` into a file named `name` and returns its URL.
  @discardableResult
  func file(_ name: String, _ text: String = "line\n") throws -> URL {
    let url = folder.appending(path: name)
    try Data(text.utf8).write(to: url)
    return url
  }

  /// A merge of three small files into `story.txt`, as the helper would send it.
  func mergeRequest(context: SessionRequest.MergeContext = .init()) throws -> SessionRequest {
    .merge(
      SessionRequest.Merge(
        base: try file("story_BASE.txt", "one\ntwo\nthree\n"),
        local: try file("story_LOCAL.txt", "one\nmine\nthree\n"),
        remote: try file("story_REMOTE.txt", "one\ntheirs\nthree\n"),
        output: try file("story.txt", "one\n<<<<<<< HEAD\nmine\n=======\ntheirs\n>>>>>>> b\n"),
        context: context))
  }

  /// A comparison as `git difftool` asks for it: the second of three files, a temporary copy
  /// before the change on the left and the working copy on the right.
  func comparisonRequest() throws -> SessionRequest {
    .diff(
      SessionRequest.Diff(
        left: try file("story_LEFT.txt", "one\ntwo\nthree\n"),
        right: try file("story.txt", "one\nchanged\nthree\n"), displayPath: "src/story.txt",
        context: SessionRequest.DiffContext(
          leftRole: .before, rightRole: .workingCopy,
          filePosition: SessionRequest.FilePosition(number: 2, count: 3))))
  }
}

/// Runs `request` against the coordinator in the test, as the helper does, in a task of its own.
func perform(_ request: SessionRequest, at socketURL: URL) -> Task<SessionReply, any Error> {
  Task {
    try await SessionClient(socketURL: socketURL).perform(request)
  }
}
