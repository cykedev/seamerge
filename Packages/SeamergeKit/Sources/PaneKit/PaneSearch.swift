package import AppKit
import Synchronization

/// One find bar for several panes: the standard find bar of AppKit, searching the panes one
/// after the other in an order that the owner gives, and replacing in one editable pane.
///
/// The owner says which rows of which panes the search goes through, in reading order, with
/// ``sections``; PaneKit knows no blocks. A match never reaches across the end of a line or from
/// one pane into the next, and filler rows and previews are never searched. ``scope`` limits the
/// search to one pane, the only one that text can be replaced in; every replacement passes
/// through that pane's ``PaneView/editingDelegate`` as typing does, and Replace All is one step
/// of undo, which the delegate learns the start and end of.
///
/// Put ``findBar`` at the bottom of the window, below the panes. The search does not dim the
/// panes, whose tints carry meaning; it marks its matches in the panes and shows the current one
/// with the system's find indicator. A pane among the sections hands the find commands that reach
/// it to the search; a pane has no find bar of its own. The find bar reads the text while
/// it searches as the user types, on a thread of its own, from a copy that the search takes after
/// each change.
@MainActor
package final class PaneSearch: NSObject {
  /// Places the matches that the finder found in the text of the search in the panes whose rows
  /// the grids give, away from the main actor.
  typealias Placing = @Sendable ([Range<Int>], SearchText, [RowGrid]) async -> FoundMatches

  /// Some rows of a pane that the search goes through.
  package struct Section {
    /// The pane.
    package var pane: PaneView

    /// The rows of the pane, on its grid.
    package var rows: Range<Int>

    /// Creates a section of `rows` of `pane`.
    package init(pane: PaneView, rows: Range<Int>) {
      self.pane = pane
      self.rows = rows
    }
  }

  /// A match of the search: a range of a pane's text, in UTF-16 code units.
  package struct Match {
    /// The pane whose text holds the match.
    package var pane: PaneView

    /// The range of the match in the text of the pane.
    package var range: Range<Int>

    /// The row of the pane that the match starts in.
    package var row: Int
  }

  /// The panes that the search goes through.
  package enum Scope {
    /// All the panes of the sections; nothing can be replaced.
    case allPanes

    /// The sections of one pane alone, which text can be replaced in if the pane is editable.
    case pane(PaneView)

    /// Whether the scope is the same panes as `other`.
    fileprivate func isSame(as other: Scope) -> Bool {
      switch (self, other) {
      case (.allPanes, .allPanes): true
      case (.pane(let pane), .pane(let otherPane)): pane === otherPane
      default: false
      }
    }
  }

  /// The view that shows the find bar, which the owner puts at the bottom of the window.
  package let findBar = PaneFindBar()

  /// Learns which match the search shows and when the matches change; the search does not retain
  /// it.
  package weak var delegate: (any PaneSearchDelegate)?

  /// The rows that the search goes through, in the order that Find Next follows.
  ///
  /// Set the sections anew whenever the rows of a pane change their meaning, after an edit that
  /// adds or removes rows among them. Rows beyond the end of a pane are left out.
  package var sections: [Section] = [] {
    didSet { panesDidChange() }
  }

  /// The panes that the search goes through: all panes of the sections, or one of them alone.
  ///
  /// Setting the same scope again keeps the matches. Limiting a search that has found something
  /// to a pane that can be edited selects the next match there, for Replace, unless one is
  /// selected: the match shown so far may lie in another pane.
  package var scope = Scope.allPanes {
    didSet {
      guard !scope.isSame(as: oldValue) else { return }
      panesDidChange()
      if hasFoundMatches, editablePane != nil, !isMatch(firstSelectedRange) {
        selectNextMatch()
      }
    }
  }

  /// The matches of the current search, in the order of the search, while the find bar shows
  /// them as the user types; empty while the find bar is closed.
  ///
  /// The search makes the list once it is asked for after the matches changed; ``matchCount``,
  /// ``panesWithMatches`` and ``matchRows(in:)`` tell about them without it.
  package var matches: [Match] {
    if let listedMatches {
      return listedMatches
    }
    let listed = found.places.map { Match(pane: panes[$0.pane], range: $0.range, row: $0.row) }
    listedMatches = listed
    return listed
  }

  /// The number of ``matches``.
  package var matchCount: Int { found.places.count }

  /// The panes that hold at least one of the ``matches``, in the order of the search.
  package private(set) var panesWithMatches: [PaneView] = []

  /// The rows of `pane` that the ``matches`` start in.
  package func matchRows(in pane: PaneView) -> IndexSet {
    guard let index = panes.firstIndex(where: { $0 === pane }),
      found.rowsByPane.indices.contains(index)
    else { return [] }
    return found.rowsByPane[index]
  }

  /// Whether the search as the user types found a match when it searched last, while the find
  /// bar is open.
  ///
  /// The matches go once the text changes, as after a replacement, and the finder does not
  /// search again until the search text changes; this still tells that the text was found.
  package internal(set) var hasFoundMatches = false

  /// Whether ``matches`` are what the finder found in the text as it is now, so far: false once
  /// the text or the panes changed since it searched, and its matches are gone, until it searches
  /// again.
  ///
  /// A search that has found nothing is current as well, with no matches, from the moment it
  /// begins until the finder finds some, as the count in the find bar shows 0 until then: the
  /// finder tells of its matches only as they change, so a search that finds none after one that
  /// found none would leave no other sign that it ended.
  package private(set) var matchesAreCurrent = false

  /// Whether the find bar shows the field for replacing, as the owner opened it or as the user
  /// switched it on or off in the bar.
  package private(set) var showsReplaceField = false

  /// The pane that text can be replaced in, if any and if it can be edited.
  ///
  /// The find bar offers its field for replacing while the pane is set; as the field comes, the
  /// search is limited to the pane, and as it goes, the search goes through all panes again,
  /// whether the owner or the user in the bar switched it.
  package var replaceablePane: PaneView?

  /// The finder that runs the find bar; internal for the tests, which take its find indicator
  /// away.
  let finder = NSTextFinder()

  /// Places the matches that the finder hands over in the panes.
  ///
  /// It is given to the search, so that a search can be made that places them its own way, as
  /// one that holds them while they are placed.
  private let placing: Placing

  /// The text as the find bar reads it, which the search takes anew after a change once it is
  /// asked for.
  let snapshot = Mutex(SearchText.empty)

  /// The panes of the search in scope, in the order of their first section, by their index in
  /// the search text.
  private(set) var panes: [PaneView] = []

  /// Whether a pane's text or the sections changed since the search text was taken.
  private var isTextStale = true

  /// The pane of the match that the search showed last.
  var currentPane: PaneView?

  /// The find command under way, whose match takes the focus along to its pane, if any.
  private(set) var actionUnderWay: NSTextFinder.Action?

  /// Whether a find command is under way.
  var isPerformingAction: Bool { actionUnderWay != nil }

  /// The selection that the find command under way starts from in place of that of a pane, at
  /// the start or the end of the search text, while it finds the first or the last match.
  var startingSelection: NSRange?

  /// A replacement that the finder has begun and not yet finished, with the undo manager that
  /// groups its edits, whether it replaces all matches, and the place at the top of the pane.
  var replacement: (undoManager: UndoManager?, replacesAll: Bool, top: HeldPlace)?

  /// Tells the user that Replace finds no match; internal for the tests, which count the beeps
  /// in silence.
  var beep = { NSSound.beep() }

  /// The matches of the current search, placed in the panes of the search.
  private var found = FoundMatches.none

  /// The text in the find bar that the finder searched for when it found ``found``, or empty
  /// where that is not known; internal for the tests.
  private(set) var searchTextOfFound = ""

  /// The text that the finder began to search for last.
  private var lastSearchText = ""

  /// How many searches the finder began since it last handed over matches: after more than one,
  /// the matches may belong to any of them.
  private var searchesSinceHandOver = 0

  /// The list of the matches, once it was asked for after they changed.
  private var listedMatches: [Match]?

  /// The matches that the finder found, made ready for the panes away from the main actor,
  /// while that is under way.
  private(set) var matchesInPreparation: Task<Void, Never>?

  /// Whether the finder found more matches while those under way were made ready.
  private var hasMatchesWaiting = false

  /// Observes the matches that the finder finds as the user types.
  private var matchObservation: NSKeyValueObservation?

  /// The panes whose text changes the search hears of.
  private var observedPanes: [PaneView] = []

  /// Creates a search without sections, with its find bar closed.
  package override convenience init() {
    self.init(placing: FoundMatches.placing(_:in:grids:))
  }

  /// Creates a search without sections, with its find bar closed, that places the matches that
  /// the finder hands over in the panes with `placing`.
  init(placing: @escaping Placing) {
    self.placing = placing
    super.init()
    finder.client = self
    finder.findBarContainer = findBar
    finder.isIncrementalSearchingEnabled = true
    finder.incrementalSearchingShouldDimContentView = false
    findBar.search = self
    matchObservation = finder.observe(\.incrementalMatchRanges) { [weak self] _, _ in
      // The finder updates its matches on the main queue.
      MainActor.assumeIsolated { self?.matchesDidChange() }
    }
  }

  isolated deinit {
    close()
    for pane in observedPanes where pane.textView.search === self {
      pane.textView.search = nil
    }
  }

  /// Ends the search for good, as the window of the panes closes: takes the find indicator away
  /// and lets the finder go of the search.
  ///
  /// The find indicator updates after a delay, as the panes change their size, and holds the
  /// finder without retaining it; it must not find the finder gone.
  package func close() {
    finder.cancelFindIndicator()
    finder.client = nil
    finder.findBarContainer = nil
  }

  /// Carries out the find command of `sender`, a menu item or control whose tag is an
  /// `NSTextFinder.Action`, as the responder to `performTextFinderAction(_:)` does.
  package func performTextFinderAction(_ sender: Any?) {
    guard let action = Self.action(of: sender) else { return }
    perform(action)
  }

  /// Carries out `action` of the finder.
  ///
  /// Find only selects the text in the search field while the field has the focus and the finder
  /// holds at least one match in the text as it is now. The finder would search for the same text
  /// again at once, and lose the search for a text typed before the main queue has brought it the
  /// matches of that one, as with keys pressed while the main thread is busy. Where the finder
  /// holds no match, it may have lost a search that way, so Find has it search again.
  package func perform(_ action: NSTextFinder.Action) {
    if action == .showFindInterface, findBar.holdsSearchFocus, matchesAreCurrent,
      !finder.incrementalMatchRanges.isEmpty
    {
      findBar.selectSearchText()
      return
    }
    // The finder shows its bar in a scroll view of its own accord, but only hands it to any
    // other container, which is to show it; it hides it again itself. The bar shows before the
    // finder acts, so that its search field can take the focus.
    if action == .showFindInterface || action == .showReplaceInterface {
      findBar.isFindBarVisible = true
    }
    // Replace selects the next match while it is under way itself.
    let outerAction = actionUnderWay
    actionUnderWay = action
    defer { actionUnderWay = outerAction }
    finder.performAction(action)
    // The bar opens with the text of the find pasteboard and searches for it at once, and the
    // finder searches for a selection taken as the search text while the bar shows.
    if [.showFindInterface, .showReplaceInterface, .setSearchString].contains(action) {
      finderDidBeginSearch()
    }
    if [.nextMatch, .previousMatch].contains(action), findBar.isFindBarVisible,
      !findBar.holdsSearchFocus, !matchesAreCurrent
    {
      findMatches()
    }
  }

  /// Whether the find command of `item`, whose tag is an `NSTextFinder.Action`, can be carried
  /// out now.
  package func validate(_ item: any NSValidatedUserInterfaceItem) -> Bool {
    guard let action = NSTextFinder.Action(rawValue: item.tag) else { return false }
    return validate(action)
  }

  /// Whether `action` of the finder can be carried out now.
  package func validate(_ action: NSTextFinder.Action) -> Bool {
    finder.validateAction(action)
  }

  /// The action of the finder that `sender` stands for, by its tag.
  private static func action(of sender: Any?) -> NSTextFinder.Action? {
    guard let tag = (sender as? any NSValidatedUserInterfaceItem)?.tag else { return nil }
    return NSTextFinder.Action(rawValue: tag)
  }

  /// The search text, taken anew if a pane's text or the sections changed since it was taken
  /// last, unless a replacement is under way, whose ranges refer to the text it began in.
  func searchText() -> SearchText {
    if isTextStale && replacement == nil {
      isTextStale = false
      let text = makeSearchText()
      snapshot.withLock { $0 = text }
      return text
    }
    return snapshot.withLock { $0 }
  }

  /// The pane of the search in scope that holds the focus, if any.
  var focusedPane: PaneView? {
    panes.first { $0.window?.firstResponder === $0.textView }
  }

  /// The pane whose selection Find Next starts from: the pane of the search that holds the
  /// focus, or else the pane of the last match shown, or else the first pane.
  var selectionPane: PaneView? {
    if let focusedPane { return focusedPane }
    if let currentPane, panes.contains(where: { $0 === currentPane }) { return currentPane }
    return panes.first
  }

  /// The pane that the search is limited to, if it can be edited: the only pane that text is
  /// replaced in.
  var editablePane: PaneView? {
    guard case .pane(let pane) = scope, pane.editingDelegate != nil else { return nil }
    return pane
  }

  /// Hands the focus to the pane whose selection the search starts from, after the find bar
  /// closed while it held the focus.
  func findBarDidCloseWithFocus() {
    guard let pane = selectionPane else { return }
    pane.window?.makeFirstResponder(pane.textView)
  }

  /// Clears the marks of the matches once the find bar closes, and lets go of the search text,
  /// a copy of all the text the search goes through, until the finder asks for it again.
  func findBarDidClose() {
    hasFoundMatches = false
    dropMatches()
    guard replacement == nil else { return }
    // The finder keeps the text it read until it hears of a change.
    finder.noteClientStringWillChange()
    isTextStale = true
    snapshot.withLock { $0 = .empty }
  }

  /// Takes it as the result so far that the finder has found nothing, as it begins a search
  /// for the text in the find bar while it holds no matches: as the bar opens, or as the user
  /// changes the text.
  ///
  /// The finder replaces the matches it holds once it has searched, so they tell the result;
  /// while it holds none, a search that finds none would tell nothing. Matches that it finds take
  /// the place of the result. The matches of the same text stay, which the finder dropped as the
  /// focus left the search field and need not find again. Notes the text, which the matches that
  /// the finder hands over next belong to unless it begins another search first.
  func finderDidBeginSearch() {
    let text = findBar.searchText
    guard findBar.isFindBarVisible, !text.isEmpty else { return }
    lastSearchText = text
    searchesSinceHandOver += 1
    guard finder.incrementalMatchRanges.isEmpty,
      !(matchesAreCurrent && !found.places.isEmpty && text == searchTextOfFound)
    else { return }
    searchTextOfFound = text
    showMatches(.none, asResult: true)
  }

  /// Limits the search to the replaceable pane once the field for replacing comes, and searches
  /// all panes again once it goes, as the bar changes its height then.
  func findBarDidChangeHeight() {
    let shows = findBar.isFindBarVisible && findBar.showsReplaceField
    guard shows != showsReplaceField else { return }
    showsReplaceField = shows
    if shows, let replaceablePane {
      scope = .pane(replaceablePane)
    } else if !shows {
      scope = .allPanes
    }
  }

  private func makeSearchText() -> SearchText {
    let sections = sectionsInScope
    // The texts as the panes hold them, without a copy: the search text copies what it needs.
    let texts = panes.map { $0.textView.textStorage?.mutableString ?? NSMutableString() }
    let searched = sections.compactMap { section -> SearchText.Section? in
      guard let pane = panes.firstIndex(where: { $0 === section.pane }) else { return nil }
      let textView = section.pane.textView
      let grid = textView.grid
      let content = textView.content
      let text = texts[pane]
      let rows =
        min(
          section.rows.lowerBound, grid.rowCount)..<min(
          section.rows.upperBound, grid.rowCount)
      let lines = rows.compactMap { row -> Range<Int>? in
        guard !textView.standsForNoLine(row: row) else { return nil }
        let line = grid.offsets(ofRow: row)
        let endsWithLineFeed = !line.isEmpty && text.character(at: line.upperBound - 1) == 0x0A
        return line.lowerBound..<line.upperBound - (endsWithLineFeed ? 1 : 0)
      }
      return SearchText.Section(pane: pane, lines: lines, excluded: content.previews.map(\.range))
    }
    return SearchText(texts: texts, sections: searched)
  }

  private var sectionsInScope: [Section] {
    switch scope {
    case .allPanes: sections
    case .pane(let pane): sections.filter { $0.pane === pane }
    }
  }

  /// Takes over new sections or a new scope: the panes whose text the search hears of, the
  /// panes that hand it their find commands, and a search text to take anew.
  private func panesDidChange() {
    var panes: [PaneView] = []
    for section in sectionsInScope where !panes.contains(where: { $0 === section.pane }) {
      panes.append(section.pane)
    }
    self.panes = panes
    var allPanes: [PaneView] = []
    for section in sections where !allPanes.contains(where: { $0 === section.pane }) {
      allPanes.append(section.pane)
    }
    let center = NotificationCenter.default
    for pane in observedPanes where !allPanes.contains(where: { $0 === pane }) {
      center.removeObserver(
        self, name: NSTextStorage.willProcessEditingNotification, object: pane.textView.textStorage)
      if pane.textView.search === self {
        pane.textView.search = nil
      }
    }
    for pane in allPanes where !observedPanes.contains(where: { $0 === pane }) {
      center.addObserver(
        self, selector: #selector(textWillProcessEditing(_:)),
        name: NSTextStorage.willProcessEditingNotification, object: pane.textView.textStorage)
      pane.textView.search = self
    }
    observedPanes = allPanes
    textWillChange()
  }

  @objc private func textWillProcessEditing(_ notification: Notification) {
    guard let textStorage = notification.object as? NSTextStorage,
      textStorage.editedMask.contains(.editedCharacters)
    else { return }
    textWillChange()
  }

  /// Tells the finder that the text it searches is about to change, and has the search text
  /// taken anew when it is next asked for.
  func textWillChange() {
    finder.noteClientStringWillChange()
    isTextStale = true
    // The ranges of the matches refer to the text as it was.
    dropMatches()
  }

  /// Takes the matches away as no longer current, and tells the delegate if there were any or
  /// if they were current, also with none, so that it stops telling of them.
  private func dropMatches() {
    let wereCurrent = matchesAreCurrent
    matchesAreCurrent = false
    showMatches(.none, tellingDelegate: wereCurrent)
  }

  /// Marks the matches that the finder has found so far in their panes and tells the delegate.
  ///
  /// The finder hands over its matches bit by bit, each time all of them so far, which may be
  /// hundreds of thousands. Where each lies in its pane is worked out away from the main actor,
  /// one handover at a time: the matches under way show first, then all that the finder found
  /// meanwhile. The finder's array makes an object for each match as it is read, on the main
  /// actor; it is read in parts, and the main actor is let go between them.
  ///
  /// The finder drops its matches once the focus leaves the search field, as after Find Next or
  /// on the way to the field for replacing; they hold all the same until the text or the panes
  /// change, and stay while the bar is open. From then on ``findMatches()`` finds them until the
  /// search field has the focus again.
  private func matchesDidChange() {
    guard findBar.isFindBarVisible else { return showMatches(.none) }
    guard matchesInPreparation == nil else {
      hasMatchesWaiting = true
      return
    }
    let values = finder.incrementalMatchRanges
    // Matches of a text that has changed since, which the finder found before it heard of the
    // change, have no place in the text as it is now.
    guard !values.isEmpty || findBar.holdsSearchFocus, !isTextStale else { return }
    let text = searchText()
    // The text that the finder searched for, as long as it began only one search since it last
    // handed over matches; the user may have typed on while it searched.
    let searchedFor = searchesSinceHandOver <= 1 ? lastSearchText : ""
    searchesSinceHandOver = 0
    prepareMatches(of: searchedFor, in: text) { await Self.ranges(of: values as NSArray) }
  }

  /// Finds and marks the matches of the find bar in the text as it is now, as the finder does
  /// only while its search field has the focus.
  private func findMatches() {
    guard matchesInPreparation == nil, let pattern else { return }
    let text = searchText()
    prepareMatches(of: pattern.text, in: text) { await pattern.matches(in: text) }
  }

  /// Marks the matches of `searchedFor` in `text`, whose ranges `finding` gives, in their panes
  /// once they are placed there, and then those that the finder found meanwhile.
  private func prepareMatches(
    of searchedFor: String, in text: SearchText,
    finding: @escaping @MainActor () async -> [Range<Int>]
  ) {
    let grids = panes.map(\.textView.grid)
    matchesInPreparation = Task {
      let ranges = await finding()
      // Cancelled once the text or the panes changed.
      guard !Task.isCancelled else { return }
      let found = await placing(ranges, text, grids)
      // Cancelled once the text or the panes changed.
      guard !Task.isCancelled else { return }
      matchesInPreparation = nil
      let isWaiting = hasMatchesWaiting
      hasMatchesWaiting = false
      // The finder drops the matches of its last search right before it hands over those of the
      // next one; no matches in between are no result.
      if !(isWaiting && found.places.isEmpty) {
        searchTextOfFound = searchedFor
        showMatches(found, asResult: true)
      }
      if isWaiting {
        matchesDidChange()
      }
    }
  }

  /// How many matches of the finder are read at a stretch on the main actor, about 20 ms.
  static let matchesReadAtOnce = 200_000

  /// The ranges of `values`, the matches of the finder, read on the main actor in parts of
  /// ``matchesReadAtOnce``, letting it go between them; as far as read once the task is
  /// cancelled.
  ///
  /// The array holds the finder's matches as they were when it handed them over; it does not
  /// change as the finder goes on.
  private static func ranges(of values: NSArray) async -> [Range<Int>] {
    var ranges: [Range<Int>] = []
    ranges.reserveCapacity(values.count)
    var start = 0
    while start < values.count, !Task.isCancelled {
      if start > 0 {
        await Task.yield()
      }
      let part = NSRange(location: start, length: min(matchesReadAtOnce, values.count - start))
      // Enumerating a part of the array fetches its values many at a time.
      for case let value as NSValue in values.subarray(with: part) as NSArray {
        if let range = Range(value.rangeValue) {
          ranges.append(range)
        }
      }
      start = NSMaxRange(part)
    }
    return ranges
  }

  /// Marks `found` in the panes and tells the delegate if the matches changed, or always if
  /// `found` is the result of a search, which a search that finds nothing after one that found
  /// nothing is too, or if `tellingDelegate` is set.
  private func showMatches(
    _ found: FoundMatches, asResult isResult: Bool = false, tellingDelegate: Bool = false
  ) {
    if isResult {
      hasFoundMatches = !found.places.isEmpty
      matchesAreCurrent = true
    }
    if found.places.isEmpty {
      matchesInPreparation?.cancel()
      matchesInPreparation = nil
      hasMatchesWaiting = false
    }
    let shown = found.rangesByPane.indices.filter { !found.rangesByPane[$0].isEmpty }.map {
      panes[$0]
    }
    for pane in panesWithMatches where !shown.contains(where: { $0 === pane }) {
      pane.textView.searchMatches = []
    }
    for (index, ranges) in found.rangesByPane.enumerated() where !ranges.isEmpty {
      panes[index].textView.searchMatches = ranges
    }
    panesWithMatches = shown
    guard isResult || tellingDelegate || !(found.places.isEmpty && self.found.places.isEmpty)
    else { return }
    self.found = found
    listedMatches = nil
    delegate?.paneSearchDidChangeMatches(self)
  }
}
