import Foundation
import GitSupport
public import MergeModel
import os

extension Session {
  /// Reads the files and merges them in the comparison mode `mode`, away from the main actor.
  ///
  /// - Throws: ``SessionLoadingError`` with the file that cannot be read or is not text, or why
  ///   the files cannot be compared.
  @concurrent
  public static func loadMerge(
    base: SessionFile?, a: SessionFile, b: SessionFile, mode: ComparisonMode
  ) async throws(SessionLoadingError) -> Session {
    let baseFile = try base.map(read)
    let (aFile, bFile) = (try read(a), try read(b))
    do {
      return try await merge(
        base: baseFile, a: aFile, b: bFile, options: ComparisonOptions(mode: mode))
    } catch {
      throw SessionLoadingError(error, files: Inputs(base: base, a: a, b: b))
    }
  }

  /// Reads the files and compares the older file `old` with the newer file `new` in the
  /// comparison mode `mode`, without the text that the enabled rules of `rules` match, away from
  /// the main actor; a file that is text but for its NUL bytes counts as text only if the
  /// comparison is `readingNULBytesAsText`.
  ///
  /// - Throws: ``SessionLoadingError`` with the file that cannot be read or is not text, or why
  ///   the files cannot be compared.
  @concurrent
  public static func loadDiff(
    old: SessionFile, new: SessionFile, mode: ComparisonMode, ignoring rules: [IgnoreRule] = [],
    readingNULBytesAsText readsNULBytes: Bool = false
  ) async throws(SessionLoadingError) -> Session {
    var (oldFile, newFile) = (try read(old), try read(new))
    if readsNULBytes {
      (oldFile, newFile) = (oldFile.readingNULBytesAsText, newFile.readingNULBytesAsText)
    }
    do {
      return try await diff(old: oldFile, new: newFile, mode: mode, ignoring: rules)
    } catch {
      throw SessionLoadingError(error, files: Inputs(a: old, b: new))
    }
  }

  /// Reads `files`, each in its role, away from the main actor.
  ///
  /// - Throws: ``SessionLoadingError`` with the first file that cannot be read or is not text.
  @concurrent
  static func read(
    _ files: Inputs<SessionFile>
  ) async throws(SessionLoadingError) -> Inputs<SourceFile> {
    try files.mapValues { file throws(SessionLoadingError) in
      let source = try Self.read(file)
      guard !source.isBinary else { throw .binaryFile(file.url) }
      return source
    }
  }

  /// Reads `file`; `/dev/null`, the missing side of a new or a deleted file, is empty, since it
  /// cannot be mapped like a file.
  ///
  /// The side of a patch comes with the file read from it, and a side that lies in no file of its
  /// own with its bytes, which are not copied.
  ///
  /// - Throws: ``SessionLoadingError/binaryFileInPatch(_:)`` for a side of a patch that holds no
  ///   lines, ``SessionLoadingError/unreadableFile(_:)`` for a file that cannot be read.
  private static func read(_ file: SessionFile) throws(SessionLoadingError) -> SourceFile {
    if let side = file.patchSide {
      guard !side.isBinary else { throw .binaryFileInPatch(file.url) }
      return try read(SessionFile(url: file.url, label: file.label)).holding(side)
    }
    if let contents = file.contents {
      return SourceFile(bytes: contents, label: file.label)
    }
    if FileOrigin(url: file.url) == .missing {
      return SourceFile(bytes: Data(), label: file.label, url: file.url)
    }
    do {
      return try SourceFile(contentsOf: file.url, label: file.label)
    } catch {
      loadingLogger.error(
        "Cannot read \(file.url.path(percentEncoded: false)): \(String(describing: error))")
      throw .unreadableFile(file.url)
    }
  }
}

private let loadingLogger = Logger(category: "SeamergeUI")
