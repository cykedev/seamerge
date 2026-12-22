import AppKit
import FolderCompareTestSupport
import PaneKit
import Testing

@testable import FolderCompare
@testable import SeamergeUI

/// Pictures of Find Next through the files of a commit for review: the find bar open in the file
/// that Find Next went on to, with its matches marked and that file chosen in the list, in every
/// look and in the smallest window, and the line below the list while the search takes a while.
///
/// The finder keeps its search text on the find pasteboard of the system, which every app
/// shares; each test puts back what it held, whether the test passes or not.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct CollectionSearchPicturesTests {
  @Test(arguments: Look.all)
  func matchInTheNextFileIsPicturedInEveryLook(look: Look) async throws {
    try await FindPasteboard.preserving {
      try await picture(
        look: look, options: DisplayOptions(increasesContrast: look.increasesContrast),
        named: "collection-search-next-file-\(look.name)"
      ) { controller, driver, _ in
        try await goOnInTheNextFile(with: driver)
        #expect(controller.collectionNavigator?.shownFile?.path == "Sources/Payments/Payment.swift")
      }
    }
  }

  @Test func matchInTheNextFileIsPicturedWithoutColorAndWithReducedTransparency() async throws {
    try await FindPasteboard.preserving {
      try await picture(
        look: .dark,
        options: DisplayOptions(differentiatesWithoutColor: true, reducesTransparency: true),
        named: "collection-search-without-color-reduced-transparency-dark"
      ) { _, driver, _ in
        try await goOnInTheNextFile(with: driver)
      }
    }
  }

  @Test(arguments: [Look.light, .dark])
  func matchInTheNextFileIsPicturedInTheSmallestWindow(look: Look) async throws {
    try await FindPasteboard.preserving {
      try await picture(
        look: look, size: nil, named: "collection-search-smallest-\(look.name)"
      ) { _, driver, _ in
        try await goOnInTheNextFile(with: driver)
      }
    }
  }

  @Test(arguments: [Look.light, .dark])
  func searchThatTakesAWhileIsPictured(look: Look) async throws {
    try await FindPasteboard.preserving {
      let hold = FileSearchHold()
      var searching: Task<Void, Never>?
      try await picture(
        look: look, named: "collection-search-progress-\(look.name)", hold: hold
      ) { controller, driver, hold in
        let search = controller.collectionSearch
        let (changes, sayChanged) = AsyncStream.makeStream(of: Void.self)
        let showStatus = search.progressDidChange
        search.progressDidChange = {
          showStatus()
          sayChanged.yield()
        }
        search.waitForMoment = {}
        hold.holdNext()
        for _ in 0..<10 where search.task == nil {
          let sent = try driver.send(.findNext)
          #expect(sent)
        }
        searching = search.task
        await hold.untilHeld()
        for await _ in changes where search.shownProgress != nil {
          break
        }
        #expect(search.shownProgress == CollectionSearch.Progress(file: 1, count: 4))
      }
      // Closing the window ended the search; the search held goes on to its end.
      hold.release()
      await searching?.value
    }
  }

  /// Sends Find Next until the window goes on in the next file of the list that holds a match,
  /// and waits until it shows the file with its match selected.
  private func goOnInTheNextFile(with driver: SearchDriver) async throws {
    let controller = driver.controller
    for _ in 0..<10 {
      #expect(try driver.send(.findNext))
      if let searching = controller.collectionSearch.task {
        await searching.value
        await controller.fileLoad?.value
        // The find bar, which holds the focus, marks the matches of the file anew.
        await driver.waitForMatches {
          driver.search.matchesAreCurrent && driver.search.matchCount > 0
        }
        return
      }
    }
    Issue.record("Find Next never searched the other files")
  }

  /// Draws the window of the commit of ``CollectionSearchTests`` at `size`, or at its least size
  /// for `nil`, which searches its files with `hold`, with the find bar open on the needle,
  /// after `prepare`; then closes the window.
  private func picture(
    look: Look, options: DisplayOptions = DisplayOptions(),
    size: CGSize? = WindowMetrics.defaultContentSize, named name: String,
    hold: FileSearchHold = FileSearchHold(),
    prepare:
      @MainActor (SessionWindowController, SearchDriver, FileSearchHold) async throws ->
      Void
  ) async throws {
    let controller = try await Windows.controller(
      for: FileCollection(
        files: try CollectionSearchTests.commit(in: try SampleCollections.folder())),
      options: options, searchFile: hold.searchFile)
    let window = try #require(controller.window)
    defer { window.close() }
    Rendering.prepare(window, size: size ?? window.contentMinSize, appearance: look.appearance)
    controller.layout.placeDividers()
    controller.stateDidChange()
    let driver = SearchDriver(controller)
    #expect(try driver.send(.find))
    try driver.type(CollectionSearchTests.needle)
    await driver.waitForMatches { driver.search.matchesAreCurrent && driver.search.matchCount > 0 }
    try await prepare(controller, driver, hold)
    window.contentView?.layoutSubtreeIfNeeded()
    try Rendering.write(Rendering.bitmap(of: window), named: name)
  }
}
