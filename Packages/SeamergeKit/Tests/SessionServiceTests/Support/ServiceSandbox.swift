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
  private let created = Date.now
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

  /// The paths of the files anywhere in the sandbox that hold `text`, in alphabetical order.
  func files(containing text: String) throws -> [String] {
    try FileManager.default.subpathsOfDirectory(atPath: folder.path).filter { path in
      let url = folder.appending(path: path)
      guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
        return false
      }
      return try Data(contentsOf: url).contains(Data(text.utf8))
    }.sorted()
  }

  /// The files beside the sandbox in the temporary folder of the user that hold `text`, a text
  /// that only this test writes.
  ///
  /// Every program of the user fills that folder, so only what changed since the sandbox was
  /// made is looked at: the items at the top of the folder, those within them, and of these the
  /// files of at most a megabyte, as a test writes them. An item that goes meanwhile, or that
  /// belongs to another program and cannot be read, is passed over.
  func temporaryFiles(containing text: String) throws -> [URL] {
    let keys: Set<URLResourceKey> = [
      .contentModificationDateKey, .fileSizeKey, .isRegularFileKey,
    ]
    let isNew = { [created] (url: URL) in
      let values = try? url.resourceValues(forKeys: keys)
      return values?.contentModificationDate.map { $0 >= created } ?? false
    }
    let items = try FileManager.default.contentsOfDirectory(
      at: FileManager.default.temporaryDirectory, includingPropertiesForKeys: Array(keys))
    let changed = items.filter {
      $0.lastPathComponent != folder.lastPathComponent && isNew($0)
    }
    let files = changed.flatMap { item in
      let within = FileManager.default.enumerator(at: item, includingPropertiesForKeys: Array(keys))
      return [item] + (within?.compactMap { $0 as? URL }.filter(isNew) ?? [])
    }
    return files.filter { file in
      guard let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true,
        values.fileSize ?? 0 <= 1 << 20, let bytes = try? Data(contentsOf: file)
      else { return false }
      return bytes.contains(Data(text.utf8))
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
      patchCache: patchCache, settings: settings, workStore: workStore, app: app,
      presentError: presentError)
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
