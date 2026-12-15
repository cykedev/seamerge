import FolderCompare
import Foundation
import GitSupport
import SessionStorage

/// What a window makes of the copy of a patch: its title, and the files it lists.
extension PatchCopy {
  /// The title of a window that shows the patch: the name of its file, or Patch.
  var title: String {
    fileName
      ?? String(
        localized: "Patch", bundle: .module,
        comment: "The title of a window that shows a patch read from standard input.")
  }

  /// The file of the patch at `index` as a file of a window that compares several, numbered in
  /// the order of the patch.
  func collectedFile(at index: Int) -> CollectedFile {
    let file = files[index]
    return CollectedFile(
      old: file.old, new: file.new,
      difftool: DifftoolContext(
        path: file.path, filePosition: FilePosition(number: index + 1, count: files.count)))
  }
}
