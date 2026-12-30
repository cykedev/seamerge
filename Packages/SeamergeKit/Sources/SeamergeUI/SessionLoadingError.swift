public import Foundation
public import MergeModel
public import SessionStorage
public import TextBasics

/// Why the files of a session cannot be opened in a window.
public enum SessionLoadingError: LocalizedError, Equatable {
  /// The file cannot be read.
  case unreadableFile(URL)

  /// The file is not text.
  case binaryFile(URL)

  /// The files are too large to compare in memory.
  case filesTooLarge

  /// The comparison failed for another reason.
  case comparisonFailed

  /// Another app writes to a file again and again while its bytes are compared.
  case filesKeepChanging

  /// The text handed over as a patch is not a unified diff that Seamerge can read.
  case unreadablePatch

  /// The patch only says that the file differs, as for a binary file, and holds none of its
  /// lines.
  case binaryFileInPatch(URL)

  /// The file is an image whose pixels cannot be decoded in full, as when it is damaged or cut
  /// short.
  case undecodableImage(URL)

  /// The files of a merge are images, but the merge has no file to save the chosen image to, as
  /// one from the welcome window; only `git mergetool` names one.
  case imageMergeWithoutResult

  /// The file holds no conflict markers, so there is nothing in it to resolve.
  case noConflictMarkers(URL)

  /// The conflict markers of the file do not set apart whole conflicts, as the error says with
  /// its line and problem.
  case malformedConflictMarkers(URL, ConflictMarkupError)

  /// Why the comparison of `files` failed, if the files are known.
  init(_ error: MergeModelError, files: Session.Inputs<SessionFile>?) {
    self =
      switch error {
      case .binaryInput(let role): files?[role].map { .binaryFile($0.url) } ?? .comparisonFailed
      case .inputTooLarge, .outOfMemory: .filesTooLarge
      case .comparisonFailed, .unrepresentableText, .writingFailed: .comparisonFailed
      case .unreadablePatch: .unreadablePatch
      }
  }

  /// Why `file`, a file with conflict markers, gives no sides to merge, as `error` says.
  public init(_ error: ConflictFileError, file: URL) {
    self =
      switch error {
      case .unreadableFile: .unreadableFile(file)
      case .noConflictMarkers: .noConflictMarkers(file)
      case .malformedMarkers(let markup): .malformedConflictMarkers(file, markup)
      }
  }

  /// Why a window cannot show the patch that the cache could not keep, as `error` says.
  public init(_ error: PatchCacheError) {
    self =
      switch error {
      case .unreadablePatch: .unreadablePatch
      case .writingFailed: .comparisonFailed
      }
  }

  /// What went wrong, naming the file where one is to blame.
  public var errorDescription: String? {
    switch self {
    case .unreadableFile(let url):
      String(
        localized: "Seamerge can’t read “\(url.lastPathComponent)”.",
        bundle: .module, comment: "Alert: a file of a merge or comparison cannot be read.")
    case .binaryFile(let url):
      String(
        localized: "“\(url.lastPathComponent)” isn’t a text file.",
        bundle: .module, comment: "Alert: a file of a merge or comparison is binary.")
    case .filesTooLarge:
      String(
        localized: "The files are too large to compare.",
        bundle: .module, comment: "Alert: the files of a merge or comparison do not fit in memory.")
    case .comparisonFailed:
      String(
        localized: "Seamerge couldn’t compare the files.",
        bundle: .module, comment: "Alert: the comparison of the files of a session failed.")
    case .filesKeepChanging:
      String(
        localized: "Another app keeps writing to a file.",
        bundle: .module, comment: "Alert: a file changes again and again while it is compared.")
    case .unreadablePatch:
      String(
        localized: "Seamerge can’t read the patch.",
        bundle: .module, comment: "Alert: a patch handed to the app is not a unified diff.")
    case .binaryFileInPatch(let url):
      String(
        localized: "The patch holds no lines of “\(url.lastPathComponent)”.",
        bundle: .module, comment: "Alert: a patch only says that a binary file differs.")
    case .undecodableImage(let url):
      String(
        localized: "Seamerge can’t show the image “\(url.lastPathComponent)”.",
        bundle: .module, comment: "Alert: the pixels of an image cannot be decoded.")
    case .imageMergeWithoutResult:
      String(
        localized: "Images can be merged only from git mergetool.",
        bundle: .module, comment: "Alert: three images chosen to merge in the welcome window.")
    case .noConflictMarkers(let url):
      String(
        localized: "“\(url.lastPathComponent)” has no conflict markers.", bundle: .module,
        comment: "Alert: a file to resolve holds no conflict markers.")
    case .malformedConflictMarkers(let url, _):
      String(
        localized: "The conflict markers in “\(url.lastPathComponent)” are broken.",
        bundle: .module,
        comment: "Alert: a file with conflict markers whose markers set apart no whole conflict.")
    }
  }

  /// What to do next.
  public var recoverySuggestion: String? {
    switch self {
    case .unreadableFile:
      String(
        localized: "Check that the file exists and that you may read it, then try again.",
        bundle: .module, comment: "Alert: what to do when a file cannot be read.")
    case .binaryFile:
      String(
        localized: "Merging and copying changes work with text only.",
        bundle: .module,
        comment:
          "Alert: why a file that is not text cannot be merged, nor reloaded beside copied changes."
      )
    case .filesTooLarge:
      String(
        localized: "Quit other apps to free memory, then try again.",
        bundle: .module, comment: "Alert: what to do when the files of a session are too large.")
    case .comparisonFailed:
      String(
        localized: "Try again. If it fails again, use another tool for these files.",
        bundle: .module, comment: "Alert: what to do when the comparison of the files failed.")
    case .filesKeepChanging:
      String(
        localized: "Compare the files again once that app is done.",
        bundle: .module, comment: "Alert: what to do when a file keeps changing.")
    case .unreadablePatch:
      String(
        localized: "Open a unified diff, as git diff writes it.",
        bundle: .module, comment: "Alert: what to do when a patch cannot be read.")
    case .binaryFileInPatch:
      String(
        localized: "Compare the files themselves to see how they differ.",
        bundle: .module, comment: "Alert: what to do about a file that a patch shows no lines of.")
    case .undecodableImage:
      String(
        localized: "The file may be damaged or incomplete. Open it in the app that made it.",
        bundle: .module, comment: "Alert: what to do about an image that cannot be decoded.")
    case .imageMergeWithoutResult:
      String(
        localized:
          "Git names the file to save the chosen image to. To see how two images differ, compare them.",
        bundle: .module,
        comment: "Alert: what to do with images chosen to merge in the welcome window.")
    case .noConflictMarkers:
      String(
        localized: "Its conflicts are resolved already, or it never had any.", bundle: .module,
        comment: "Alert: why a file to resolve holds no conflict markers.")
    case .malformedConflictMarkers(_, let error):
      Self.reason(error) + " "
        + String(
          localized: "Fix the markers in a text editor.", bundle: .module,
          comment: "Alert: what to do about broken conflict markers.")
    }
  }

  /// What is wrong with conflict markers, with the line where it shows.
  private static func reason(_ error: ConflictMarkupError) -> String {
    let line = error.line
    return switch error.problem {
    case .unclosedConflict:
      String(
        localized: "The conflict at line \(line) has no line >>>>>>> after it.", bundle: .module,
        comment: "Alert: broken conflict markers, a conflict that never closes.")
    case .missingSeparator:
      String(
        localized: "Line \(line) closes a conflict that has no line =======.", bundle: .module,
        comment: "Alert: broken conflict markers, a conflict without its separator.")
    case .nestedConflict:
      String(
        localized: "Line \(line) opens a conflict within a conflict.", bundle: .module,
        comment: "Alert: broken conflict markers, a conflict opened twice.")
    case .misplacedBase:
      String(
        localized: "Line \(line) is a line ||||||| after ======= or a second one in a conflict.",
        bundle: .module, comment: "Alert: broken conflict markers, a base marker out of place.")
    case .repeatedSeparator:
      String(
        localized: "Line \(line) is a second line ======= in a conflict.", bundle: .module,
        comment: "Alert: broken conflict markers, a separator twice in one conflict.")
    case .baseInSomeConflicts:
      String(
        localized:
          "The conflict at line \(line) has a base section where the first has none, or none where it has one.",
        bundle: .module,
        comment: "Alert: broken conflict markers, base sections in only some conflicts.")
    }
  }
}
