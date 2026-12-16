public import Foundation
import MergeModel
public import SessionStorage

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
        localized: "Seamerge works with text. Use the app that made the file instead.",
        bundle: .module, comment: "Alert: what to do with a binary file.")
    case .filesTooLarge:
      String(
        localized: "Quit other apps to free memory, then try again.",
        bundle: .module, comment: "Alert: what to do when the files of a session are too large.")
    case .comparisonFailed:
      String(
        localized: "Try again. If it fails again, use another tool for these files.",
        bundle: .module, comment: "Alert: what to do when the comparison of the files failed.")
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
    }
  }
}
