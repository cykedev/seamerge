import Foundation
import MergeModel
import Testing

@testable import SeamergeUI

/// The changed sides of a comparison on their own, without a window: which files may be written,
/// which sides count as changed after a copy, its undo and a reload, and writing them with the
/// check for a change by another app.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ChangedSidesTests {
  /// The comparison a window shows, which a test changes as copies, undo and reloading would.
  @MainActor
  private final class Shown {
    var session: Session

    init(_ session: Session) {
      self.session = session
    }
  }

  /// The changed sides of a window that shows `shown`, with a delegate that answers as told.
  @MainActor
  private final class Fixture: ChangedSidesDelegate {
    let sides: ChangedSides
    let original: Session
    private let window: Shown

    /// The comparison the window shows.
    var shown: Session {
      get { window.session }
      set { window.session = newValue }
    }

    /// Whether to reload a file that another app changed, in place of the window's version, or
    /// `nil` to give no answer.
    var reloadsChangedFile: Bool? = false

    /// What the delegate was asked or told, in order.
    private(set) var events: [String] = []

    init() async throws {
      let session = try await WritableComparisons.diff(old: "one\ntwo\n", new: "one\n2\n")
      original = session
      let window = Shown(session)
      self.window = window
      sides = ChangedSides(collectionNavigator: nil, diskWatch: DiskWatch()) { window.session }
      sides.delegate = self
    }

    /// Shows the comparison after copying every change to `target`, noting the file before.
    func copyAllChanges(to target: Side) async throws {
      sides.noteFileBeforeCopying(to: target)
      shown = try await shown.copying(ChangeCopy(allChangesFrom: target.other))
    }

    /// The bytes of the file of `side` on disk.
    func bytesOnDisk(of side: Side) throws -> Data {
      try Data(contentsOf: try #require(original.inputs[side].url))
    }

    func changedSides(
      _ sides: ChangedSides, shouldReload file: SourceFile, named name: String
    ) async -> Bool? {
      events.append("reload \(name)?")
      return reloadsChangedFile
    }

    func changedSides(
      _ sides: ChangedSides, shouldWriteInUTF8 name: String, in encoding: FileEncoding
    ) async -> Bool {
      events.append("UTF-8 for \(name)?")
      return false
    }

    func changedSides(_ sides: ChangedSides, didFailToWrite name: String, reason: String) async {
      events.append("failed \(name)")
    }

    func changedSides(_ sides: ChangedSides, reload file: SourceFile, as side: Side) async {
      events.append("reload \(side) as \(String(decoding: file.bytes, as: UTF8.self))")
    }
  }

  @Test func filesOnDiskThatTheUserChoseAreWritable() async throws {
    let fixture = try await Fixture()
    #expect(fixture.sides.writableSides == nil)

    fixture.sides.decideWritableSides(context: SessionContext())

    let writable = try #require(fixture.sides.writableSides)
    #expect(writable.contains(.a) && writable.contains(.b))
  }

  @Test func sideCopiedToIsEditedUntilUndoBringsBackItsBytes() async throws {
    let fixture = try await Fixture()
    fixture.sides.findEditedSides(context: SessionContext())
    #expect(fixture.sides.editedSides.isEmpty)
    #expect(!fixture.sides.hasChangedFiles)

    try await fixture.copyAllChanges(to: .b)
    fixture.sides.findEditedSides(context: SessionContext())

    #expect(fixture.sides.editedSides == [.b])
    #expect(fixture.sides.isEdited(.b) && !fixture.sides.isEdited(.a))
    #expect(fixture.sides.hasChangedFiles)
    #expect(fixture.sides.changedFileNames == ["Greeting.swift"])
    #expect(fixture.sides.shownChanges?.sides == [.b])

    fixture.shown = fixture.original
    fixture.sides.findEditedSides(context: SessionContext())

    #expect(fixture.sides.editedSides.isEmpty)
    #expect(fixture.sides.shownChanges == nil)
  }

  @Test func noSideIsEditedWhileTheWindowShowsNoLines() async throws {
    let fixture = try await Fixture()
    try await fixture.copyAllChanges(to: .a)
    fixture.sides.findEditedSides(context: SessionContext())
    #expect(fixture.sides.editedSides == [.a])

    fixture.sides.clearEditedSides()

    #expect(fixture.sides.editedSides.isEmpty)
    #expect(!fixture.sides.hasChangedFiles)
  }

  @Test func reloadedSideIsNoLongerEditedAndKeptVersionStaysEdited() async throws {
    let fixture = try await Fixture()
    try await fixture.copyAllChanges(to: .b)
    let url = try #require(fixture.shown.inputs.b.url)
    let written = Data("written by another app\n".utf8)
    try written.write(to: url)
    #expect(fixture.sides.isChange(written, of: fixture.shown.inputs.b))
    #expect(!fixture.sides.isChange(try fixture.bytesOnDisk(of: .a), of: fixture.shown.inputs.a))

    // Keep My Version: the file holds other bytes now, the window's version stays unsaved.
    let onDisk = SourceFile(bytes: written, label: "b", url: url)
    fixture.sides.noteOnDisk([onDisk])
    fixture.sides.findEditedSides(context: SessionContext())
    #expect(fixture.sides.editedSides == [.b])
    #expect(!fixture.sides.isChange(written, of: fixture.shown.inputs.b))

    // Reload: the window shows the file as it is on disk.
    fixture.shown = try await Session.diff(old: fixture.shown.inputs.a, new: onDisk)
    fixture.sides.noteOnDisk(fixture.shown.inputs.values)
    fixture.sides.findEditedSides(context: SessionContext())
    #expect(fixture.sides.editedSides.isEmpty)
  }

  @Test func writingWritesTheEditedSideAndTakesItAsSaved() async throws {
    let fixture = try await Fixture()
    try await fixture.copyAllChanges(to: .b)
    fixture.sides.findEditedSides(context: SessionContext())

    let writing = await fixture.sides.write()

    #expect(writing.isComplete)
    #expect(writing.writtenNames == ["Greeting.swift"])
    #expect(try fixture.bytesOnDisk(of: .b) == Data("one\ntwo\n".utf8))
    #expect(try fixture.bytesOnDisk(of: .a) == Data("one\ntwo\n".utf8))
    #expect(fixture.events.isEmpty)
    fixture.sides.findEditedSides(context: SessionContext())
    #expect(fixture.sides.editedSides.isEmpty)
  }

  @Test(arguments: [false, true])
  func changeByAnotherAppIsAskedAboutBeforeWriting(reloads: Bool) async throws {
    let fixture = try await Fixture()
    try await fixture.copyAllChanges(to: .b)
    fixture.sides.findEditedSides(context: SessionContext())
    try Data("written by another app\n".utf8).write(
      to: try #require(fixture.shown.inputs.b.url))
    fixture.reloadsChangedFile = reloads

    let writing = await fixture.sides.write()

    #expect(writing.isComplete == !reloads)
    #expect(!writing.reloadsKeptChanges)
    if reloads {
      #expect(
        fixture.events == [
          "reload Greeting.swift?", "reload b as written by another app\n",
        ])
      #expect(try fixture.bytesOnDisk(of: .b) == Data("written by another app\n".utf8))
    } else {
      #expect(fixture.events == ["reload Greeting.swift?"])
      #expect(try fixture.bytesOnDisk(of: .b) == Data("one\ntwo\n".utf8))
    }
  }

  /// Without an answer to whether to reload, the change of the other app stays: nothing is
  /// written, and the next save asks again.
  @Test func changeByAnotherAppWithoutAnAnswerIsNotOverwritten() async throws {
    let fixture = try await Fixture()
    try await fixture.copyAllChanges(to: .b)
    fixture.sides.findEditedSides(context: SessionContext())
    let written = Data("written by another app\n".utf8)
    try written.write(to: try #require(fixture.shown.inputs.b.url))
    fixture.reloadsChangedFile = nil

    let writing = await fixture.sides.write()

    #expect(!writing.isComplete)
    #expect(writing.writtenNames.isEmpty)
    #expect(fixture.events == ["reload Greeting.swift?"])
    #expect(try fixture.bytesOnDisk(of: .b) == written)

    fixture.reloadsChangedFile = false
    let again = await fixture.sides.write()

    #expect(again.isComplete)
    #expect(fixture.events == ["reload Greeting.swift?", "reload Greeting.swift?"])
  }
}
