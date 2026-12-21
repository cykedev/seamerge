public import FolderCompare
public import Foundation
public import GitSupport
public import SessionStorage

/// What the window knows about a session besides its files: where the result of a merge goes,
/// and what Git is doing.
public struct SessionContext: Sendable, Hashable {
  /// The file the result of a merge is written to, if there is one; the window is titled after
  /// it.
  public var resultURL: URL?

  /// What Git is doing, if Git started the merge: the names and roles of the sides, the commits
  /// they come from and the progress of the operation.
  public var git: GitContext?

  /// What Git says about a comparison, if `git difftool` started it: the path of the file, what
  /// each side is, and which file of the run it is.
  public var difftool: DifftoolContext?

  /// The folders whose files the window compares, if it compares two folders.
  public var folders: FolderPair?

  /// The path the file of a window of several files had, if it moved: its earlier side lies
  /// there.
  public var previousPath: String?

  /// The names given to the sides of a comparison of two folders, which its headers show in
  /// place of the names of the folders.
  public var sideLabels: SideLabels

  /// Who waits for the end of a merge and hears how it ended, if anyone does.
  ///
  /// Words about what Git does with the file stand only where Git waits; files that lie in a
  /// repository, which ``git`` describes, are no sign of that.
  public var waitingCaller: WaitingCaller?

  /// The files of a comparison that hold text pasted from the clipboard, by their location.
  ///
  /// Such a side is never written, and its copy goes when the window closes.
  public var pastedTexts: [URL: PastedText]

  /// The copy of the patch whose files the window shows, if it shows a patch.
  ///
  /// Its sides are never written, and the copy goes when the window closes.
  public var patch: PatchCopy?

  /// The copy of the sides of the file with conflict markers that the window merges, if it
  /// merges one; the result is saved into that file.
  ///
  /// Its sides are never written, and the copy goes when the window closes. Leave Unresolved
  /// closes such a window without saving even where no one waits for it, and a change of the
  /// file on disk is read as new sides.
  public var conflicts: ConflictCopy?

  /// Creates a context; without arguments, one that knows nothing beyond the files.
  public init(
    resultURL: URL? = nil, git: GitContext? = nil, difftool: DifftoolContext? = nil,
    waitingCaller: WaitingCaller? = nil, folders: FolderPair? = nil,
    sideLabels: SideLabels = SideLabels(), pastedTexts: [URL: PastedText] = [:],
    patch: PatchCopy? = nil, conflicts: ConflictCopy? = nil, previousPath: String? = nil
  ) {
    self.resultURL = resultURL
    self.git = git
    self.difftool = difftool
    self.waitingCaller = waitingCaller
    self.folders = folders
    self.sideLabels = sideLabels
    self.pastedTexts = pastedTexts
    self.patch = patch
    self.conflicts = conflicts
    self.previousPath = previousPath
  }

  /// Whether the file at `url` is a copy that the window made, of text pasted from the clipboard,
  /// of a side of a patch or of a side of a file with conflict markers, which is never written
  /// and has no place of its own to show.
  func holdsCopy(at url: URL) -> Bool {
    pastedTexts[url] != nil || patch?.holds(url) == true || conflicts?.holds(url) == true
  }
}

/// The names given to the left and the right side of a comparison of two folders, as
/// `--label-left` and `--label-right` of the command line give them.
public struct SideLabels: Sendable, Hashable {
  /// The name of the left side, or `nil` if it has none.
  public var left: String?

  /// The name of the right side, or `nil` if it has none.
  public var right: String?

  /// Names the sides; without arguments, neither side.
  public init(left: String? = nil, right: String? = nil) {
    self.left = left
    self.right = right
  }

  /// The name of the side `isLeft` names, if it has one that is not empty.
  func label(ofLeft isLeft: Bool) -> String? {
    let label = isLeft ? left : right
    return label?.isEmpty == false ? label : nil
  }
}

/// Who waits for the end of a merge.
public enum WaitingCaller: Sendable, Hashable {
  /// A command on the command line, such as `seamerge merge` typed by hand; it ends with success
  /// if the merge was saved.
  case commandLine

  /// Git, which ran the command and waits for it, as `git mergetool` does: it takes the file as
  /// resolved once the merge is saved, and puts back the file it had before when it is not.
  case git
}
