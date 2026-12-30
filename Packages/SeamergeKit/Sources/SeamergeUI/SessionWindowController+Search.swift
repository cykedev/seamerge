import AppKit
import FolderCompare
import PaneKit

/// The search of the window: one find bar below the panes for all of them, which Find… opens
/// over every pane in view and Find and Replace… over the result alone, the only text that can
/// be replaced in.
extension SessionWindowController {
  /// Opens the find bar, without the field for replacing, and searches all panes in view.
  ///
  /// The finder opens the bar as it closed it last, with the field for replacing if it was
  /// replacing then; Find takes the field away again, and with it the limit to the result. The
  /// finder searches all panes as soon as the user types; it does not search again on its own.
  @objc func find(_ sender: Any?) {
    guard canPerform(.find) else { return }
    let search = presentation.search
    search.scope = .allPanes
    if search.showsReplaceField {
      search.perform(.hideReplaceInterface)
    }
    search.perform(.showFindInterface)
    if search.showsReplaceField {
      search.perform(.hideReplaceInterface)
    }
  }

  /// Opens the find bar with the field for replacing and limits the search to the result.
  @objc func findAndReplace(_ sender: Any?) {
    guard canPerform(.findAndReplace), let resultPane = layout.resultPane else { return }
    let search = presentation.search
    search.scope = .pane(resultPane)
    search.perform(.showReplaceInterface)
  }

  /// Replaces every match in the result as one step of undo, while the find bar replaces there.
  @objc func replaceAll(_ sender: Any?) {
    guard canPerform(.replaceAll) else { return }
    presentation.search.perform(.replaceAll)
  }

  /// Selects the next match, in the order the panes read; from a pane, the focus goes along to
  /// the pane of the match.
  ///
  /// In a window of several files, the last match of the file in view is followed by the first
  /// of the next file of the list that holds one.
  @objc func findNext(_ sender: Any?) {
    guard canPerform(.findNext) else { return }
    find(forward: true)
  }

  /// Selects the previous match; from a pane, the focus goes along to the pane of the match.
  ///
  /// In a window of several files, the first match of the file in view is preceded by the last
  /// of the previous file of the list that holds one.
  @objc func findPrevious(_ sender: Any?) {
    guard canPerform(.findPrevious) else { return }
    find(forward: false)
  }

  /// Takes the selection of the pane with the focus as the text to search for.
  @objc func useSelectionForFind(_ sender: Any?) {
    guard canPerform(.useSelectionForFind) else { return }
    presentation.search.perform(.setSearchString)
  }
}

/// The search through the files of a window of several files, which Find Next and Find Previous
/// go on with at the end of the file in view.
///
/// At the last match of the file in view, or past it, Find Next searches the files of the list
/// after it, in the order of the list, and shows the first that holds a match, with its first
/// match selected; after the last file of the list it goes on with the first. Find Previous goes
/// the other way and selects the last match. Should no other file hold a match, Find Next and
/// Find Previous go round in the file in view, as in a window of one file. The files are searched
/// as they are reached, the text of each side as the panes show it, with the options of the find
/// bar; files without text are passed over.
///
/// A jump that the user no longer expects is worse than one missed: a search ends once the window
/// no longer stands where it began, and Find Next does nothing while the window is about to show
/// the file a search found.
extension SessionWindowController {
  /// Selects the next match, or the previous one if not `forward`, in the file in view, or once
  /// it has none beyond the selection, in another file of the list.
  ///
  /// A search through the files under way ends first, unless it goes the same way from the same
  /// place, which it then goes on with, as when the key repeats. While the window is about to show
  /// the file that a search found, nothing happens.
  func find(forward: Bool) {
    guard !collectionSearch.waitsToFindMatch else { return }
    let search = presentation.search
    let start = search.pattern.map { searchStart(of: $0, forward: forward) }
    if let start, collectionSearch.start == start {
      return
    }
    collectionSearch.cancel()
    guard let collectionNavigator, let start,
      search.isSelectionAtEnd(of: start.pattern, forward: forward)
    else {
      search.perform(forward ? .nextMatch : .previousMatch)
      return
    }
    let files = collectionNavigator.filesToSearch(forward: forward)
    guard !files.isEmpty else {
      search.perform(forward ? .nextMatch : .previousMatch)
      return
    }
    _ = collectionSearch.begin(from: start, count: files.count) { [weak self] number in
      await self?.search(files, from: start, as: number)
    }
  }

  /// Where a search for `pattern` that goes forward, or backward if not `forward`, begins now.
  private func searchStart(of pattern: SearchPattern, forward: Bool) -> CollectionSearch.Start {
    let search = presentation.search
    return CollectionSearch.Start(
      pattern: pattern, isForward: forward, selection: search.firstSelectedRange,
      currentBlock: presentation.currentBlock, showsFindBar: search.findBar.isFindBarVisible,
      paneSetup: presentation.setup, wrapsLines: presentation.wrapsLines,
      showsInvisibles: presentation.allPanes.contains(where: \.showsInvisibles),
      comparisonOptions: comparisonOptions)
  }

  /// Ends the search through the files under way, as Escape does, and tells VoiceOver; tells
  /// whether one was under way.
  func stopSearchingFiles() -> Bool {
    guard collectionSearch.isSearching else { return false }
    collectionSearch.cancel()
    presentation.announce(
      String(
        localized: "Search stopped", bundle: .module,
        comment:
          "VoiceOver: Escape stopped Find Next while it searched the other files of the list."
      ))
    return true
  }

  /// Searches `files` one after the other as the search with `number` from `start`, and shows the
  /// first that holds a match; or, should none, goes round in the file in view.
  ///
  /// The search ends once another one begins, the window shows another file or closes, or the
  /// window no longer stands where the search began: the pattern changed, as when the user types
  /// in the find bar, the find bar closed, the selection or the current change moved.
  private func search(
    _ files: [CollectedFile], from start: CollectionSearch.Start, as number: Int
  ) async {
    let (pattern, forward) = (start.pattern, start.isForward)
    // A search that ends because the window no longer stands where it began ends here.
    defer { collectionSearch.end(number) }
    let isCurrent = { [weak self] in
      guard let self, collectionSearch.isCurrent(number),
        let pattern = presentation.search.pattern
      else { return false }
      return searchStart(of: pattern, forward: forward) == start
    }
    for (offset, file) in files.enumerated() {
      guard isCurrent() else { return }
      collectionSearch.searches(file: offset + 1, in: number)
      // The search does not reach the bytes that the window would show of the file.
      guard chosenViews[file.path] != .hex,
        let searched = collectionNavigator?.searchedFile(file)
      else { continue }
      guard await searchFile(pattern, searched) else { continue }
      guard isCurrent(), let index = collection?.files.firstIndex(where: { $0.path == file.path })
      else { return }
      collectionSearch.end(number)
      showFile(at: index)
      collectionSearch.findMatch(of: pattern, forward: forward, inFileAt: file.path)
      return
    }
    guard isCurrent() else { return }
    collectionSearch.end(number)
    presentation.search.perform(forward ? .nextMatch : .previousMatch)
  }

  /// Selects the first or the last match in `file`, the file in view now, if a search through the
  /// files found it there, and tells VoiceOver the file and its number of matches; tells whether
  /// it did.
  func findMatchOfTheSearch(in file: CollectedFile) -> Bool {
    guard let match = collectionSearch.takeMatchToFind(inFileAt: file.path),
      case .ready = phase, presentation.search.pattern == match.pattern
    else { return false }
    let search = presentation.search
    search.findFirstMatch(forward: match.forward)
    let fileName = (file.path as NSString).lastPathComponent
    // Searching again, the find bar tells VoiceOver of the matches in the panes.
    presentation.announce(
      search.findMatchesAgain()
        ? fileName
        : Self.foundAnnouncement(
          fileName: fileName, matchCount: match.pattern.matchCount(in: search.string)))
    return true
  }

  /// Goes on to another file of the list with Return in the search field of the find bar, as
  /// Find Next does, or with Shift-Return as Find Previous does; tells whether it did.
  ///
  /// It does so once the selection is at the end of the matches of the file in view, and while a
  /// search through the files runs or its file is about to show; before, the search field takes
  /// the key, and the finder goes on in the file in view.
  ///
  /// The arrows of the find bar go to the finder alone, and go round in the file in view.
  func goOnFromTheSearchField(with key: String, modifiers: NSEvent.ModifierFlags) -> Bool {
    guard key == "\r", modifiers.isSubset(of: .shift), let collectionNavigator,
      let editor = window?.firstResponder as? NSTextView, !editor.hasMarkedText(),
      let field = editor.delegate as? NSSearchField,
      field.isDescendant(of: presentation.search.findBar)
    else { return false }
    let forward = modifiers.isEmpty
    if collectionSearch.waitsToFindMatch || collectionSearch.isSearching {
      find(forward: forward)
      return true
    }
    guard canPerform(.findNext) else { return false }
    let search = presentation.search
    guard let pattern = search.pattern, search.isSelectionAtEnd(of: pattern, forward: forward),
      !collectionNavigator.filesToSearch(forward: forward).isEmpty
    else { return false }
    find(forward: forward)
    return true
  }

  /// What VoiceOver says once Find Next or Find Previous has gone on to the file `fileName`,
  /// which holds `matchCount` matches.
  static func foundAnnouncement(fileName: String, matchCount: Int) -> String {
    String(
      localized: "\(fileName), \(matchCount) matches", bundle: .module,
      comment:
        "VoiceOver: Find Next went on to another file of the list, with how many matches it holds, such as OrderService.swift, 3 matches."
    )
  }
}
