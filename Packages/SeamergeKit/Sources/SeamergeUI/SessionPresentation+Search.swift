import AppKit
import MergeModel
import PaneKit

/// The search over the panes of the window: which rows it goes through in which order, and the
/// strokes of its matches in the overview bars.
extension SessionPresentation {
  /// The panes that the search goes through, in reading order: in a merge A, the base and B,
  /// then the result; in a comparison the left pane, then the right one, or the single column
  /// alone while it shows.
  ///
  /// A hidden base is left out, and a maximized result is searched alone.
  var searchedPanes: [PaneView] {
    if columnLayout != nil, let columnPane = layout.columnPane {
      return [columnPane]
    }
    let sources =
      layout.maximizesResult
      ? [] : layout.sourcePanes.filter { $0.role != .base || layout.showsBase }.map(\.pane)
    return sources + [layout.resultPane].compactMap(\.self)
  }

  /// The rows that the search goes through, in the order of Find Next: block by block, each
  /// stretch of unchanged rows before a changed block counting as a block of its own, and within
  /// each the panes in reading order.
  ///
  /// The changed blocks have the same numbers in every pane; the rows of each pane between them
  /// are its unchanged rows. Should a pane give a block rows before those of the block ahead of
  /// it, the search goes through each row once, where it comes first.
  var searchSections: [PaneSearch.Section] {
    let panes = searchedPanes
    let blockCount = panes.map(\.content.blocks.count).min() ?? 0
    var starts = panes.map { _ in 0 }
    var sections: [PaneSearch.Section] = []
    for block in 0...blockCount {
      for stretch in [Stretch.before(block), .of(block)] {
        for (index, pane) in panes.enumerated() {
          let rows = stretch.rows(in: pane, from: starts[index], blockCount: blockCount)
          starts[index] = rows.upperBound
          if !rows.isEmpty {
            sections.append(PaneSearch.Section(pane: pane, rows: rows))
          }
        }
      }
    }
    return sections
  }

  /// Gives the search the sections of what the panes show now, unless it has them already.
  func updateSearchSections() {
    let sections = searchSections
    let isSame =
      sections.count == search.sections.count
      && zip(sections, search.sections).allSatisfy { $0.pane === $1.pane && $0.rows == $1.rows }
    guard !isSame else { return }
    search.sections = sections
  }

  /// Marks the rows of the matches of the search in the overview bars: those of the panes side
  /// by side on the rows of the grid in their bar, those of the result and of the single column
  /// each in its own.
  func showSearchMatches() {
    var sourceRows: [IndexSet] = []
    var resultRows = IndexSet()
    var columnRows = IndexSet()
    for pane in search.panesWithMatches {
      let rows = search.matchRows(in: pane)
      if pane === layout.resultPane {
        resultRows = rows
      } else if pane === layout.columnPane {
        columnRows = rows
      } else if alignsLines {
        // The panes side by side stand on the grid.
        sourceRows.append(rows)
      } else {
        var gridRows = IndexSet()
        for row in rows {
          gridRows.insert(gridRow(ofRow: row, in: pane))
        }
        sourceRows.append(gridRows)
      }
    }
    sourcesOverviewBar.matchRows = Self.union(of: sourceRows)
    resultOverviewBar?.matchRows = resultRows
    columnOverviewBar?.matchRows = columnRows
  }

  /// The union of `sets`, made by walking them side by side in order, so that each range goes
  /// in at the end: the rows of panes side by side interleave, and putting the rows of one pane
  /// into those of another moves all ranges after each one put in.
  static func union(of sets: [IndexSet]) -> IndexSet {
    var iterators = sets.map { $0.rangeView.makeIterator() }
    var heads = iterators.indices.map { iterators[$0].next() }
    var union = IndexSet()
    var run: Range<Int>?
    while true {
      var next: (index: Int, range: Range<Int>)?
      for (index, head) in heads.enumerated() {
        guard let head else { continue }
        if next.map({ head.lowerBound < $0.range.lowerBound }) ?? true {
          next = (index, head)
        }
      }
      guard let next else { break }
      heads[next.index] = iterators[next.index].next()
      if let last = run, next.range.lowerBound <= last.upperBound {
        run = last.lowerBound..<max(last.upperBound, next.range.upperBound)
      } else {
        if let last = run {
          union.insert(integersIn: last)
        }
        run = next.range
      }
    }
    if let last = run {
      union.insert(integersIn: last)
    }
    return union
  }

  /// The changed block that the match of the search lies in, if any.
  func block(of match: PaneSearch.Match) -> Int? {
    match.pane.content.blocks.firstIndex { $0.rows.contains(match.row) }
  }
}

extension SessionPresentation: PaneSearchDelegate {
  /// Makes the block of the match current, if it lies in a changed block; the pane of the match
  /// has scrolled to it, the coupled panes along with it, and a collapsed run around it has
  /// expanded.
  func paneSearch(_ search: PaneSearch, didReveal match: PaneSearch.Match) {
    guard let block = block(of: match) else { return }
    setCurrentBlock(block)
  }

  /// Marks the matches in the overview bars at once and tells VoiceOver how many there are once
  /// they stay as they are, while the user works in the find bar; matches that go because the
  /// text changed are no result of a search, and nothing is said of them.
  func paneSearchDidChangeMatches(_ search: PaneSearch) {
    showSearchMatches()
    guard search.matchesAreCurrent, let responder = layout.view.window?.firstResponder,
      let view = (responder as? NSText)?.delegate as? NSView ?? responder as? NSView,
      view.isDescendant(of: search.findBar)
    else {
      searchAnnouncer.cancel()
      return
    }
    let (matchCount, paneCount) = (search.matchCount, search.panesWithMatches.count)
    searchAnnouncer.say { [weak search] in
      // The finder may take longer than the quiet time to its first match; the search tells of
      // it then.
      if matchCount == 0, await search?.findsNothing() != true { return nil }
      return Self.matchesAnnouncement(matchCount: matchCount, paneCount: paneCount)
    }
  }

  /// Hides the find bar, as the window shows images or bytes, which it does not search.
  func hideFindBar() {
    guard search.findBar.isFindBarVisible else { return }
    search.perform(.hideFindInterface)
  }

  /// Ends the search for good as the window closes, without saying what still waits.
  func closeSearch() {
    searchAnnouncer.cancel()
    search.close()
  }

  /// Holds the result back until the last match is replaced, and tells the delegate, which
  /// keeps the steps of undo.
  func paneSearchWillReplace(_ search: PaneSearch) {
    beginReplacing()
    delegate?.presentationWillReplaceMatches(self)
  }

  /// Shows the result, and tells the delegate, which keeps the steps of undo.
  func paneSearch(_ search: PaneSearch, didReplaceAll replacesAll: Bool) {
    endReplacing()
    delegate?.presentation(self, didReplaceAllMatches: replacesAll)
  }

  /// What VoiceOver says once the search has found `matchCount` matches in `paneCount` panes,
  /// such as 12 matches in 3 panes.
  static func matchesAnnouncement(matchCount: Int, paneCount: Int) -> String {
    guard matchCount > 0 else {
      return String(
        localized: "No matches", bundle: .module,
        comment: "VoiceOver: the search found nothing in the panes.")
    }
    return String(
      localized: "\(matchCount) matches in \(paneCount) panes", bundle: .module,
      comment: "VoiceOver: how often the search found its text and in how many panes.")
  }
}

/// A stretch of rows that the search goes through as one block: the unchanged rows before a
/// changed block, or the rows of the block itself.
private enum Stretch {
  /// The unchanged rows before the changed block, or after the last block if it is the count of
  /// the blocks.
  case before(Int)

  /// The rows of the changed block.
  case of(Int)

  /// The rows of the stretch in `pane`, from `start` on, where the stretch before it ended.
  @MainActor func rows(in pane: PaneView, from start: Int, blockCount: Int) -> Range<Int> {
    let blocks = pane.content.blocks
    let end: Int
    switch self {
    case .before(let block):
      end = block < blockCount ? blocks[block].rows.lowerBound : pane.content.lineNumbers.count
    case .of(let block):
      guard block < blockCount else { return start..<start }
      end = blocks[block].rows.upperBound
    }
    return start..<max(start, end)
  }
}
