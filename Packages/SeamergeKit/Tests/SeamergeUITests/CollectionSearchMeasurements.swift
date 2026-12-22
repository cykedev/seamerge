import AppKit
import Darwin
import FolderCompareTestSupport
import Foundation
import PaneKit
import Testing

@testable import FolderCompare
@testable import SeamergeUI

/// Measures the processor time of the process for Find Next through the files of a commit of 40
/// files of 20 lines each, as `Scripts/make-test-repo.sh … diff-many` makes, from the end of the
/// first file, which alone holds the text, through all the others and round to its first match;
/// and counts the files searched.
///
/// The measurement runs only on demand, never in the check of the repository: with the
/// environment variable `SEAMERGE_MEASURE_COLLECTION_SEARCH` set. It takes the least time of
/// five runs. The values go to the standard output.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(5)))
struct CollectionSearchMeasurements {
  nonisolated static var isChosen: Bool {
    ProcessInfo.processInfo.environment["SEAMERGE_MEASURE_COLLECTION_SEARCH"] != nil
  }

  /// The files of the commit, numbered as Git numbers them: 36 changed in one line, two deleted
  /// and two added, in ten folders; the first alone holds the text searched for.
  static func commit(in folder: URL) throws -> [CollectedFile] {
    let lines = (1...20).map { "line \($0)" }
    func text(_ lines: [String]) -> String { lines.joined(separator: "\n") + "\n" }
    var sides: [(path: String, old: String?, new: String?)] = []
    for number in 1...38 {
      var new = lines
      new[number % 20] = "changed"
      sides.append(
        (
          "module\(number % 10)/file\(number).txt", text(lines),
          number > 36 ? nil : text(new)
        ))
    }
    sides.append(("module1/added1.txt", nil, text(Array(lines.prefix(5)))))
    sides.append(("module2/added2.txt", nil, text(Array(lines.prefix(5)))))
    sides[0].new = sides[0].new.map { $0 + "orderId\n" }
    return try sides.enumerated().map { index, side in
      try SampleCollections.file(
        side.path, old: side.old, new: side.new, number: index + 1, count: sides.count,
        in: folder)
    }
  }

  @Test(.enabled(if: isChosen))
  func measureFindNextThroughTheFilesOfACommit() async throws {
    try await FindPasteboard.preserving {
      let files = try Self.commit(in: try SampleCollections.folder())
      var times: [Duration] = []
      var searchedCount = 0
      for _ in 0..<5 {
        let hold = FileSearchHold()
        let controller = try await Windows.controller(
          for: FileCollection(files: files), searchFile: hold.searchFile)
        defer { controller.window?.close() }
        let driver = SearchDriver(controller)
        #expect(try driver.send(.find))
        try driver.type("orderId")
        await driver.waitForMatches {
          driver.search.matchesAreCurrent && driver.search.matchCount > 0
        }
        let first = controller.collectionNavigator?.shownFile?.path
        let start = Self.processTime
        for _ in 0..<5 where controller.collectionSearch.task == nil {
          #expect(try driver.send(.findNext))
        }
        await controller.collectionSearch.task?.value
        await controller.fileLoad?.value
        times.append(Self.processTime - start)
        searchedCount = hold.searchedPaths.count
        #expect(controller.collectionNavigator?.shownFile?.path == first)
      }
      #expect(searchedCount == files.count - 1)
      let least = try #require(times.min())
      print("MEASURE collection-search files-searched \(searchedCount)")
      print("MEASURE collection-search process-cpu-ms \(Double(least / .microseconds(1)) / 1_000)")
    }
  }

  /// The processor time the process has used so far, in user and system mode.
  private static var processTime: Duration {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    let user = Duration.seconds(usage.ru_utime.tv_sec) + .microseconds(usage.ru_utime.tv_usec)
    let system = Duration.seconds(usage.ru_stime.tv_sec) + .microseconds(usage.ru_stime.tv_usec)
    return user + system
  }
}
