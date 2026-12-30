import AppKit
import FolderCompareTestSupport
import Foundation
import GitSupport
import MergeModel
import PaneKit
import Testing

@testable import FolderCompare
@testable import SeamergeUI

/// Find Next and Find Previous in a window of several files: at the end of the matches of the
/// file in view they go on in the next or the previous file of the list that holds a match, and
/// select its first or its last match; they pass over files without a match and files without
/// text, follow the list as the filter shows it, and go round only after the last file.
///
/// The search through the files runs while the window is told of no other search, file or
/// pattern; the tests hold it at a file to change what the window shows meanwhile.
///
/// The finder keeps its search text on the find pasteboard of the system, which every app
/// shares; each test puts back what it held, whether the test passes or not.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct CollectionSearchTests {
  /// The text the tests search for.
  static let needle = "orderId"

  /// Five files of a commit, three of which hold the needle, one only on its older side; in the
  /// list, the files of each folder stand together.
  static func commit(in folder: URL) throws -> [CollectedFile] {
    let files: [(String, String?, String?)] = [
      ("Sources/Orders/OrderService.swift", "let orderId = 1\n", "let orderId = 2\nlog(orderId)\n"),
      ("Sources/Orders/Discount.swift", "let rate = 1\n", "let rate = 2\n"),
      ("Sources/Payments/Payment.swift", nil, "// Pays an order.\nlet orderId = 7\n"),
      ("Sources/Payments/Refund.swift", "refund()\n", "refund(now)\n"),
      ("Sources/Shipping/Parcel.swift", "ship(orderId)\n", "ship()\n"),
    ]
    return try files.enumerated().map { index, file in
      try SampleCollections.file(
        file.0, old: file.1, new: file.2, number: index + 1, count: files.count, in: folder)
    }
  }

  /// A window of `files`, whose search through the files `hold` carries out, with the find bar
  /// open on the needle and its matches found in the first file.
  private func window(
    of files: [CollectedFile], hold: FileSearchHold, settings: UserSettings = .private()
  ) async throws -> (SessionWindowController, SearchDriver) {
    let controller = try await Windows.controller(
      for: FileCollection(files: files), settings: settings, searchFile: hold.searchFile)
    let driver = SearchDriver(controller)
    #expect(try driver.send(.find))
    try driver.type(Self.needle)
    await driver.waitForMatches { driver.search.matchesAreCurrent && driver.search.matchCount > 0 }
    return (controller, driver)
  }

  /// The path of the file in view.
  private func shownPath(of controller: SessionWindowController) -> String? {
    controller.collectionNavigator?.shownFile?.path
  }

  /// Sends Find Next, or Find Previous if not `forward`, until the window searches its other
  /// files, at most `limit` times, and waits until that search ended and the window shows the
  /// file it found, if any.
  private func findUntilTheFilesAreSearched(
    forward: Bool = true, limit: Int = 10, with driver: SearchDriver
  ) async throws {
    let controller = driver.controller
    for _ in 0..<limit {
      #expect(try driver.send(forward ? .findNext : .findPrevious))
      if let searching = controller.collectionSearch.task {
        await searching.value
        await controller.fileLoad?.value
        return
      }
    }
    Issue.record("Find Next never searched the other files")
  }

  /// Expects the first match of the needle in the file in view selected, or the last if not
  /// `forward`.
  private func expectFirstMatchSelected(
    forward: Bool = true, in controller: SessionWindowController,
    sourceLocation: SourceLocation = #_sourceLocation
  ) throws {
    let search = controller.presentation.search
    let pattern = try #require(search.pattern, sourceLocation: sourceLocation)
    let selection = try #require(Range(search.firstSelectedRange), sourceLocation: sourceLocation)
    let text = search.string as NSString
    #expect(
      text.substring(with: NSRange(selection)) == Self.needle, sourceLocation: sourceLocation)
    #expect(
      search.isSelectionAtEnd(of: pattern, forward: !forward), sourceLocation: sourceLocation)
  }

  @Test func findNextGoesOnInTheNextFileOfTheListThatHoldsAMatch() async throws {
    try await FindPasteboard.preserving {
      let hold = FileSearchHold()
      let (controller, driver) = try await window(
        of: Self.commit(in: try SampleCollections.folder()), hold: hold)
      defer { controller.window?.close() }
      #expect(shownPath(of: controller) == "Sources/Orders/OrderService.swift")

      try await findUntilTheFilesAreSearched(with: driver)

      #expect(shownPath(of: controller) == "Sources/Payments/Payment.swift")
      #expect(
        hold.searchedPaths == ["Sources/Orders/Discount.swift", "Sources/Payments/Payment.swift"])
      try expectFirstMatchSelected(in: controller)
      let navigator = try #require(controller.collectionNavigator)
      #expect(controller.collectionLayout?.fileList.tableView.selectedRow != -1)
      #expect(navigator.shownRow == 2)
      #expect(controller.context.difftool?.filePosition == FilePosition(number: 3, count: 5))
      #expect(driver.search.findBar.isFindBarVisible)
      #expect(try driver.searchField.stringValue == Self.needle)
      // The focus stays in the find bar, which marks the matches of the file anew and tells
      // VoiceOver of them.
      #expect(driver.announcements.contains("Payment.swift"))
      await driver.waitForMatches {
        driver.search.matchesAreCurrent && driver.search.matchCount == 1
      }

      try await findUntilTheFilesAreSearched(with: driver)

      #expect(shownPath(of: controller) == "Sources/Shipping/Parcel.swift")
      try expectFirstMatchSelected(in: controller)
    }
  }

  /// A file that the user wants to see as hex shows no lines in which a match could be selected.
  @Test func findNextPassesOverAFileThatShowsItsBytes() async throws {
    try await FindPasteboard.preserving {
      let hold = FileSearchHold()
      let (controller, driver) = try await window(
        of: Self.commit(in: try SampleCollections.folder()), hold: hold)
      defer { controller.window?.close() }
      controller.showFile(at: 2)
      await controller.fileLoad?.value
      try await controller.choose(.hex)
      controller.showFile(at: 0)
      await controller.fileLoad?.value

      #expect(try driver.send(.find))
      await driver.waitForMatches { driver.search.matchesAreCurrent }
      try await findUntilTheFilesAreSearched(with: driver)

      #expect(shownPath(of: controller) == "Sources/Shipping/Parcel.swift")
      #expect(!hold.searchedPaths.contains("Sources/Payments/Payment.swift"))
    }
  }

  @Test func findNextGoesRoundToTheFirstFileOnlyAfterTheLast() async throws {
    try await FindPasteboard.preserving {
      let hold = FileSearchHold()
      let (controller, driver) = try await window(
        of: Self.commit(in: try SampleCollections.folder()), hold: hold)
      defer { controller.window?.close() }
      controller.showFile(at: 4)
      await controller.fileLoad?.value
      #expect(shownPath(of: controller) == "Sources/Shipping/Parcel.swift")

      try await findUntilTheFilesAreSearched(with: driver)

      #expect(shownPath(of: controller) == "Sources/Orders/OrderService.swift")
      #expect(hold.searchedPaths.last == "Sources/Orders/OrderService.swift")
      try expectFirstMatchSelected(in: controller)
    }
  }

  @Test func findPreviousGoesBackToTheLastMatchOfThePreviousFileThatHoldsOne() async throws {
    try await FindPasteboard.preserving {
      let hold = FileSearchHold()
      let (controller, driver) = try await window(
        of: Self.commit(in: try SampleCollections.folder()), hold: hold)
      defer { controller.window?.close() }

      try await findUntilTheFilesAreSearched(forward: false, with: driver)

      #expect(shownPath(of: controller) == "Sources/Shipping/Parcel.swift")
      try expectFirstMatchSelected(forward: false, in: controller)

      try await findUntilTheFilesAreSearched(forward: false, with: driver)

      #expect(shownPath(of: controller) == "Sources/Payments/Payment.swift")
      #expect(
        hold.searchedPaths.suffix(2) == [
          "Sources/Payments/Refund.swift", "Sources/Payments/Payment.swift",
        ])
      try expectFirstMatchSelected(forward: false, in: controller)
    }
  }

  @Test func filesTheFilterLeavesOutAreNotSearched() async throws {
    try await FindPasteboard.preserving {
      let hold = FileSearchHold()
      let (controller, driver) = try await window(
        of: Self.commit(in: try SampleCollections.folder()), hold: hold)
      defer { controller.window?.close() }
      let fileList = try #require(controller.collectionLayout?.fileList)
      controller.fileList(fileList, didChangeFilter: "Shipping")
      #expect(shownPath(of: controller) == "Sources/Orders/OrderService.swift")
      let pane = try #require(controller.layout.sourcePane(.a)?.documentView)
      controller.window?.makeFirstResponder(pane)

      try await findUntilTheFilesAreSearched(with: driver)

      #expect(hold.searchedPaths == ["Sources/Shipping/Parcel.swift"])
      #expect(shownPath(of: controller) == "Sources/Shipping/Parcel.swift")
      try expectFirstMatchSelected(in: controller)
      #expect(controller.window?.firstResponder === pane)
      #expect(driver.announcements.last == "Parcel.swift, 1 match")
    }
  }

  /// The finder marks matches only while its search field has the focus; with the focus in the
  /// filter of the list, the file that Find Next goes on to shows them all the same.
  @Test func matchesOfTheNextFileAreMarkedWithTheFocusInTheFilter() async throws {
    try await FindPasteboard.preserving {
      let hold = FileSearchHold()
      let (controller, driver) = try await window(
        of: Self.commit(in: try SampleCollections.folder()), hold: hold)
      defer { controller.window?.close() }
      let fileList = try #require(controller.collectionLayout?.fileList)
      controller.window?.makeFirstResponder(fileList.filterField)
      controller.fileList(fileList, didChangeFilter: "Payments")

      try await findUntilTheFilesAreSearched(with: driver)

      #expect(shownPath(of: controller) == "Sources/Payments/Payment.swift")
      while !driver.search.matchesAreCurrent, !Task.isCancelled {
        await Task.yield()
      }
      #expect(driver.search.matches.map(\.range) == [22..<29])
      #expect(driver.search.panesWithMatches.first === controller.layout.sourcePane(.b))
      let editor = controller.window?.firstResponder as? NSText
      #expect(editor?.delegate === fileList.filterField)
      #expect(driver.announcements.last == "Payment.swift, 1 match")
    }
  }

  @Test func identicalUnreadableAndImageFilesArePassedOver() async throws {
    try await FindPasteboard.preserving {
      let folder = try SampleCollections.folder()
      let text = "let orderId = 3\n"
      let same = try SampleCollections.file("b-same.txt", old: text, new: text, in: folder)
      let locked = try SampleCollections.file("c-locked.txt", old: text, new: text, in: folder)
      let images = try SampleImages.folder()
      var picture = try Data(contentsOf: try SampleImages.pair(in: images).old)
      picture.append(Data(Self.needle.utf8))
      let old = images.appending(path: "old-picture.png")
      let new = images.appending(path: "new-picture.png")
      try picture.write(to: old)
      try picture.dropLast().write(to: new)
      let files = [
        try SampleCollections.file("a-first.txt", old: text, new: "let orderId = 4\n", in: folder),
        CollectedFile(
          old: same.old, new: same.new, difftool: DifftoolContext(path: "b-same.txt"),
          change: .identical),
        CollectedFile(
          old: locked.old, new: locked.new, difftool: DifftoolContext(path: "c-locked.txt"),
          change: .unreadable(reason: "Permission denied")),
        CollectedFile(
          old: SessionFile(url: old, label: "d-picture.png"),
          new: SessionFile(url: new, label: "d-picture.png"),
          difftool: DifftoolContext(path: "d-picture.png")),
        try SampleCollections.file("e-last.txt", old: "", new: text, in: folder),
      ]
      let settings = UserSettings.private()
      settings.showsIdenticalFiles = true
      let hold = FileSearchHold()
      let (controller, driver) = try await window(of: files, hold: hold, settings: settings)
      defer { controller.window?.close() }
      let navigator = try #require(controller.collectionNavigator)
      #expect(navigator.listedFiles.map(\.path) == files.map(\.path))
      #expect(shownPath(of: controller) == "a-first.txt")

      try await findUntilTheFilesAreSearched(with: driver)

      #expect(shownPath(of: controller) == "e-last.txt")
      #expect(hold.searchedPaths == ["d-picture.png", "e-last.txt"])
      try expectFirstMatchSelected(in: controller)
    }
  }

  @Test func withoutAMatchInAnotherFileFindNextGoesRoundInTheFileInView() async throws {
    try await FindPasteboard.preserving {
      let folder = try SampleCollections.folder()
      let files = [
        try SampleCollections.file(
          "one.txt", old: "orderId\n", new: "orderId\nx orderId\n", in: folder),
        try SampleCollections.file("two.txt", old: "a\n", new: "b\n", in: folder),
        try SampleCollections.file("three.txt", old: "c\n", new: "d\n", in: folder),
      ]
      let hold = FileSearchHold()
      let (controller, driver) = try await window(of: files, hold: hold)
      defer { controller.window?.close() }

      try await findUntilTheFilesAreSearched(with: driver)

      #expect(shownPath(of: controller) == "one.txt")
      #expect(hold.searchedPaths.sorted() == ["three.txt", "two.txt"])
      try expectFirstMatchSelected(in: controller)
    }
  }

  @Test func windowOfOneFileGoesRoundAsBeforeWithoutSearchingFiles() async throws {
    try await FindPasteboard.preserving {
      let controller = try Windows.controller(
        for: try await SampleDiffs.diff(old: "orderId\n", new: "orderId\nx orderId\n"))
      defer { controller.window?.close() }
      let driver = SearchDriver(controller)
      #expect(try driver.send(.find))
      try driver.type(Self.needle)
      await driver.waitForMatches(count: 3)
      var starts: [Int] = []
      for _ in 0..<4 {
        #expect(try driver.send(.findNext))
        #expect(controller.collectionSearch.task == nil)
        starts.append(driver.search.firstSelectedRange.location)
      }
      #expect(Set(starts.prefix(3)).count == 3)
      #expect(starts[3] == starts[0])
    }
  }

  @Test func returnInTheSearchFieldGoesOnInTheNextFileAtTheEnd() async throws {
    try await FindPasteboard.preserving {
      let hold = FileSearchHold()
      let (controller, driver) = try await window(
        of: Self.commit(in: try SampleCollections.folder()), hold: hold)
      defer { controller.window?.close() }
      let editor = try #require(controller.window?.firstResponder as? NSTextView)

      for _ in 0..<10 where controller.collectionSearch.task == nil {
        editor.setSelectedRange(NSRange(location: 3, length: 0))
        try press("\r", in: controller)
      }
      await controller.collectionSearch.task?.value
      await controller.fileLoad?.value

      #expect(shownPath(of: controller) == "Sources/Payments/Payment.swift")
      try expectFirstMatchSelected(in: controller)
      #expect(controller.window?.firstResponder === editor)
      #expect(editor.selectedRange() == NSRange(location: 3, length: 0))
      await driver.waitForMatches {
        driver.search.matchesAreCurrent && driver.search.matchCount == 1
      }
    }
  }

  /// Begins the search through the files of the window that `driver` drives and returns it once
  /// it is held at its first file.
  private func beginHeldSearch(
    with driver: SearchDriver, hold: FileSearchHold
  ) async throws -> Task<Void, Never> {
    hold.holdNext()
    let controller = driver.controller
    for _ in 0..<10 where controller.collectionSearch.task == nil {
      #expect(try driver.send(.findNext))
    }
    let searching = try #require(controller.collectionSearch.task)
    await hold.untilHeld()
    #expect(hold.isHolding)
    return searching
  }

  @Test func anotherFileWhileTheSearchRunsEndsIt() async throws {
    try await FindPasteboard.preserving {
      let hold = FileSearchHold()
      let (controller, driver) = try await window(
        of: Self.commit(in: try SampleCollections.folder()), hold: hold)
      defer { controller.window?.close() }
      let searching = try await beginHeldSearch(with: driver, hold: hold)

      controller.showFile(at: 3)
      #expect(!controller.collectionSearch.isSearching)
      hold.release()
      await searching.value
      await controller.fileLoad?.value

      #expect(shownPath(of: controller) == "Sources/Payments/Refund.swift")
      #expect(hold.searchedPaths == ["Sources/Orders/Discount.swift"])
    }
  }

  @Test func anotherSearchTextWhileTheSearchRunsEndsIt() async throws {
    try await FindPasteboard.preserving {
      let hold = FileSearchHold()
      let (controller, driver) = try await window(
        of: Self.commit(in: try SampleCollections.folder()), hold: hold)
      defer { controller.window?.close() }
      let searching = try await beginHeldSearch(with: driver, hold: hold)

      try driver.type("rate")
      hold.release()
      await searching.value

      #expect(shownPath(of: controller) == "Sources/Orders/OrderService.swift")
      #expect(hold.searchedPaths == ["Sources/Orders/Discount.swift"])
    }
  }

  @Test func findNextTheSameWayWhileTheSearchRunsGoesOnWithIt() async throws {
    try await FindPasteboard.preserving {
      let hold = FileSearchHold()
      let (controller, driver) = try await window(
        of: Self.commit(in: try SampleCollections.folder()), hold: hold)
      defer { controller.window?.close() }
      let searching = try await beginHeldSearch(with: driver, hold: hold)

      for _ in 0..<3 {
        #expect(try driver.send(.findNext))
        try press("\r", in: controller)
      }
      #expect(controller.collectionSearch.isSearching)
      hold.release()
      await searching.value
      await controller.fileLoad?.value

      #expect(shownPath(of: controller) == "Sources/Payments/Payment.swift")
      #expect(
        hold.searchedPaths == ["Sources/Orders/Discount.swift", "Sources/Payments/Payment.swift"])
      try expectFirstMatchSelected(in: controller)
    }
  }

  @Test func findPreviousWhileTheSearchRunsEndsIt() async throws {
    try await FindPasteboard.preserving {
      let hold = FileSearchHold()
      let (controller, driver) = try await window(
        of: Self.commit(in: try SampleCollections.folder()), hold: hold)
      defer { controller.window?.close() }
      let searching = try await beginHeldSearch(with: driver, hold: hold)

      #expect(try driver.send(.findPrevious))
      #expect(!controller.collectionSearch.isSearching)
      hold.release()
      await searching.value

      #expect(shownPath(of: controller) == "Sources/Orders/OrderService.swift")
      #expect(hold.searchedPaths == ["Sources/Orders/Discount.swift"])
    }
  }

  @Test func findNextWhileTheFoundFileIsReadDoesNothing() async throws {
    try await FindPasteboard.preserving {
      let hold = FileSearchHold()
      let reading = ReadingHold()
      let controller = try await Windows.controller(
        for: FileCollection(files: Self.commit(in: try SampleCollections.folder())),
        readFile: reading.readFile, searchFile: hold.searchFile)
      defer { controller.window?.close() }
      // The window keeps showing the file before while it reads the one found.
      controller.fileWait = 50
      let driver = SearchDriver(controller)
      #expect(try driver.send(.find))
      try driver.type(Self.needle)
      await driver.waitForMatches {
        driver.search.matchesAreCurrent && driver.search.matchCount > 0
      }
      reading.holdNext()
      for _ in 0..<10 where controller.collectionSearch.task == nil {
        #expect(try driver.send(.findNext))
      }
      await controller.collectionSearch.task?.value
      await reading.untilHeld()
      #expect(controller.collectionSearch.waitsToFindMatch)
      #expect(controller.layout.sourcePane(.b)?.documentView.string.contains("log(") == true)

      for _ in 0..<3 {
        #expect(try driver.send(.findNext))
        try press("\r", in: controller)
      }

      #expect(controller.collectionSearch.task == nil)
      #expect(
        hold.searchedPaths == ["Sources/Orders/Discount.swift", "Sources/Payments/Payment.swift"])
      reading.release()
      await controller.fileLoad?.value
      #expect(shownPath(of: controller) == "Sources/Payments/Payment.swift")
      try expectFirstMatchSelected(in: controller)
    }
  }

  @Test func closingTheFindBarWhileTheSearchRunsEndsIt() async throws {
    try await FindPasteboard.preserving {
      let hold = FileSearchHold()
      let (controller, driver) = try await window(
        of: Self.commit(in: try SampleCollections.folder()), hold: hold)
      defer { controller.window?.close() }
      let pane = try #require(controller.layout.sourcePane(.b)?.documentView)
      controller.window?.makeFirstResponder(pane)
      let searching = try await beginHeldSearch(with: driver, hold: hold)

      driver.search.perform(.hideFindInterface)
      hold.release()
      await searching.value

      #expect(!controller.collectionSearch.isSearching)
      #expect(shownPath(of: controller) == "Sources/Orders/OrderService.swift")
      #expect(hold.searchedPaths == ["Sources/Orders/Discount.swift"])
    }
  }

  /// The finder moves the selection as it closes the find bar, which ends the search too; the
  /// bar that closes ends it on its own.
  @Test func findBarThatClosesWhileTheSelectionStaysEndsTheSearch() async throws {
    try await FindPasteboard.preserving {
      let hold = FileSearchHold()
      let (controller, driver) = try await window(
        of: Self.commit(in: try SampleCollections.folder()), hold: hold)
      defer { controller.window?.close() }
      let searching = try await beginHeldSearch(with: driver, hold: hold)
      let selection = driver.search.firstSelectedRange

      driver.search.findBar.isFindBarVisible = false
      #expect(driver.search.firstSelectedRange == selection)
      hold.release()
      await searching.value

      #expect(!controller.collectionSearch.isSearching)
      #expect(shownPath(of: controller) == "Sources/Orders/OrderService.swift")
    }
  }

  @Test func aClickInAPaneWhileTheSearchRunsEndsIt() async throws {
    try await FindPasteboard.preserving {
      let hold = FileSearchHold()
      let (controller, driver) = try await window(
        of: Self.commit(in: try SampleCollections.folder()), hold: hold)
      defer { controller.window?.close() }
      let searching = try await beginHeldSearch(with: driver, hold: hold)

      let pane = try #require(controller.layout.sourcePane(.b)?.documentView)
      controller.window?.makeFirstResponder(pane)
      pane.setSelectedRange(NSRange(location: 2, length: 0))
      hold.release()
      await searching.value

      #expect(!controller.collectionSearch.isSearching)
      #expect(shownPath(of: controller) == "Sources/Orders/OrderService.swift")
    }
  }

  @Test func anotherChangeWhileTheSearchRunsEndsIt() async throws {
    try await FindPasteboard.preserving {
      let folder = try SampleCollections.folder()
      let files = [
        try SampleCollections.file(
          "one.txt", old: "a\nb\nc\nd\ne\nf\ng\n", new: "a\nB\nc\nd\ne\nF orderId\ng\n",
          in: folder),
        try SampleCollections.file("two.txt", old: "x\n", new: "orderId\n", in: folder),
      ]
      let hold = FileSearchHold()
      let (controller, driver) = try await window(of: files, hold: hold)
      defer { controller.window?.close() }
      let searching = try await beginHeldSearch(with: driver, hold: hold)
      let block = controller.presentation.currentBlock

      controller.perform(block == 0 ? .nextChange : .previousChange)
      #expect(controller.presentation.currentBlock != block)
      hold.release()
      await searching.value

      #expect(!controller.collectionSearch.isSearching)
      #expect(shownPath(of: controller) == "one.txt")
    }
  }

  @Test func sheetThatOpensOnTheWindowWhileTheSearchRunsEndsIt() async throws {
    try await FindPasteboard.preserving {
      let hold = FileSearchHold()
      let (controller, driver) = try await window(
        of: Self.commit(in: try SampleCollections.folder()), hold: hold)
      defer { controller.window?.close() }
      let window = try #require(controller.window)
      let searching = try await beginHeldSearch(with: driver, hold: hold)

      let sheet = NSWindow(
        contentRect: CGRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled],
        backing: .buffered, defer: true)
      window.beginSheet(sheet, completionHandler: nil)
      #expect(!controller.collectionSearch.isSearching)
      hold.release()
      await searching.value
      window.endSheet(sheet)

      #expect(shownPath(of: controller) == "Sources/Orders/OrderService.swift")
    }
  }

  @Test(arguments: [
    SessionCommand.toggleLineWrapping, .toggleInvisibles, .showConnectedSides, .ignoreAllWhitespace,
  ])
  func viewSwitchedWhileTheSearchRunsEndsIt(command: SessionCommand) async throws {
    try await FindPasteboard.preserving {
      let hold = FileSearchHold()
      let (controller, driver) = try await window(
        of: Self.commit(in: try SampleCollections.folder()), hold: hold)
      defer { controller.window?.close() }
      let searching = try await beginHeldSearch(with: driver, hold: hold)

      #expect(controller.canPerform(command))
      if let mode = command.comparisonMode {
        var options = controller.comparisonOptions
        options.mode = mode
        await controller.switchComparison(to: options)
        #expect(controller.comparisonOptions.mode == mode)
      } else {
        controller.perform(command)
      }
      hold.release()
      await searching.value

      #expect(!controller.collectionSearch.isSearching)
      #expect(shownPath(of: controller) == "Sources/Orders/OrderService.swift")
    }
  }

  @Test func anotherFilterWhileTheSearchRunsEndsIt() async throws {
    try await FindPasteboard.preserving {
      let hold = FileSearchHold()
      let (controller, driver) = try await window(
        of: Self.commit(in: try SampleCollections.folder()), hold: hold)
      defer { controller.window?.close() }
      let searching = try await beginHeldSearch(with: driver, hold: hold)

      let fileList = try #require(controller.collectionLayout?.fileList)
      controller.fileList(fileList, didChangeFilter: "Payment")
      #expect(!controller.collectionSearch.isSearching)
      hold.release()
      await searching.value

      #expect(shownPath(of: controller) == "Sources/Orders/OrderService.swift")
    }
  }

  @Test func identicalFilesShownWhileTheSearchRunsEndsIt() async throws {
    try await FindPasteboard.preserving {
      let folders = try SampleFolders()
      try folders.fillWithProject()
      let hold = FileSearchHold()
      let controller = try await Windows.controller(
        for: await FileCollection.compared(folders), searchFile: hold.searchFile)
      defer { controller.window?.close() }
      let driver = SearchDriver(controller)
      #expect(try driver.send(.find))
      try driver.type("retries")
      let shown = shownPath(of: controller)
      let searching = try await beginHeldSearch(with: driver, hold: hold)

      let item = NSMenuItem(
        title: "", action: SessionCommand.toggleIdenticalFiles.action, keyEquivalent: "")
      #expect(
        controller.window?.tryToPerform(SessionCommand.toggleIdenticalFiles.action, with: item)
          == true)
      #expect(!controller.collectionSearch.isSearching)
      hold.release()
      await searching.value

      #expect(shownPath(of: controller) == shown)
    }
  }

  @Test func closingTheWindowWhileTheSearchRunsEndsIt() async throws {
    try await FindPasteboard.preserving {
      let hold = FileSearchHold()
      let (controller, driver) = try await window(
        of: Self.commit(in: try SampleCollections.folder()), hold: hold)
      let searching = try await beginHeldSearch(with: driver, hold: hold)

      controller.window?.close()
      #expect(!controller.collectionSearch.isSearching)
      hold.release()
      await searching.value

      #expect(shownPath(of: controller) == "Sources/Orders/OrderService.swift")
      #expect(hold.searchedPaths == ["Sources/Orders/Discount.swift"])
    }
  }

  @Test func searchThatTakesAMomentTellsHowFarItIsAndEscapeEndsIt() async throws {
    try await FindPasteboard.preserving {
      let hold = FileSearchHold()
      let (controller, driver) = try await window(
        of: Self.commit(in: try SampleCollections.folder()), hold: hold)
      defer { controller.window?.close() }
      let search = controller.collectionSearch
      let (changes, sayChanged) = AsyncStream.makeStream(of: Void.self)
      let showStatus = search.progressDidChange
      search.progressDidChange = {
        showStatus()
        sayChanged.yield()
      }
      search.waitForMoment = {}
      let statusLine = try #require(controller.collectionLayout?.fileList.statusLine)
      let searching = try await beginHeldSearch(with: driver, hold: hold)
      for await _ in changes where search.shownProgress != nil {
        break
      }

      #expect(!statusLine.isHidden)
      #expect(statusLine.accessibilityLabel() == "Searching 1 of 4 Files…")

      #expect(driver.announcements.contains("Searching 1 of 4 Files…"))

      try press("\u{1B}", in: controller)
      #expect(driver.announcements.last == "Search stopped")
      #expect(!search.isSearching)
      #expect(search.shownProgress == nil)
      #expect(statusLine.isHidden)
      #expect(driver.search.findBar.isFindBarVisible)
      hold.release()
      await searching.value

      #expect(shownPath(of: controller) == "Sources/Orders/OrderService.swift")
    }
  }
}
