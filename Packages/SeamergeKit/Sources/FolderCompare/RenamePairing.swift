import Foundation

/// Joins a deleted file and an added file of a list that are one file under two paths into a
/// renamed file.
///
/// No file goes: each deleted and each added file that a rename names becomes part of exactly
/// one renamed file, and every other file stays as it is.
enum RenamePairing {
  /// A file that moved: the path of its deleted side, and of its added one.
  struct Rename: Sendable, Hashable {
    /// The path the file had, as the deleted file of the list.
    let from: String

    /// The path the file has, as the added file of the list.
    let to: String
  }

  /// `files`, in the order of the list, with the deleted file at the old path and the added file
  /// at the new path of each of `renames` replaced by one renamed file at the new path.
  ///
  /// Paths match in the form `key` gives them. A rename is left out where its old path is no
  /// deleted file of the list or its new path no added file, and where an earlier rename took
  /// either already.
  static func pairing(
    _ renames: [Rename], in files: [CollectedFile], key: (String) -> String
  ) -> [CollectedFile] {
    guard !renames.isEmpty else { return files }
    var deleted: [String: Int] = [:]
    var added: [String: Int] = [:]
    for (index, file) in files.enumerated() {
      switch file.change {
      case .deleted: deleted[key(file.path)] = index
      case .added: added[key(file.path)] = index
      default: break
      }
    }
    var taken = Set<Int>()
    var moved: [CollectedFile] = []
    for rename in renames {
      guard let from = deleted[key(rename.from)], let to = added[key(rename.to)],
        !taken.contains(from), !taken.contains(to)
      else { continue }
      taken.formUnion([from, to])
      moved.append(CollectedFile(movedFrom: files[from], to: files[to]))
    }
    guard !moved.isEmpty else { return files }
    let kept = files.indices.lazy.filter { !taken.contains($0) }.map { files[$0] }
    return FileCollection.merging(moved.sorted { $0.precedes($1) }, into: Array(kept))
  }
}
