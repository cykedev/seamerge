import Foundation
import MergeModel
import Testing

@testable import SessionStorage

@Suite(.timeLimit(.minutes(1)))
struct MergeWorkStoreTests {
  /// The time the tests take as now.
  static let now = Date(timeIntervalSinceReferenceDate: 812_345_678)

  static let day: TimeInterval = 24 * 60 * 60

  /// Runs `body` with a folder of its own that does not exist yet, which is removed afterwards.
  static func withFolder(_ body: (URL) async throws -> Void) async throws {
    let parent = FileManager.default.temporaryDirectory
      .appending(path: "MergeWorkStoreTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: parent) } }
    try await body(parent.appending(path: "Merges", directoryHint: .isDirectory))
  }

  /// The work of a merge whose A differs by `number`, with its conflict decided, captured at
  /// `savedAt`.
  static func work(_ number: Int, savedAt: Date = now) async throws -> MergeWork {
    let base = SourceFile(bytes: Data("line\n".utf8), label: "base")
    let a = SourceFile(bytes: Data("line \(number) from a\n".utf8), label: "a")
    let b = SourceFile(bytes: Data("line from b\n".utf8), label: "b")
    let session = try await Session.merge(base: base, a: a, b: b)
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
    return try #require(
      MergeWork(
        capturing: document, text: text as String, key: MergeKey(session.inputs),
        format: ResultFormat(resultOf: session), currentBlock: conflict, savedAt: savedAt))
  }

  /// The names of the files in `folder`, sorted.
  static func fileNames(in folder: URL) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
      .sorted()
  }

  /// Writes `text` to the file `name` in `folder`, last written at `date`.
  static func writeFile(
    _ text: String, named name: String, in folder: URL, writtenAt date: Date = now
  ) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data(text.utf8).write(to: folder.appending(path: name))
    try Self.date(name, in: folder, writtenAt: date)
  }

  /// Gives the file `name` in `folder` the time it was last written, `date`.
  static func date(_ name: String, in folder: URL, writtenAt date: Date) throws {
    try FileManager.default.setAttributes(
      [.modificationDate: date],
      ofItemAtPath: folder.appending(path: name).path(percentEncoded: false))
  }

  /// The name of the file of `work` in the current format version.
  static func fileName(of work: MergeWork) -> String {
    "\(work.key.rawValue).json"
  }

  @Test func workOfTheUserIsKeptInApplicationSupport() {
    let path = MergeWorkStore.standardFolder.path(percentEncoded: false)

    #expect(path.hasSuffix("/Library/Application Support/Seamerge/Merges/"))
  }

  @Test func writtenWorkReadsBackUntilItIsRemoved() async throws {
    try await Self.withFolder { folder in
      let store = MergeWorkStore(folder: folder, now: { Self.now })
      let work = try await Self.work(1)

      try await store.write(work)

      #expect(try Self.fileNames(in: folder) == ["\(work.key.rawValue).json"])
      #expect(try await store.read(work.key) == work)
      try await store.remove(work.key)
      #expect(try await store.read(work.key) == nil)
      try await store.remove(work.key)
    }
  }

  @Test func writingReplacesTheEarlierWorkOfTheMerge() async throws {
    try await Self.withFolder { folder in
      let store = MergeWorkStore(folder: folder, now: { Self.now })
      let earlier = try await Self.work(1, savedAt: Self.now - Self.day)
      let later = try await Self.work(1)

      try await store.write(earlier)
      try await store.write(later)

      #expect(try Self.fileNames(in: folder).count == 1)
      #expect(try await store.read(later.key) == later)
    }
  }

  @Test func readingWithoutAFolderFindsNoWork() async throws {
    try await Self.withFolder { folder in
      let store = MergeWorkStore(folder: folder, now: { Self.now })

      let key = try await Self.work(1).key
      #expect(try await store.read(key) == nil)
      await store.removeExpired()
    }
  }

  /// The file that version 1.0.0 wrote for the merge of `"line\n"` as base, `"line 1 from a\n"`
  /// as A and `"line from b\n"` as B, with its conflict taken from A.
  static let workOfVersion1 = #"""
    {"blocks":"91c37fc6e84500d38ee683d59d5daa0b7e908f5b46c6ea7cf759e88fcffcf241",\#
    "byteOrderMark":false,"currentBlock":{"bytes":[[0,5],[0,14],[0,12]],"index":0},\#
    "encoding":"utf8","formatVersion":1,\#
    "key":"46d2c055bc89639930966f3cd641f7f8b2b8fa82ab4832394fb6c336892611e0",\#
    "lineEnding":"lf","mode":"exact","savedAt":812345678,\#
    "segments":[{"bytes":[[0,5],[0,14],[0,12]],"length":14,"sources":["a"],"state":"chosen"}],\#
    "text":"line 1 from a\n"}
    """#

  @Test func workAsVersionOneZeroWroteItIsReadAndRestored() async throws {
    try await Self.withFolder { folder in
      let session = try await Session.merge(
        base: SourceFile(bytes: Data("line\n".utf8), label: "base"),
        a: SourceFile(bytes: Data("line 1 from a\n".utf8), label: "a"),
        b: SourceFile(bytes: Data("line from b\n".utf8), label: "b"))
      let key = MergeKey(session.inputs)
      try Self.writeFile(Self.workOfVersion1, named: "\(key.rawValue).json", in: folder)
      let store = MergeWorkStore(folder: folder, now: { Self.now })

      let work = try #require(try await store.read(key))
      var document = ResultDocument(session: session)
      let restoration = try #require(document.planRestoring(work))
      var text = document.initialText as NSString
      var replacedTexts: [String] = []
      for replacement in restoration.plan.replacements {
        let range = NSRange(
          location: replacement.range.lowerBound, length: replacement.range.count)
        replacedTexts.append(text.substring(with: range))
        text = text.replacingCharacters(in: range, with: replacement.text) as NSString
      }
      document.apply(restoration.plan, replacedTexts: replacedTexts)

      #expect(work.savedAt == Date(timeIntervalSinceReferenceDate: 812_345_678))
      #expect(restoration.restartedBlockCount == 0)
      #expect(restoration.currentBlock == session.blocks.first { $0.kind == .conflict })
      #expect(text as String == "line 1 from a\n")
      #expect(document.canResetAll)
    }
  }

  @Test func unreadableWorkAndWorkOfAnotherVersionAreReportedAndStay() async throws {
    try await Self.withFolder { folder in
      let store = MergeWorkStore(folder: folder, now: { Self.now })
      let damaged = try await Self.work(1)
      let newer = try await Self.work(2)
      let misplaced = try await Self.work(3)
      try Self.writeFile(
        "{\"formatVersion\": 1, \"key\":", named: "\(damaged.key.rawValue).json", in: folder)
      try Self.writeFile(
        "{\"formatVersion\": 2}", named: "\(newer.key.rawValue).json", in: folder)
      let other = try await Self.work(4)
      try await store.write(other)
      try FileManager.default.moveItem(
        at: folder.appending(path: "\(other.key.rawValue).json"),
        to: folder.appending(path: "\(misplaced.key.rawValue).json"))

      await #expect {
        try await store.read(damaged.key)
      } throws: {
        if case .unreadable = $0 as? MergeWorkStoreError { true } else { false }
      }
      await #expect(throws: MergeWorkStoreError.unknownFormatVersion(2)) {
        try await store.read(newer.key)
      }
      await #expect {
        try await store.read(misplaced.key)
      } throws: {
        if case .unreadable = $0 as? MergeWorkStoreError { true } else { false }
      }
      #expect(try Self.fileNames(in: folder).count == 3)
    }
  }

  /// A file larger than any work the app writes is not read, so that it cannot fill the memory;
  /// the file of the test holds no data, only its length.
  @Test func workFileLargerThanAnyWorkIsReportedUnreadAndStays() async throws {
    try await Self.withFolder { folder in
      let store = MergeWorkStore(folder: folder, now: { Self.now })
      let work = try await Self.work(1)
      try await store.write(work)
      let url = folder.appending(path: Self.fileName(of: work))
      let handle = try FileHandle(forWritingTo: url)
      try handle.truncate(atOffset: UInt64(MergeWorkStore.largestFileSize) + 1)
      try handle.close()

      await #expect(throws: MergeWorkStoreError.unreadable(reason: "The file is larger than 4 GB."))
      {
        try await store.read(work.key)
      }
      #expect(try Self.fileNames(in: folder) == [Self.fileName(of: work)])
    }
  }

  @Test func workWrittenMoreThanThirtyDaysAgoIsRemovedAndOtherFilesStay() async throws {
    try await Self.withFolder { folder in
      let store = MergeWorkStore(folder: folder, now: { Self.now })
      var works: [MergeWork] = []
      for (number, age) in [31, 29, 1].enumerated() {
        let work = try await Self.work(number)
        try await store.write(work)
        try Self.date(
          Self.fileName(of: work), in: folder, writtenAt: Self.now - Double(age) * Self.day)
        works.append(work)
      }
      let laterVersion = try await Self.work(10).key.rawValue + ".2.json"
      let old = Self.now - 60 * Self.day
      try Self.writeFile("{\"formatVersion\": 2}", named: laterVersion, in: folder, writtenAt: old)
      try Self.writeFile("notes", named: "notes.txt", in: folder, writtenAt: old)
      try Self.writeFile("{}", named: "draft.json", in: folder, writtenAt: old)

      await store.removeExpired()

      #expect(try await store.read(works[0].key) == nil)
      #expect(try await store.read(works[1].key) == works[1])
      #expect(try await store.read(works[2].key) == works[2])
      #expect(
        try Self.fileNames(in: folder)
          == [
            Self.fileName(of: works[1]), Self.fileName(of: works[2]), laterVersion, "notes.txt",
            "draft.json",
          ].sorted())
    }
  }

  @Test func onlyTheNewestHundredOfThisVersionAreKeptAndOtherFilesDoNotCount() async throws {
    try await Self.withFolder { folder in
      let store = MergeWorkStore(folder: folder, now: { Self.now })
      var others: [String] = []
      for number in 1_000..<1_003 {
        // Work of a later format version, newer than any work of this one, as after a downgrade.
        let name = try await Self.work(number).key.rawValue + ".2.json"
        try Self.writeFile("{\"formatVersion\":2}", named: name, in: folder)
        others.append(name)
      }
      var works: [MergeWork] = []
      for number in 0..<(MergeWorkStore.capacity + 3) {
        let work = try await Self.work(number)
        works.append(work)
        try await store.write(work)
        try Self.date(
          Self.fileName(of: work), in: folder, writtenAt: Self.now - Double(200 - number) * 60)
      }

      let names = Set(try Self.fileNames(in: folder))

      #expect(names.count == MergeWorkStore.capacity + others.count)
      #expect(names.isSuperset(of: others))
      for (index, work) in works.enumerated() {
        #expect(names.contains(Self.fileName(of: work)) == (index >= 3), "work \(index)")
      }
    }
  }

  @Test func ageCountsFromTheLastWriteOfTheFileNotFromTheCapture() async throws {
    try await Self.withFolder { folder in
      let store = MergeWorkStore(folder: folder, now: { Self.now })
      let capturedLongAgo = try await Self.work(1, savedAt: Self.now - 60 * Self.day)
      let writtenLongAgo = try await Self.work(2)
      try await store.write(writtenLongAgo)
      try Self.date(
        Self.fileName(of: writtenLongAgo), in: folder, writtenAt: Self.now - 31 * Self.day)

      try await store.write(capturedLongAgo)

      #expect(try Self.fileNames(in: folder) == [Self.fileName(of: capturedLongAgo)])
    }
  }

  @Test func workWithLargeFieldsBeforeItsSegmentsIsReadAndExpires() async throws {
    try await Self.withFolder { folder in
      let store = MergeWorkStore(folder: folder, now: { Self.now })
      let work = try await Self.work(1)
      try await store.write(work)
      let url = folder.appending(path: Self.fileName(of: work))
      let written = try Data(contentsOf: url)
      // A field that no version reads, far longer than the fields that the sorted keys put
      // before the segments.
      let padding = Data(#"{"padding":"\#(String(repeating: "x", count: 100_000))","#.utf8)
      try (padding + written.dropFirst()).write(to: url)
      try #require(
        try #require(Data(contentsOf: url).firstRange(of: Data(#","segments":"#.utf8)))
          .lowerBound > 100_000)

      #expect(try await store.read(work.key) == work)
      try Self.date(Self.fileName(of: work), in: folder, writtenAt: Self.now - 31 * Self.day)
      await store.removeExpired()
      #expect(try Self.fileNames(in: folder).isEmpty)
    }
  }

  @Test func folderThatCannotBeWrittenReportsAnError() async throws {
    try await Self.withFolder { folder in
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let path = folder.path(percentEncoded: false)
      try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: path)
      defer {
        #expect(throws: Never.self) {
          try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path)
        }
      }
      let store = MergeWorkStore(folder: folder, now: { Self.now })

      let work = try await Self.work(1)
      await #expect {
        try await store.write(work)
      } throws: {
        if case .writingFailed = $0 as? MergeWorkStoreError { true } else { false }
      }
      #expect(try Self.fileNames(in: folder).isEmpty)
    }
  }
}
