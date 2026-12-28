import Foundation

extension FileManager {
  /// Removes each item in `folder` that was made before `date`, as the copies of windows that a
  /// crash left behind; items made since stay, as those of a window that is open already.
  ///
  /// Nothing goes if `folder` or the folder around it is a link: both are folders that the app
  /// makes, and what a link in their place leads to is not the app's to remove. An item that is
  /// a link goes itself, never what it leads to.
  ///
  /// - Returns: The errors of the items that could not be removed.
  func removeItems(in folder: URL, madeBefore date: Date) -> [any Error] {
    // A link in place of `folder` itself is not listed, as Foundation does not follow it there.
    guard !isLink(at: folder.deletingLastPathComponent()) else { return [POSIXError(.ELOOP)] }
    let items: [URL]
    do {
      items = try contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])
    } catch {
      // A folder that was never made has nothing to remove.
      return []
    }
    var errors: [any Error] = []
    for item in items {
      do {
        let made = try item.resourceValues(forKeys: [.creationDateKey]).creationDate
        if made.map({ $0 < date }) ?? true {
          try removeItem(at: item)
        }
      } catch {
        errors.append(error)
      }
    }
    return errors
  }

  /// Whether a symbolic link is at `url`.
  private func isLink(at url: URL) -> Bool {
    // The path of a folder ends in a slash, which has the system look behind the link; this one
    // has none.
    var status = stat()
    return lstat(url.path, &status) == 0 && status.st_mode & S_IFMT == S_IFLNK
  }
}
