import ByteCompare
import Foundation
import GitSupport
import MergeModel
import TextIO
import os

/// The bytes of the two files of a comparison, with how they differ: of files that are neither text
/// nor images, or of any others that the user wants to see so.
struct HexSides: Sendable {
  /// What the files are, which tells how else a window can show them.
  enum Contents: Sendable {
    /// Neither text nor images, or not both the same.
    case binary

    /// Images.
    case images

    /// Text in UTF-8 but for NUL bytes, of which `counts` tells how many the old and the new file
    /// have, `nil` for a missing one.
    case textWithNULBytes(counts: [Int?])

    /// The text whose lines the window holds, copied changes included; its lines begin at these
    /// offsets.
    case lines(LineOffsets)
  }

  /// Compares the bytes of the old and the new file, lined up as told, and calls the function given
  /// with the percents of the work that it has done.
  typealias Comparing =
    @Sendable (ByteSource, ByteSource, ByteAlignment, @escaping @Sendable (Int) -> Void)
    async throws -> ByteComparison

  /// Compares the bytes as the app does.
  static let standardComparing: Comparing = { old, new, alignment, report in
    try await ByteComparison.compare(old, new, alignment: alignment, reporting: report)
  }

  /// The bytes of the older file, A, or `nil` if the file is missing.
  let old: ByteSource?

  /// The bytes of the newer file, B, or `nil` if the file is missing.
  let new: ByteSource?

  /// How the bytes differ; those of a new or a deleted file differ all from none.
  let comparison: ByteComparison

  /// The rows in which the bytes show, with the old file on the left.
  let layouts: HexLayouts

  /// What the file system told of the old and the new file as they were read, `nil` for a missing
  /// one and for bytes that the window holds.
  let states: [FileState?]

  /// What the files are.
  let contents: Contents

  /// The bytes `old` and `new` of files of `contents`, which differ as `comparison` tells, of files
  /// in `states`.
  init(
    old: ByteSource?, new: ByteSource?, comparison: ByteComparison,
    states: [FileState?] = [nil, nil], contents: Contents = .binary
  ) {
    self.states = states
    self.contents = contents
    self.old = old
    self.new = new
    self.comparison = comparison
    layouts = HexLayouts(comparison)
  }

  /// Whether the window holds the lines of the files.
  var holdsLines: Bool {
    if case .lines = contents { true } else { false }
  }

  /// The bytes of `side`, or `nil` if its file is missing.
  subscript(side: Side) -> ByteSource? {
    side == .a ? old : new
  }

  /// The length of the file of `side` in bytes, or `nil` if it is missing.
  func byteCount(of side: Side) -> Int? {
    self[side]?.count
  }

  /// Whether the files `old` and `new` are on disk as they were read, as far as the file system
  /// tells without reading them.
  func areCurrent(old: SessionFile, new: SessionFile) -> Bool {
    states == Self.states(old: old, new: new)
  }

  /// Whether one of the files is too large to look for inserted bytes in, so that the bytes are
  /// compared by offset, whatever the window asks for.
  var areTooLargeToAlign: Bool {
    !ByteComparison.Limits.standard.allowAligning(comparison.oldCount, comparison.newCount)
  }

  /// Whether the bytes line up as `alignment` says, as far as the files allow it.
  func areLinedUp(as alignment: ByteAlignment) -> Bool {
    comparison.alignment == alignment || areTooLargeToAlign
  }

  /// A side whose file is the one that it was in `states`, so that its offsets still tell where a
  /// place of that time lies: `preferred`, or else the other one, or `nil` if both changed since.
  func unchangedSide(since states: [FileState?], preferring preferred: Side) -> Side? {
    let unchanged = zip(Side.allCases, zip(self.states, states)).filter { $1.0 == $1.1 }.map(\.0)
    return unchanged.contains(preferred) ? preferred : unchanged.first
  }

  /// What the file system tells of `old` and `new` now; nothing of the missing side of a new or a
  /// deleted file, whose device changes all the time, nor of bytes that lie in no file.
  private static func states(old: SessionFile, new: SessionFile) -> [FileState?] {
    [old, new].map { file in
      file.contents != nil || FileOrigin(url: file.url) == .missing
        ? nil : FileState(of: file.url)
    }
  }

  /// How often files that another app writes to are compared anew before the window gives up.
  private static let maximumAttemptCount = 3

  /// Reads `old` and `new` and compares their bytes, lined up as `alignment` says, with `compare`,
  /// away from the main actor; calls `report` with the percents of the work that is done, at first
  /// with none, so that whoever waits knows that bytes are compared.
  ///
  /// The files hold `contents`; without, they are no images, and whether they are text but for
  /// their NUL bytes is found out.
  ///
  /// Files that change meanwhile are compared anew.
  ///
  /// - Throws: ``SessionLoadingError`` if a file cannot be read or goes on changing, or
  ///   `CancellationError` if the task is cancelled, which ends the comparison within
  ///   milliseconds.
  @concurrent
  static func read(
    old: SessionFile, new: SessionFile, holding contents: Contents? = nil,
    alignment: ByteAlignment = .insertedBytes, comparing compare: Comparing = standardComparing,
    reporting report: @escaping @Sendable (Int) -> Void = { _ in }
  ) async throws -> HexSides {
    for _ in 1...maximumAttemptCount {
      // Also for a new attempt, which has all of its work before it: the progress falls back rather
      // than stand still for as long as the attempt before took.
      report(0)
      // Before the files are read, so that a change meanwhile makes them other ones.
      let states = states(old: old, new: new)
      let (oldBytes, newBytes) = (try bytes(of: old), try bytes(of: new))
      do {
        let comparison = try await compare(
          oldBytes ?? ByteSource(Data()), newBytes ?? ByteSource(Data()), alignment, report)
        return HexSides(
          old: oldBytes, new: newBytes, comparison: comparison, states: states,
          contents: contents ?? Self.contents(old: old, new: new))
      } catch ByteCompareError.changedWhileReading {
        continue
      } catch let error as ByteCompareError {
        logger.error("Cannot compare bytes: \(String(describing: error), privacy: .public)")
        throw SessionLoadingError.comparisonFailed
      }
    }
    throw SessionLoadingError.filesKeepChanging
  }

  /// The sides that ``read(old:new:holding:alignment:comparing:reporting:)`` gives, or why there are
  /// none; a comparison that was cancelled failed, though no one asks any more.
  static func reading(
    old: SessionFile, new: SessionFile, comparing compare: @escaping Comparing = standardComparing,
    reporting report: @escaping @Sendable (Int) -> Void
  ) async -> Result<HexSides, SessionLoadingError> {
    do {
      return .success(try await read(old: old, new: new, comparing: compare, reporting: report))
    } catch {
      return .failure(error as? SessionLoadingError ?? .comparisonFailed)
    }
  }

  /// Compares the bytes that `session`, a comparison of text, holds of its files, which are those
  /// that the window would save, as ``read(old:new:holding:alignment:comparing:reporting:)`` does.
  @concurrent
  static func read(
    linesOf session: Session, alignment: ByteAlignment, comparing compare: Comparing,
    reporting report: @escaping @Sendable (Int) -> Void
  ) async throws -> HexSides {
    let files = session.inputs
    return try await read(
      old: held(files.a), new: held(files.b), holding: .lines(await LineOffsets(session)),
      alignment: alignment, comparing: compare, reporting: report)
  }

  /// `file` of a comparison as one whose bytes the window holds, or the missing side of a new or a
  /// deleted file.
  private static func held(_ file: SourceFile) -> SessionFile {
    if let url = file.url, FileOrigin(url: url) == .missing {
      return SessionFile(url: url, label: file.label)
    }
    return SessionFile(
      url: file.url ?? URL(filePath: file.label), label: file.label, contents: file.bytes)
  }

  /// Whether `old` and `new`, which are neither text nor images, are text but for NUL bytes.
  private static func contents(old: SessionFile, new: SessionFile) -> Contents {
    var counts: [Int?] = []
    for file in [old, new] {
      guard file.contents != nil || FileOrigin(url: file.url) != .missing else {
        counts.append(nil)
        continue
      }
      do {
        let bytes = try file.contents ?? Data(contentsOf: file.url, options: .mappedIfSafe)
        guard let count = LoadedFile.nulByteCount(inTextOf: bytes) else { return .binary }
        counts.append(count)
      } catch {
        // The bytes were read a moment ago; the window says so once it can no longer read them.
        return .binary
      }
    }
    return .textWithNULBytes(counts: counts)
  }

  /// The bytes of `file`, or `nil` for the missing side of a new or a deleted file.
  private static func bytes(of file: SessionFile) throws(SessionLoadingError) -> ByteSource? {
    if let contents = file.contents { return ByteSource(contents) }
    guard FileOrigin(url: file.url) != .missing else { return nil }
    do {
      return try ByteSource(contentsOf: file.url)
    } catch {
      logger.error(
        "Cannot read \(file.url.path(percentEncoded: false)): \(String(describing: error))")
      throw .unreadableFile(file.url)
    }
  }

  private static let logger = Logger(category: "SeamergeUI")
}
