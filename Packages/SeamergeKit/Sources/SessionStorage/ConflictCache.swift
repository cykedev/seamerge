public import Foundation
import os

/// The folder where version 1.2.0 kept the sides of the files with conflict markers that its
/// windows merged.
///
/// Windows hold these sides in memory now, since other programs can read the folder. A copy went
/// with its window; those that a crash left behind go the next time the app starts.
public struct ConflictCache: Sendable {
  /// The folder that holds a folder for each copy.
  let folder: URL

  private static let logger = Logger(category: "SessionStorage")

  /// Names the cache in `folder`.
  public init(folder: URL) {
    self.folder = folder
  }

  /// The cache of the user: `Seamerge/Conflicts` in the caches folder.
  public static var standard: ConflictCache {
    let caches =
      FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    return ConflictCache(folder: caches.appending(path: "Seamerge/Conflicts"))
  }

  /// Removes the copies that were made before `date`; copies made since stay, as those of a
  /// window of version 1.2.0 that runs beside this one.
  @concurrent
  public func removeLeftovers(madeBefore date: Date) async {
    for error in FileManager.default.removeItems(in: folder, madeBefore: date) {
      Self.logger.error(
        "Cannot remove a leftover copy of the sides of a file: \(error, privacy: .public)")
    }
  }
}
