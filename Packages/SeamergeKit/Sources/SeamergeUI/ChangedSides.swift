import FolderCompare
import Foundation
import MergeModel
import TextIO
import os

/// The files of the comparisons of a window with copied changes that are not saved: which files
/// may be written, what they hold on disk, which sides of the comparison in view have changes,
/// which files of the window have them, and writing them.
///
/// The window shows the files and asks this type about them, as it asks its
/// ``CollectionNavigator``: the comparison in view is the one the window shows at the moment, and
/// the changes of the files of a collection that the window does not show are those the
/// navigator keeps.
/// While the changes are written, the delegate answers the questions it takes a sheet for.
@MainActor
final class ChangedSides {
  /// What the writing of the files was, and what it left.
  struct Writing {
    /// Whether every file with copied changes was written.
    var isComplete = false

    /// The names of the files written, in the order they were written.
    var writtenNames: [String] = []

    /// Whether a file whose changes the navigator keeps was taken from disk in place of its
    /// changes, or its changes were forgotten.
    var reloadsKeptChanges = false
  }

  /// Answers the questions of writing, and shows a side of the comparison in view reloaded.
  weak var delegate: (any ChangedSidesDelegate)?

  /// Which files of the comparison in view may be written by copying changes, decided as the
  /// window first shows them; `nil` before, and where a file was not read from disk.
  private(set) var writableSides: WritableSides?

  /// The sides of the comparison in view whose copied changes are not saved.
  private(set) var editedSides: Set<Side> = []

  /// The locations of the files that ``writableSides`` was decided for.
  private var writableFileURLs: [URL?] = []

  /// The bytes of the files of the comparisons on disk, as far as the window knows them.
  private var filesOnDisk = FilesOnDisk()

  private let collectionNavigator: CollectionNavigator?
  private let diskWatch: DiskWatch

  /// The comparison the window shows now.
  private let shownSession: () -> Session

  private static let logger = Logger(category: "SeamergeUI")

  /// Creates the changed sides of a window that keeps the changes of the other files of its
  /// collection in `collectionNavigator`, watches its files with `diskWatch`, which learns of
  /// every file written, and shows the comparison that `shownSession` gives at any moment.
  init(
    collectionNavigator: CollectionNavigator?, diskWatch: DiskWatch,
    shownSession: @escaping () -> Session
  ) {
    self.collectionNavigator = collectionNavigator
    self.diskWatch = diskWatch
    self.shownSession = shownSession
  }

  /// Decides once which files of the comparison in view may be written, a comparison that
  /// `context` describes, as the window shows files it did not show before.
  func decideWritableSides(context: SessionContext) {
    let inputs = shownSession().inputs
    let urls = [inputs.a.url, inputs.b.url]
    guard urls != writableFileURLs || writableSides == nil else { return }
    writableFileURLs = urls
    writableSides = inputs.a.url.flatMap { old in
      inputs.b.url.map { new in
        WritableSides(
          old: SessionFile(url: old, label: inputs.a.label),
          new: SessionFile(url: new, label: inputs.b.label), context: context)
      }
    }
  }

  /// Finds the sides of the comparison in view, which `context` describes, whose copied changes
  /// are not saved: those the window may write whose text differs from what their files hold on
  /// disk.
  func findEditedSides(context: SessionContext) {
    decideWritableSides(context: context)
    guard let writableSides else {
      editedSides = []
      return
    }
    let inputs = shownSession().inputs
    editedSides = Set(
      Side.allCases.filter { side in
        writableSides.contains(side) && filesOnDisk.hasChanges(inputs[side])
      })
  }

  /// Counts no side of the comparison in view as edited, as while the window shows none of its
  /// lines.
  func clearEditedSides() {
    editedSides = []
  }

  /// Whether the input of `side` in the comparison in view has copied changes that are not
  /// saved.
  func isEdited(_ side: Side) -> Bool {
    editedSides.contains(side)
  }

  /// Notes what the file of `side` of the comparison in view holds on disk before the first copy
  /// changes it, unless that is known already.
  func noteFileBeforeCopying(to side: Side) {
    let file = shownSession().inputs[side]
    guard let url = file.url, filesOnDisk[url] == nil else { return }
    filesOnDisk.note(file.bytes, at: url)
  }

  /// Notes that each of `files` is what its file holds on disk, as after the window read it
  /// anew, or kept its own version over a change of another app.
  func noteOnDisk(_ files: some Sequence<SourceFile>) {
    filesOnDisk.noteRead(files)
  }

  /// Forgets what the files of `files` hold on disk, as after the window read them anew and holds
  /// no changes of them.
  func forgetOnDisk(_ files: some Sequence<SourceFile>) {
    filesOnDisk.forget(files)
  }

  /// Whether `bytes`, which the file of `file` holds on disk now, differ from what the window
  /// knows of the file: the bytes it noted, else those of `file` as it shows it.
  func isChange(_ bytes: Data, of file: SourceFile) -> Bool {
    guard let url = file.url else { return false }
    return bytes != filesOnDisk[url] ?? file.bytes
  }

  /// The comparison in view with its copied changes, if it has any.
  var shownChanges: ChangedComparison? {
    editedSides.isEmpty
      ? nil : ChangedComparison(session: shownSession(), sides: editedSides)
  }

  /// Whether a file of the window has copied changes that are not saved: one of the comparison
  /// in view, or of another file of its collection.
  var hasChangedFiles: Bool {
    !editedSides.isEmpty || !(collectionNavigator?.changedFiles.isEmpty ?? true)
  }

  /// The names of the files with copied changes, as the sheets say them.
  var changedFileNames: [String] {
    changedFiles.map { Self.name(of: $0.file) }
  }

  /// The files with copied changes that are not saved: those of the comparison in view, then
  /// those that the navigator keeps for the files of the collection, in the order of the list,
  /// each with the path of its file in the collection; `keptAt` is `nil` for a file of the
  /// comparison in view.
  ///
  /// Either kind was decided writable as the window showed it. A file that the window is about
  /// to show again still counts as kept until its lines are there, while the panes stand empty.
  /// Each file comes once: as the window goes to another file, it keeps the changes of the file
  /// it still shows for a moment, which are the same.
  private var changedFiles: [(file: SourceFile, keptAt: String?)] {
    var files: [(SourceFile, String?)] = (shownChanges?.changedFiles ?? []).map { ($0, nil) }
    if let collectionNavigator {
      let kept = collectionNavigator.changedFiles
      var listedURLs = Set(files.compactMap(\.0.url))
      for file in collectionNavigator.collection.files {
        guard let changed = kept[file.path] else { continue }
        for changedFile in changed.changedFiles {
          if let url = changedFile.url, !listedURLs.insert(url).inserted {
            continue
          }
          files.append((changedFile, file.path))
        }
      }
    }
    return files
  }

  /// The name of `file` in a sheet: that of its file on disk.
  private static func name(of file: SourceFile) -> String {
    file.url?.lastPathComponent ?? file.label
  }

  /// Writes every file with copied changes into its file on disk, and tells how far it came.
  ///
  /// Each file keeps its encoding, byte order mark and line endings, which the copy gave it,
  /// and its permissions; a symbolic link stays, and the file it leads to is written. A file is
  /// replaced atomically: a failure leaves it as it was, the delegate says why, and the files
  /// after it are not written. If another app changed a file since the window read it, the
  /// delegate asks whether to keep the window's version or to reload the file, after which
  /// nothing more is written; without an answer, nothing more is written either, so that the
  /// change of the other app is never overwritten unasked. An answer is about the file as it was
  /// when the delegate asked: one that changed again meanwhile, or while the delegate offered
  /// UTF-8, is asked about again. A file whose encoding could not hold the copied text holds it in
  /// UTF-8, which the delegate offers first. Only the files that the window decided writable are
  /// among them, never a copy of Git.
  ///
  /// The files are written as they are when writing begins, away from the main actor, while the
  /// user goes on working: a change copied meanwhile counts as unsaved. Once a file is written,
  /// the navigator forgets the changes it keeps of every file that holds them on disk now.
  func write() async -> Writing {
    var writing = Writing()
    defer {
      if !writing.writtenNames.isEmpty {
        forgetKeptChangesOnDisk()
      }
    }
    // The files of the comparison in view belong to the file in view when writing begins, also
    // once the window goes on to another file meanwhile and keeps their changes for it.
    let shownPath = collectionNavigator?.shownFile?.path
    for (file, keptAt) in changedFiles {
      let name = Self.name(of: file)
      guard let url = file.url else {
        Self.logger.fault("A changed file has no location: \(name, privacy: .public)")
        return writing
      }
      switch await askBeforeWriting(file, named: name, to: url) {
      case .write:
        break
      case .stop:
        return writing
      case .reload(let reloaded):
        if keptAt == nil, collectionNavigator?.shownFile?.path == shownPath {
          await reloadShown(reloaded)
        } else {
          await reloadKept(reloaded, at: keptAt ?? shownPath)
          writing.reloadsKeptChanges = true
        }
        return writing
      }
      do {
        try await Self.replace(url, with: file.bytes)
      } catch {
        Self.logger.error("Saving \(url.path, privacy: .public) failed: \(error, privacy: .public)")
        await delegate?.changedSides(
          self, didFailToWrite: name, reason: error.localizedDescription)
        return writing
      }
      filesOnDisk.note(file.bytes, at: url)
      diskWatch.remember(file.bytes, at: url)
      writing.writtenNames.append(name)
      if let path = keptAt ?? shownPath {
        collectionNavigator?.forgetReading(at: path)
      }
    }
    writing.isComplete = true
    return writing
  }

  /// What the answers to the questions before a file is written lead to.
  private enum Answer {
    /// The file is written.
    case write

    /// Nothing more is written.
    case stop

    /// The file is taken as another app wrote it, and nothing more is written.
    case reload(SourceFile)
  }

  /// Asks the delegate what there is to ask before `file`, called `name`, is written to `url`:
  /// about a change of another app and about UTF-8.
  ///
  /// The last thing before writing is a look at the file, after every answer and everything else
  /// that takes a moment.
  ///
  /// Only keeping the window's version makes that of the other app known, or later reloading it:
  /// without an answer, or if it cannot be reloaded, the next save asks again.
  private func askBeforeWriting(
    _ file: SourceFile, named name: String, to url: URL
  ) async -> Answer {
    var offersUTF8 = file.encoding == .utf8
    while true {
      if let changed = FileManager.default.contents(atPath: url.path(percentEncoded: false)),
        changed != filesOnDisk[url]
      {
        let changedFile = SourceFile(bytes: changed, label: file.label, url: url)
        guard
          let reloads = await delegate?.changedSides(self, shouldReload: changedFile, named: name)
        else {
          Self.logger.fault(
            "Not saving \(name, privacy: .public), changed by another app, without an answer")
          return .stop
        }
        diskWatch.remember(changed, at: url)
        guard !reloads else {
          return .reload(changedFile)
        }
        filesOnDisk.note(changed, at: url)
        continue
      }
      guard offersUTF8 else { return .write }
      offersUTF8 = false
      guard let known = filesOnDisk[url], let encoding = await Self.encoding(of: known),
        encoding != .utf8
      else { continue }
      guard await delegate?.changedSides(self, shouldWriteInUTF8: name, in: encoding) ?? false
      else { return .stop }
    }
  }

  /// The encoding of `bytes`, or `nil` if they are not text, recognized away from the main actor.
  @concurrent
  private static func encoding(of bytes: Data) async -> FileEncoding? {
    SourceFile(bytes: bytes, label: "").encoding
  }

  /// Replaces the file at `url`, or the file a link there leads to, with `bytes`, away from the
  /// main actor.
  ///
  /// - Throws: The error of the file system if the file cannot be written.
  @concurrent
  private static func replace(_ url: URL, with bytes: Data) async throws {
    try FileReplacement.replace(url, with: bytes)
  }

  /// Has the delegate take `reloaded`, which another app wrote into a file of the comparison in
  /// view while it had copied changes, in place of those changes.
  private func reloadShown(_ reloaded: SourceFile) async {
    let inputs = shownSession().inputs
    guard let side = Side.allCases.first(where: { inputs[$0].url == reloaded.url }) else { return }
    await delegate?.changedSides(self, reload: reloaded, as: side)
  }

  /// Takes `reloaded`, which another app wrote into a file of the file at `path` while the
  /// navigator kept its copied changes, in place of those changes; the window reads the file
  /// anew when it shows it again.
  ///
  /// The other side of the file keeps its copied changes: they are the user's, and only the user
  /// lets them go.
  private func reloadKept(_ reloaded: SourceFile, at path: String?) async {
    guard let path, let collectionNavigator else { return }
    if let kept = collectionNavigator.changedFiles[path],
      let side = Side.allCases.first(where: { kept.session.inputs[$0].url == reloaded.url }),
      kept.sides.count > 1
    {
      if await collectionNavigator.reload(side, ofChangesAt: path, with: reloaded) {
        noteOnDisk([reloaded])
      }
    } else {
      collectionNavigator.forgetChanges(at: path)
      if path == collectionNavigator.shownFile?.path {
        // The window waits to show the copies it kept; once it shows them, it takes the file as
        // it is on disk instead, as for any change of a file without copies.
        diskWatch.filesMayHaveChanged()
      }
    }
  }

  /// Forgets the changes kept of the files that hold them on disk now, as after they were
  /// written.
  private func forgetKeptChangesOnDisk() {
    guard let collectionNavigator else { return }
    for (path, changed) in collectionNavigator.changedFiles
    where !changed.changedFiles.contains(where: filesOnDisk.hasChanges) {
      collectionNavigator.forgetChanges(at: path)
    }
  }
}
