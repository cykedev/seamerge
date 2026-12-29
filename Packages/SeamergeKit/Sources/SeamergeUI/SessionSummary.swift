import AppKit
import FolderCompare
import GitSupport
import MergeModel
import PaneKit

/// The title and subtitle of a session window: the name of the file, how many changes each side
/// of a merge brings or of which kinds the changes of a comparison are, how far the Git operation
/// has come, and which file of a run of `git difftool` a comparison shows.
struct SessionSummary: Equatable {
  /// The title: the name of the file that the result of a merge is written to, the name of a
  /// patch, the path in the repository of the file a comparison from Git or Tower shows, or else
  /// the names of the files a comparison shows.
  let title: String

  /// The parts of the subtitle in the order they stand; the operation is the first to go when
  /// the window is narrow, then the folders compared, then where the file stands among the files
  /// of the window.
  let changes: String
  let operation: String?
  let fileProgress: String?
  let folders: String?

  /// Summarizes `changes` in `context`, with the sides of a comparison where `arrangement` puts
  /// them, and names the comparison mode where it differs from `startMode`, that of a new window,
  /// and the ignore rules if they passed over a difference, as `ignoredDifferences` tell.
  ///
  /// Unless it `countsChanges`, it names no changes: not while the files are compared for the
  /// first time, and not for files that cannot be compared line by line, such as those of a binary
  /// merge.
  ///
  /// A merge ends its changes with `restoredWorkNote`, which says that it put back earlier work.
  /// A comparison of images or bytes says `otherChanges`, how they differ, in place of the changes
  /// of lines.
  init(
    changes: SessionChanges, context: SessionContext, arrangement: PaneArrangement,
    startMode: ComparisonMode, ignoredDifferences: IgnoredDifferences?, countsChanges: Bool = true,
    restoredWorkNote: String? = nil, otherChanges: String? = nil
  ) {
    let session = changes.session
    // A rule that empties a whole file leaves no change; the note says why.
    let rulesNote =
      ignoredDifferences?.includesDifferencesThatRulesIgnore == true
      ? String(
        localized: "Ignore rules applied", bundle: .module,
        comment: "Subtitle: ignore rules left out text in which the files differ.")
      : nil
    let modeNote = [Self.modeNote(for: session.options.mode, startMode: startMode), rulesNote]
      .compactMap(\.self).joined(separator: Self.separator)
    let modeNotes = modeNote.isEmpty ? nil : modeNote
    let name: String
    if arrangement.showsResult {
      let file = session.inputs.b
      name = context.resultURL?.lastPathComponent ?? file.url?.lastPathComponent ?? file.label
      self.changes = [
        countsChanges ? Self.changeCounts(of: changes) : nil, modeNotes, restoredWorkNote,
      ]
      .compactMap(\.self).joined(separator: Self.separator)
    } else {
      name =
        context.patch?.title ?? context.difftool?.path
        ?? context.folders.map { Self.title(of: $0, inOrderOf: arrangement.sourceRoles) }
        ?? Self.title(of: arrangement.sourceRoles.compactMap { session.inputs[$0] })
      self.changes =
        if let otherChanges {
          otherChanges
        } else {
          [
            countsChanges
              ? Self.changeKinds(
                of: changes, readTo: arrangement.trailingRole,
                isRenamed: context.previousPath != nil) : nil,
            modeNotes,
          ]
          .compactMap(\.self).joined(separator: Self.separator)
        }
    }
    // A label from the command line may hold a tab or a line break; the title stands on one
    // line, as the headers do.
    title = SideHeader.singleLine(name)
    operation = context.git?.rebaseProgress.map { progress in
      String(
        localized:
          "Rebase onto \(SideHeader.text(of: progress.targetName)) · Commit \(progress.commitNumber) of \(progress.commitCount)",
        bundle: .module,
        comment: "Subtitle: how far a rebase has come, such as Rebase onto main · Commit 3 of 7.")
    }
    let remainingFiles = context.git?.remainingConflictedFileCount.flatMap { count in
      count > 0
        ? String(
          localized: "\(count) more files with conflicts", bundle: .module,
          comment: "Subtitle: how many other files of the operation still have conflicts.")
        : nil
    }
    // A single file has no other file to count.
    let countedPosition = context.difftool?.filePosition.flatMap { position in
      position.count > 1 ? position : nil
    }
    let filePosition = countedPosition.map { position in
      String(
        localized: "File \(position.number) of \(position.count)", bundle: .module,
        comment: "Subtitle: which file of a git difftool run is compared, such as File 3 of 12.")
    }
    fileProgress = remainingFiles ?? filePosition
    // Without a file in view, the title names the folders already.
    folders = context.difftool == nil ? nil : context.folders?.title
  }

  /// The whole subtitle, as the help tag and VoiceOver give it.
  var fullSubtitle: String {
    Self.joined([changes, operation, fileProgress, folders])
  }

  /// The title and the whole subtitle, as VoiceOver reads the window; the title alone while the
  /// subtitle is empty, as it is while the files are compared or if they cannot be compared line
  /// by line.
  var accessibilityTitle: String {
    [title, fullSubtitle].filter { !$0.isEmpty }.joined(separator: ", ")
  }

  /// The parts that are there, with the separator between them.
  private static func joined(_ parts: [String?]) -> String {
    parts.compactMap(\.self).filter { !$0.isEmpty }.joined(separator: separator)
  }

  /// The title of a comparison of `files`, from left to right: the name both share, or both
  /// names; a missing side of a new or a deleted file has none.
  ///
  /// The names come from the labels, since Git compares temporary copies whose names are made
  /// up.
  private static func title(of files: [SourceFile]) -> String {
    title(
      ofNames: files.filter { file in file.url.map { FileOrigin(url: $0) != .missing } ?? true }
        .map(\.label))
  }

  /// The title of a comparison of `folders` before it shows a file of them, with the sides in
  /// the order of `roles`: the names that tell the folders apart, whatever names the headers
  /// show for the sides.
  private static func title(of folders: FolderPair, inOrderOf roles: [Role]) -> String {
    let names = folders.distinctNames
    return title(
      ofNames: roles.compactMap { role in
        switch role {
        case .a: names.left
        case .b: names.right
        case .base: nil
        }
      })
  }

  /// The title of a comparison of the sides named `labels`, from left to right.
  private static func title(ofNames labels: [String]) -> String {
    let names = labels.map { ($0 as NSString).lastPathComponent }
    guard let first = names.first, let last = names.last, first != last else {
      return names.first ?? ""
    }
    return String(
      localized: "\(first) ↔ \(last)", bundle: .module,
      comment: "The names of the left and the right file of a comparison, in a title or list.")
  }

  /// The longest subtitle that fits in `width` points in `font`: the whole one, then without the
  /// operation, then without the folders, then the changes alone.
  func subtitle(fittingWidth width: CGFloat, font: NSFont) -> String {
    let candidates = [
      fullSubtitle, Self.joined([changes, fileProgress, folders]),
      Self.joined([changes, fileProgress]), changes,
    ]
    return candidates.first { candidate in
      (candidate as NSString).size(withAttributes: [.font: font]).width <= width
    } ?? changes
  }

  /// The changes of each side, such as "3 changes from A · 5 from B".
  private static func changeCounts(of changes: SessionChanges) -> String {
    changeCounts(a: changes.changeCount(of: .a), b: changes.changeCount(of: .b))
  }

  /// The changes that A brings, `a`, and those that B brings, `b`, such as
  /// "3 changes from A · 5 from B".
  static func changeCounts(a: Int, b: Int) -> String {
    guard a > 0 || b > 0 else { return noChanges }
    return String(
      localized: "\(a) changes from A", bundle: .module,
      comment: "Subtitle: the changes of the incoming side, such as 3 changes from A.")
      + separator
      + String(
        localized: "\(b) from B", bundle: .module,
        comment: "Subtitle: the changes of the own side after those of A, such as 5 from B.")
  }

  /// The changes of a comparison by kind, such as "4 additions · 3 changes · 1 deletion", with
  /// only the kinds there are; a file that moved without a change, as `isRenamed` tells, says
  /// so.
  ///
  /// Each kind is the marker that `trailingRole`, the side on the right, carries in the gutter:
  /// lines it added, lines it changed, and lines it lacks, which the left side has.
  private static func changeKinds(
    of changes: SessionChanges, readTo trailingRole: Role, isRenamed: Bool
  ) -> String {
    var (additions, edits, deletions) = (0, 0, 0)
    for block in changes.blocks {
      switch changes.marker(of: trailingRole, in: block) {
      case .added: additions += 1
      case .changed: edits += 1
      case .removed, nil: deletions += 1
      }
    }
    return changeKinds(additions: additions, edits: edits, deletions: deletions)
      ?? (isRenamed ? renamedWithoutChanges : noChanges)
  }

  /// The changes by kind, such as "4 additions · 3 changes · 1 deletion", with only the kinds
  /// there are, or `nil` without any.
  static func changeKinds(additions: Int, edits: Int, deletions: Int) -> String? {
    let parts = [
      additions > 0
        ? String(
          localized: "\(additions) additions", bundle: .module,
          comment: "Subtitle: the blocks of lines a comparison adds, such as 4 additions.") : nil,
      edits > 0
        ? String(
          localized: "\(edits) changes", bundle: .module,
          comment: "Subtitle: the blocks of lines a comparison changes, such as 3 changes.") : nil,
      deletions > 0
        ? String(
          localized: "\(deletions) deletions", bundle: .module,
          comment: "Subtitle: the blocks of lines a comparison deletes, such as 1 deletion.") : nil,
    ]
    let kinds = parts.compactMap(\.self)
    return kinds.isEmpty ? nil : kinds.joined(separator: separator)
  }

  /// What the subtitle says when a file moved and its sides do not differ.
  static var renamedWithoutChanges: String {
    String(
      localized: "Renamed without changes", bundle: .module,
      comment: "Subtitle: the file moved to another path, and its two sides are equal.")
  }

  /// What the subtitle says when the files do not differ.
  static var noChanges: String {
    String(
      localized: "No changes", bundle: .module,
      comment: "Subtitle: the files of a comparison are equal, or neither side changed the base.")
  }

  /// The mode of the comparison where it differs from `startMode`, the mode a new window
  /// compares in, or `nil` if it compares in that mode.
  private static func modeNote(for mode: ComparisonMode, startMode: ComparisonMode) -> String? {
    guard mode != startMode else { return nil }
    return switch mode {
    case .exact:
      String(
        localized: "Compared exactly", bundle: .module,
        comment: "Subtitle: the comparison counts every byte, whitespace and line endings too.")
    case .ignoreLineEndings:
      String(
        localized: "Line endings ignored", bundle: .module,
        comment: "Subtitle: the comparison treats LF, CRLF and CR as equal.")
    case .ignoreWhitespaceAmount:
      String(
        localized: "Whitespace changes ignored", bundle: .module,
        comment: "Subtitle: the comparison ignores how much whitespace there is.")
    case .ignoreAllWhitespace:
      String(
        localized: "All whitespace ignored", bundle: .module,
        comment: "Subtitle: the comparison ignores spaces and tabs entirely.")
    }
  }

  /// What stands between the parts of the subtitle.
  static let separator = " · "
}
