import Foundation
import MergeModel
import SessionStorageTestSupport
import Testing

@testable import SessionStorage

/// The keeper of the work of a merge on its own, as a window drives it: the test hands it the
/// snapshots and fires its timer, and the keeper captures and writes in the background, as in the
/// app.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct MergeWorkKeeperTests {
  /// A merge of three short files with one conflict, and its result with the conflict taken from
  /// A.
  private struct Merge {
    let session: Session
    let decided: ResultDocument
    let decidedText: String

    init() async throws {
      session = try await Session.merge(
        base: SourceFile(bytes: Data("line\n".utf8), label: "base"),
        a: SourceFile(bytes: Data("line from a\n".utf8), label: "a"),
        b: SourceFile(bytes: Data("line from b\n".utf8), label: "b"))
      var document = ResultDocument(session: session)
      let conflict = try #require(session.blocks.first { $0.kind == .conflict })
      let plan = document.planChoosing([.a], in: conflict)
      var text = document.initialText as NSString
      var replacedTexts: [String] = []
      for replacement in plan.replacements {
        let range = NSRange(
          location: replacement.range.lowerBound, length: replacement.range.count)
        replacedTexts.append(text.substring(with: range))
        text = text.replacingCharacters(in: range, with: replacement.text) as NSString
      }
      document.apply(plan, replacedTexts: replacedTexts)
      decided = document
      decidedText = text as String
    }

    var key: MergeKey { MergeKey(session.inputs) }

    /// The work with the conflict decided, as a window takes it at `date`.
    func snapshot(at date: Date) -> WorkSnapshot {
      WorkSnapshot(
        document: decided, text: decidedText, format: ResultFormat(resultOf: session),
        currentBlock: nil, savedAt: date)
    }

    /// The result as loaded, which leaves nothing to keep.
    func snapshotAsLoaded(at date: Date) -> WorkSnapshot {
      let document = ResultDocument(session: session)
      return WorkSnapshot(
        document: document, text: document.initialText, format: ResultFormat(resultOf: session),
        currentBlock: nil, savedAt: date)
    }
  }

  @Test func timerOfTheAppCallsTheActionLaterNotAtOnce() async {
    var isCalled = false
    await withCheckedContinuation { continuation in
      SleepingWorkTimer().schedule(after: .zero) {
        isCalled = true
        continuation.resume()
      }
      #expect(!isCalled)
    }
    #expect(isCalled)
  }

  @Test func stepsUntilTheTimerFiresAreKeptTogetherInOneWrite() async throws {
    let merge = try await Merge()
    let folder = WorkFolder()
    let keeper = folder.keeper()
    var snapshotCount = 0
    keeper.snapshot = {
      snapshotCount += 1
      return merge.snapshot(at: WorkFolder.start)
    }
    keeper.keepWork(of: merge.session.inputs)

    for _ in 1...3 {
      keeper.workDidChange()
    }
    #expect(folder.timer.delays == [MergeWorkKeeper.interval])
    #expect(snapshotCount == 0)

    folder.timer.fire()
    await keeper.lastOperation?.value
    #expect(snapshotCount == 1)
    #expect(try await folder.work(of: merge.session.inputs)?.savedAt == WorkFolder.start)

    keeper.workDidChange()
    #expect(folder.timer.delays == [MergeWorkKeeper.interval, MergeWorkKeeper.interval])
  }

  /// Snapshots taken one after another are written in their order, each after the one before
  /// has ended, so that the folder holds the last one, however the writes in the background are
  /// timed.
  @Test func writesEndInTheOrderOfTheirSnapshots() async throws {
    let merge = try await Merge()
    let folder = WorkFolder()
    let keeper = folder.keeper()
    keeper.keepWork(of: merge.session.inputs)
    let count = 40
    var number = 0
    keeper.snapshot = { merge.snapshot(at: WorkFolder.start + TimeInterval(number)) }

    var writes: [Task<Void, Never>] = []
    for next in 1...count {
      number = next
      writes.append(try #require(keeper.keepNow()))
    }
    await writes[count - 1].value

    let work = try #require(try await folder.work(of: merge.session.inputs))
    #expect(work.savedAt == WorkFolder.start + TimeInterval(count))
    #expect(keeper.lastOperation == nil)
  }

  /// Closing a window keeps its work at once, without waiting for the timer; the timer that
  /// fires afterwards finds nothing left to keep.
  @Test func keepingNowWritesAtOnceAndLeavesTheTimerNothing() async throws {
    let merge = try await Merge()
    let folder = WorkFolder()
    let keeper = folder.keeper()
    keeper.snapshot = { merge.snapshot(at: WorkFolder.start) }
    keeper.keepWork(of: merge.session.inputs)
    keeper.workDidChange()

    await keeper.keepNow()?.value

    #expect(try await folder.work(of: merge.session.inputs)?.savedAt == WorkFolder.start)
    folder.timer.fire()
    #expect(keeper.lastOperation == nil)
  }

  @Test func nothingIsKeptWithoutASnapshotOrBeforeTheKeyIsKnown() async throws {
    let merge = try await Merge()
    let folder = WorkFolder()
    let keeper = folder.keeper()
    keeper.snapshot = { merge.snapshot(at: WorkFolder.start) }

    #expect(keeper.keepNow() == nil)

    keeper.keepWork(of: merge.session.inputs)
    keeper.snapshot = { nil }
    #expect(keeper.keepNow() == nil)
    #expect(try folder.fileNames.isEmpty)
  }

  /// A result as loaded removes only work that the keeper wrote or that the window restored;
  /// work that was in the folder before, and that the window did not take, stays.
  @Test func onlyWorkTheKeeperKnowsIsRemoved() async throws {
    let merge = try await Merge()
    let folder = WorkFolder()
    let earlier = try #require(
      MergeWork(
        capturing: merge.decided, text: merge.decidedText, key: merge.key,
        format: ResultFormat(resultOf: merge.session), currentBlock: nil,
        savedAt: WorkFolder.start))
    try await folder.store.write(earlier)
    let keeper = folder.keeper()
    keeper.snapshot = { merge.snapshotAsLoaded(at: WorkFolder.start) }

    keeper.keepWork(of: merge.session.inputs)
    await keeper.keepNow()?.value
    #expect(try await folder.work(of: merge.session.inputs) == earlier)

    keeper.restore(EarlierWork(key: merge.key, work: earlier)) {}
    await keeper.keepNow()?.value
    #expect(try await folder.work(of: merge.session.inputs) == nil)
  }

  @Test func finishedMergeRemovesItsWorkAfterTheWritesBefore() async throws {
    let merge = try await Merge()
    let folder = WorkFolder()
    let keeper = folder.keeper()
    keeper.snapshot = { merge.snapshot(at: WorkFolder.start) }
    keeper.keepWork(of: merge.session.inputs)

    #expect(keeper.keepNow() != nil)
    let removal = try #require(keeper.removeWork())
    await removal.value

    #expect(try folder.fileNames.isEmpty)
    #expect(keeper.keepNow() == nil)
  }

  @Test func earlierWorkOfAMergeIsFoundUnderItsKey() async throws {
    let merge = try await Merge()
    let folder = WorkFolder()
    let keeper = folder.keeper()
    keeper.snapshot = { merge.snapshot(at: WorkFolder.start) }

    let none = await MergeWorkKeeper.earlierWork(of: merge.session.inputs, in: folder.store)
    #expect(none.key == merge.key)
    #expect(none.work == nil)

    keeper.keepWork(of: merge.session.inputs)
    await keeper.keepNow()?.value
    let found = await MergeWorkKeeper.earlierWork(of: merge.session.inputs, in: folder.store)
    #expect(found.work?.savedAt == WorkFolder.start)
  }

  @Test func earlierWorkIsLookedUpOnceAndLetGoOfOnceItIsBack() async throws {
    let merge = try await Merge()
    let folder = WorkFolder()
    let keeper = folder.keeper()
    keeper.snapshot = { merge.snapshot(at: WorkFolder.start) }
    keeper.keepWork(of: merge.session.inputs)
    await keeper.keepNow()?.value
    #expect(keeper.earlierWork == nil)

    let lookup = keeper.lookUpEarlierWork(of: merge.session.inputs)
    #expect(keeper.earlierWork == lookup)
    let earlier = await lookup.value
    #expect(earlier.key == merge.key)
    #expect(earlier.work?.savedAt == WorkFolder.start)

    keeper.restore(earlier) {}
    #expect(keeper.earlierWork == nil)
  }

  /// The steps that put earlier work back are no steps of the user: they keep nothing and start
  /// no timer, and the first step afterwards counts again.
  @Test func puttingEarlierWorkBackIsNoStepOfTheUser() async throws {
    let merge = try await Merge()
    let folder = WorkFolder()
    let keeper = folder.keeper()
    var snapshotCount = 0
    keeper.snapshot = {
      snapshotCount += 1
      return merge.snapshot(at: WorkFolder.start)
    }
    let earlier = EarlierWork(key: merge.key, work: nil)

    let counted = keeper.restore(earlier) {
      [keeper.workDidChange(), keeper.workDidChange()]
    }

    #expect(counted == [false, false])
    #expect(folder.timer.delays.isEmpty)
    #expect(keeper.lastOperation == nil)
    #expect(snapshotCount == 0)

    #expect(keeper.workDidChange())
    #expect(folder.timer.delays == [MergeWorkKeeper.interval])
    folder.timer.fire()
    await keeper.lastOperation?.value
    #expect(snapshotCount == 1)
    #expect(try await folder.work(of: merge.session.inputs)?.savedAt == WorkFolder.start)
  }

  @Test func workThatCannotBeReadCountsAsNoneAndStays() async throws {
    let merge = try await Merge()
    let folder = WorkFolder()
    try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
    let name = "\(merge.key.rawValue).json"
    try Data("not work".utf8).write(to: folder.url.appending(path: name))

    let earlier = await MergeWorkKeeper.earlierWork(of: merge.session.inputs, in: folder.store)

    #expect(earlier.key == merge.key)
    #expect(earlier.work == nil)
    #expect(try folder.fileNames == [name])
  }
}
