import Foundation
import System
import Testing

@testable import ByteCompare

/// Files that are read while other programs work with them.
@Suite(.timeLimit(.minutes(1)))
final class ByteSourceTests {
  private let folder = FileManager.default.temporaryDirectory.appending(
    path: "ByteSourceTests-\(UUID().uuidString)", directoryHint: .isDirectory)

  init() throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }

  deinit {
    #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) }
  }

  @Test func filesCompareAsTheirBytesDo() async throws {
    let old = try ByteSource(contentsOf: file("old", Data(repeating: 1, count: 300_000)))
    let new = ByteSource(Data(repeating: 1, count: 300_000) + [2])

    #expect(old.count == 300_000)
    #expect(
      try await ByteComparison.compare(old, new).changes
        == [ByteChange(old: 300_000..<300_000, new: 300_000..<300_001)])
  }

  /// The bytes of a slice do not begin at offset zero.
  @Test func sliceOfDataIsReadFromItsStart() async throws {
    let data = Data(0..<200)
    let comparison = try await ByteComparison.compare(
      ByteSource(data[50..<150]), ByteSource(Data(50..<150)))

    #expect(comparison.changes.isEmpty && comparison.oldCount == 100)
  }

  /// What another app does to a file of 100,000 bytes.
  enum Change: CaseIterable {
    case cutShort
    case oneByteWritten
    case grown
  }

  @Test(arguments: Change.allCases, [true, false])
  func fileThatChangesMeanwhileThrows(change: Change, isOld: Bool) async throws {
    let bytes = Data(repeating: 1, count: 100_000)
    let url = try file("changing", bytes)
    let source = try ByteSource(contentsOf: url)
    let other = ByteSource(bytes)
    let handle = try FileHandle(forWritingTo: url)
    switch change {
    case .cutShort: try handle.truncate(atOffset: 50_000)
    case .oneByteWritten: try handle.write(contentsOf: Data([9]))
    case .grown: try handle.write(contentsOf: Data(repeating: 9, count: 100_100))
    }
    try handle.close()

    await #expect(throws: ByteCompareError.changedWhileReading) {
      try await ByteComparison.compare(isOld ? source : other, isOld ? other : source)
    }
  }

  /// Most apps save a file by putting a new one in its place.
  @Test func fileReplacedMeanwhileIsComparedAsItWas() async throws {
    let url = try file("old", Data([1, 2, 3]))
    let old = try ByteSource(contentsOf: url)
    try Data([4]).write(to: url, options: .atomic)

    #expect(try await ByteComparison.compare(old, ByteSource(Data([1, 2, 3]))).changes.isEmpty)
  }

  @Test func whatIsNoReadableFileSaysSo() throws {
    #expect(throws: ByteCompareError.cannotOpen(.noSuchFileOrDirectory)) {
      try ByteSource(contentsOf: folder.appending(path: "missing"))
    }
    #expect(throws: ByteCompareError.notARegularFile) { try ByteSource(contentsOf: folder) }
    let pipe = folder.appending(path: "pipe")
    #expect(mkfifo(pipe.path(percentEncoded: false), 0o600) == 0)
    #expect(throws: ByteCompareError.notARegularFile) { try ByteSource(contentsOf: pipe) }
  }

  private func file(_ name: String, _ bytes: Data) throws -> URL {
    let url = folder.appending(path: name)
    try bytes.write(to: url)
    return url
  }
}
