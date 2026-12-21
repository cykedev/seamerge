import Foundation
import GitSupport
import MergeModel

extension CollectedFile {
  /// The file as Git handed it over, or, where its later side is the file at another path in
  /// the working tree `workingTree` and nothing is left at its own path, the working copy of a
  /// file that moved there from its path.
  ///
  /// `git difftool` names a file that moved by the path it had, and hands over its later side as
  /// the file of the working tree where that holds the same bytes, as it does for a file renamed
  /// in the index: the path of that file is the path the file moved to. Only a working tree that
  /// is the top of a repository counts, so that a folder a tool ran in names no path. A file
  /// still at the path Git names did not move: it is the side of `git difftool --no-index`
  /// between two folders, or the source of a copy; a path that differs only in case and leads
  /// to the file itself is no other file.
  func movedInWorkingTree(_ workingTree: URL) -> CollectedFile {
    guard change == .modified else { return self }
    let top = Self.canonicalPath(of: workingTree)
    let prefix = top.hasSuffix("/") ? top : top + "/"
    let newPath = Self.canonicalPath(of: new.url)
    guard newPath.hasPrefix(prefix),
      FileManager.default.fileExists(atPath: prefix + ".git")
    else { return self }
    let path = String(newPath.dropFirst(prefix.count))
    guard
      path.precomposedStringWithCanonicalMapping
        != self.path.precomposedStringWithCanonicalMapping,
      !Self.holdsAnotherFile(at: prefix + self.path, than: newPath)
    else { return self }
    var difftool = difftool
    difftool.path = path
    difftool.rightRole = .workingCopy
    return CollectedFile(
      old: old, new: SessionFile(url: new.url, label: path), difftool: difftool,
      change: .renamed(from: self.path))
  }

  /// Whether a file other than the one at `otherPath` lies at `path`.
  ///
  /// On a file system that tells no names apart by case, the old path of a file renamed only in
  /// case leads to the file itself.
  private static func holdsAnotherFile(at path: String, than otherPath: String) -> Bool {
    var status = stat()
    guard lstat(path, &status) == 0 else { return errno != ENOENT && errno != ENOTDIR }
    var other = stat()
    guard lstat(otherPath, &other) == 0 else { return true }
    return status.st_dev != other.st_dev || status.st_ino != other.st_ino
  }

  private static func canonicalPath(of url: URL) -> String {
    url.standardizedFileURL.resolvingSymlinksInPath().path(percentEncoded: false)
  }
}
