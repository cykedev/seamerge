import Darwin
import Foundation
import MergeModel

/// The files of the folders of `git difftool --dir-diff` that the helper opened before it handed
/// the folders over, and that may therefore be copied to where other programs can read them.
///
/// The app reads the folders itself, and again whenever something changes there. By then a link
/// may lead to a file that nobody checked, as a repository may name any folder as its working
/// tree, and a file that the helper passed over, since the other folder had one at its place, may
/// be the only one left. So a file counts only where the helper named it.
struct CheckedFiles: Sendable {
  /// The paths of the files, without links.
  private let paths: Set<String>

  /// The files at `urls`, their paths without links but those of macOS itself.
  init(_ urls: [URL]) {
    paths = Set(urls.map { $0.resolvingSystemLinks.path(percentEncoded: false) })
  }

  /// Where to open the file at `url`, without following a link, or `nil` if the helper did not
  /// check it.
  func place(of url: URL) -> URL? {
    // Git may spell the path of a file otherwise than the file system does.
    guard let real = realpath(url.path(percentEncoded: false), nil) else { return nil }
    defer { free(real) }
    let realPath = String(cString: real)
    return paths.contains(realPath) ? URL(filePath: realPath) : nil
  }
}
