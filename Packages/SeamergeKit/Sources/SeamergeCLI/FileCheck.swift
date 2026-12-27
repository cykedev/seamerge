import Foundation
import os

/// Turns the paths on the command line into absolute file URLs and checks them before the app
/// opens them.
enum FileCheck {
  /// The file `path` names, read relative to `directory` unless it is absolute.
  private static func fileURL(for path: String, in directory: URL) -> URL {
    URL(filePath: path, directoryHint: .notDirectory, relativeTo: directory).standardizedFileURL
  }

  /// The file `path` names, after checking that it can be read.
  ///
  /// - Parameter option: The option that names the file, or `nil` for a file named on its own.
  /// - Throws: ``CommandError`` if the path is empty or does not name a readable file.
  static func readableFile(
    _ path: String, option: Option?, in directory: URL
  ) throws(CommandError) -> URL {
    guard !path.isEmpty else { throw .emptyFileName(option: option?.rawValue) }
    let url = fileURL(for: path, in: directory)
    let filePath = url.path(percentEncoded: false)
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: filePath, isDirectory: &isDirectory) else {
      throw .fileNotFound(path: filePath)
    }
    guard !isDirectory.boolValue else { throw .folderInsteadOfFile(path: filePath) }
    guard FileManager.default.isReadableFile(atPath: filePath) else {
      throw .fileNotReadable(path: filePath)
    }
    return url
  }

  /// The file `path` names, after checking that the app can read it in its own process: a
  /// readable regular file, or `/dev/null` for a side that does not exist.
  ///
  /// A pipe, such as `<(git show main:a.txt)` gives, a device and a descriptor in `/dev/fd` are
  /// refused: the app opens the path in its own process, where it names something else or
  /// nothing.
  ///
  /// - Parameter option: The option that names the file, or `nil` for a file named on its own.
  /// - Throws: ``CommandError`` if the path is empty or does not name such a file.
  static func fileForTheApp(
    _ path: String, option: Option?, in directory: URL
  ) throws(CommandError) -> URL {
    let url = try readableFile(path, option: option, in: directory)
    let filePath = url.path(percentEncoded: false)
    guard filePath != "/dev/null" else { return url }
    var status = stat()
    guard stat(filePath, &status) == 0 else { throw .fileNotReadable(path: filePath) }
    guard status.st_mode & S_IFMT == S_IFREG,
      !url.resolvingSymlinksInPath().path(percentEncoded: false).hasPrefix("/dev/")
    else { throw .notARegularFile(path: filePath) }
    return url
  }

  /// The common ancestor of a merge, or `nil` if there is none.
  ///
  /// A base that is left out, empty or names a file that does not exist means a merge without a
  /// common ancestor.
  ///
  /// - Throws: ``CommandError`` if the base exists but cannot be read.
  static func base(_ path: String?, in directory: URL) throws(CommandError) -> URL? {
    guard let path, !path.isEmpty else { return nil }
    let url = fileURL(for: path, in: directory)
    guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
      Logger.seamergeCLI.info("The base does not exist; merging without a base")
      return nil
    }
    return try fileForTheApp(path, option: .base, in: directory)
  }

  /// The file the result of a merge is saved to, after checking that its folder exists.
  ///
  /// The file itself need not exist; the app creates it when the merge is saved.
  ///
  /// - Throws: ``CommandError`` if the path is empty, names a folder, or its folder does not exist.
  static func outputFile(_ path: String, in directory: URL) throws(CommandError) -> URL {
    guard !path.isEmpty else { throw .emptyFileName(option: Option.output.rawValue) }
    let url = fileURL(for: path, in: directory)
    let filePath = url.path(percentEncoded: false)
    var isDirectory: ObjCBool = false
    if FileManager.default.fileExists(atPath: filePath, isDirectory: &isDirectory) {
      guard !isDirectory.boolValue else { throw .folderInsteadOfFile(path: filePath) }
      return url
    }
    let folder = url.deletingLastPathComponent().path(percentEncoded: false)
    guard FileManager.default.fileExists(atPath: folder, isDirectory: &isDirectory),
      isDirectory.boolValue
    else { throw .outputFolderNotFound(path: filePath) }
    return url
  }
}

extension FileCheck {
  /// The two folders `left` and `right` name, or `nil` if neither names a folder, as for a
  /// comparison of two files.
  ///
  /// - Throws: ``CommandError`` if only one of them names a folder, or a folder cannot be read.
  static func folders(
    _ left: String, _ right: String, in directory: URL
  ) throws(CommandError) -> (left: URL, right: URL)? {
    guard !left.isEmpty, !right.isEmpty else { return nil }
    let urls = [left, right].map { fileURL(for: $0, in: directory) }
    let isFolder = urls.map { url in
      var isDirectory: ObjCBool = false
      return FileManager.default.fileExists(
        atPath: url.path(percentEncoded: false), isDirectory: &isDirectory)
        && isDirectory.boolValue
    }
    switch (isFolder[0], isFolder[1]) {
    case (true, true):
      for url in urls where !canList(url) {
        throw .fileNotReadable(path: url.path(percentEncoded: false))
      }
      return (urls[0], urls[1])
    case (false, false): return nil
    case (true, false): throw .folderInsteadOfFile(path: urls[0].path(percentEncoded: false))
    case (false, true): throw .folderInsteadOfFile(path: urls[1].path(percentEncoded: false))
    }
  }

  /// Whether the folder at `url` can be read: some protections let a folder be looked up, but
  /// not read.
  private static func canList(_ url: URL) -> Bool {
    guard let folder = opendir(url.path(percentEncoded: false)) else { return false }
    defer { closedir(folder) }
    errno = 0
    return readdir(folder) != nil || errno == 0
  }
}

// The app may read files that the program which runs the command may not, and it copies some of
// those it is told to compare into its caches, where every program can read them. So for these
// files the command opens each one itself, and hands over the path it opened, without a link that
// could lead elsewhere once the app opens it in turn. Only /etc, /tmp and /var stay as the user
// knows them, without the /private that these links of macOS lead into: no program can change
// them, and the app expects them.
extension FileCheck {
  /// The file at `url` by its path without links, after opening it there.
  ///
  /// - Throws: ``CommandError/fileNotReadable(path:)`` if the file cannot be opened.
  static func linkFreeFile(_ url: URL) throws(CommandError) -> URL {
    let path = url.path(percentEncoded: false)
    guard let real = realPath(of: path), canOpen(real) else { throw .fileNotReadable(path: path) }
    return URL(filePath: real, directoryHint: .notDirectory).standardizedFileURL
  }

  /// The most files of one folder that the app is told of: it asks Git which files moved for no
  /// more deleted or added files than that.
  static let checkedFileLimit = 1000

  /// The folders of a directory diff at `left` and `right` by their paths without links, along
  /// with the files that may have moved, after opening each of them: those that only one of the
  /// folders has, or that a link which only one has leads to; `nil` in place of the files if a
  /// folder has more than ``checkedFileLimit`` of them.
  ///
  /// Git links files of the working tree, and a repository may name any folder as its working
  /// tree. Git fills these folders with the files that differ, each of which it could read, so
  /// one that cannot be read is not from Git. A link that leads to no file stays for the app to
  /// show. A file that both folders have is not opened: the app copies none that is not named
  /// here, and the working tree may lie on a slow volume.
  ///
  /// - Throws: ``CommandError/fileNotReadable(path:)`` for the first folder or file that may have
  ///   moved that cannot be read.
  static func foldersOfGit(
    _ left: URL, _ right: URL
  ) throws(CommandError) -> (folders: (left: URL, right: URL), checkedFiles: [URL]?) {
    let (leftPath, rightPath) = (try linkFreePath(of: left), try linkFreePath(of: right))
    let leftFiles = try checkedFiles(in: leftPath, missingFrom: rightPath)
    let rightFiles = try checkedFiles(in: rightPath, missingFrom: leftPath)
    let folder = { URL(filePath: $0, directoryHint: .isDirectory).standardizedFileURL }
    let hasTooMany = max(leftFiles.count, rightFiles.count) > checkedFileLimit
    let files = (leftFiles + rightFiles).map {
      URL(filePath: $0, directoryHint: .notDirectory).standardizedFileURL
    }
    return ((folder(leftPath), folder(rightPath)), hasTooMany ? nil : files)
  }

  private static func linkFreePath(of url: URL) throws(CommandError) -> String {
    let path = url.path(percentEncoded: false)
    guard let real = realPath(of: path) else { throw .fileNotReadable(path: path) }
    return real
  }

  /// Opens each file in the folder at `folder`, or that a link in it leads to, at whose place
  /// `otherFolder` has no file, and returns the paths of these files, without links.
  private static func checkedFiles(
    in folder: String, missingFrom otherFolder: String
  ) throws(CommandError) -> [String] {
    var unreadablePath: String?
    let entries = FileManager.default.enumerator(
      at: URL(filePath: folder, directoryHint: .isDirectory), includingPropertiesForKeys: nil,
      options: .producesRelativePathURLs,
      errorHandler: { entry, _ in
        unreadablePath = entry.path(percentEncoded: false)
        return false
      })
    guard let entries else { throw .fileNotReadable(path: folder) }
    var files: [String] = []
    while unreadablePath == nil, let entry = entries.nextObject() as? URL {
      guard !hasFile(at: otherFolder + "/" + entry.relativePath) else { continue }
      switch checkedFile(at: folder + "/" + entry.relativePath) {
      case .file(let path): files.append(path)
      case .noFile: break
      case .unreadable(let path): unreadablePath = path
      }
    }
    if let unreadablePath { throw .fileNotReadable(path: unreadablePath) }
    return files
  }

  /// What the check of an entry of a folder found.
  private enum CheckedEntry {
    /// A file that can be opened, at the path given, which holds no link: the entry itself, or
    /// what it leads to as a link.
    case file(path: String)

    /// No file, such as a folder or a link that leads nowhere.
    case noFile

    /// A file that cannot be opened.
    case unreadable(path: String)
  }

  /// Opens the file at `path`, or the one that a link there leads to.
  private static func checkedFile(at path: String) -> CheckedEntry {
    var status = stat()
    guard let real = realPath(of: path), lstat(real, &status) == 0 else {
      return isAbsence(errno) ? .noFile : .unreadable(path: path)
    }
    guard status.st_mode & S_IFMT == S_IFREG else { return .noFile }
    return canOpen(real) ? .file(path: real) : .unreadable(path: real)
  }

  /// Whether something other than a folder is at `path`.
  private static func hasFile(at path: String) -> Bool {
    var status = stat()
    return lstat(path, &status) == 0 && status.st_mode & S_IFMT != S_IFDIR
  }

  /// Whether `code`, the error number of a lookup, says that nothing is there.
  private static func isAbsence(_ code: Int32) -> Bool {
    code == ENOENT || code == ENOTDIR || code == ELOOP
  }

  /// Whether the file at `path`, which holds no link, can be opened for reading.
  private static func canOpen(_ path: String) -> Bool {
    let descriptor = open(path, O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
    guard descriptor >= 0 else { return false }
    close(descriptor)
    return true
  }

  /// `path` with every link in it resolved, or `nil`, with the reason in `errno`, if it leads
  /// nowhere.
  private static func realPath(of path: String) -> String? {
    guard let real = realpath(path, nil) else { return nil }
    defer { free(real) }
    return String(cString: real)
  }
}
