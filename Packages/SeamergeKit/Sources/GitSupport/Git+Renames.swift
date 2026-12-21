public import Foundation

extension Git {
  /// A file that Git takes for moved: its path in the earlier folder and in the later one.
  public struct Rename: Sendable, Hashable {
    /// The path of the file in the earlier folder.
    public var oldPath: String

    /// The path of the file in the later folder.
    public var newPath: String

    /// Creates a rename of the file at `oldPath` to `newPath`.
    public init(oldPath: String, newPath: String) {
      self.oldPath = oldPath
      self.newPath = newPath
    }
  }

  /// The files of the folder `old` that Git takes for moved to another path in the folder `new`,
  /// as `git diff --no-index -M` finds them, with their paths relative to the two folders.
  ///
  /// Both folders lie in the same folder, in which the command runs. It reads no configuration,
  /// neither that of the user or the system nor that of a repository around the folders, and no
  /// variable of Git from the environment: so it runs no filter, external diff or text
  /// conversion that a configuration names, and the files pair by their bytes alone, the same
  /// way on every Mac. Git leaves out renames among more files than its limit allows, other than
  /// those of the same bytes.
  ///
  /// - Throws: ``GitError`` if `git` cannot be started, exceeds the time limit or fails.
  public func renames(from old: URL, to new: URL) throws(GitError) -> [Rename] {
    let parent = old.deletingLastPathComponent()
    let (oldName, newName) = (old.lastPathComponent, new.lastPathComponent)
    var isolated = environmentWithoutGit.merging(Self.guardingEnvironment, uniquingKeysWith: { $1 })
    isolated["GIT_CONFIG_NOSYSTEM"] = "1"
    isolated["GIT_CONFIG_GLOBAL"] = "/dev/null"
    isolated["GIT_ATTR_NOSYSTEM"] = "1"
    // Git looks for a repository in the folder it runs in and stops there, so that a repository
    // around the folders lends the command neither its configuration nor its attributes.
    isolated["GIT_CEILING_DIRECTORIES"] = parent.deletingLastPathComponent().path(
      percentEncoded: false)
    // `--no-index` ends with status 1 where the folders differ, as they do wherever a file moved.
    let output = try run(
      [
        "-c", "core.attributesFile=/dev/null", "diff", "--no-index", "--no-ext-diff",
        "--no-textconv", "--no-color", "-M", "--name-status", "-z", "--", oldName, newName,
      ], in: parent, environment: isolated, succeedingWith: [0, 1])
    return Self.renames(inNameStatus: output, oldFolder: oldName, newFolder: newName)
  }

  /// The renames in `output` of `git diff --name-status -z` between the folders named
  /// `oldFolder` and `newFolder`, with their paths relative to those folders.
  static func renames(inNameStatus output: Data, oldFolder: String, newFolder: String) -> [Rename] {
    let fields = output.split(separator: 0, omittingEmptySubsequences: false).map {
      String(decoding: $0, as: UTF8.self)
    }
    var renames: [Rename] = []
    var index = fields.startIndex
    while index < fields.endIndex, !fields[index].isEmpty {
      let status = fields[index]
      // Renames and copies name two paths, every other status one.
      let pathCount = status.hasPrefix("R") || status.hasPrefix("C") ? 2 : 1
      guard index + pathCount < fields.endIndex else { break }
      if status.hasPrefix("R"),
        let oldPath = relative(fields[index + 1], in: oldFolder),
        let newPath = relative(fields[index + 2], in: newFolder)
      {
        renames.append(Rename(oldPath: oldPath, newPath: newPath))
      }
      index += 1 + pathCount
    }
    return renames
  }

  private static func relative(_ path: String, in folder: String) -> String? {
    let prefix = folder + "/"
    guard path.hasPrefix(prefix) else { return nil }
    return String(path.dropFirst(prefix.count))
  }
}
