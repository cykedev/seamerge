import Foundation
import os

extension FileComparison {
  /// The largest file that is looked at for conflict markers, in bytes: the largest input a
  /// comparison takes.
  static let largestFileWithConflicts = Int(Int32.max)

  /// How long the look at a file may take before the file counts as one without markers, as on
  /// a slow network volume.
  ///
  /// The user drops the file and sees nothing until the look ends; past this time, the file
  /// goes the way any file goes rather than keep them waiting. A small file is always looked at
  /// whole, as ``ConflictMarkerProbe/holdsConflict(in:endingWhen:)`` says.
  static let longestLookForConflicts = Duration.milliseconds(500)

  private static let logger = Logger(category: "SeamergeUI")

  /// The resolution of the conflicts in the file at `url`, as one file taken alone opens it, if
  /// the file holds a whole conflict; `nil` for any other file, which then goes the way it
  /// always went.
  ///
  /// The file is read away from the main actor, in pieces and only up to the end of its first
  /// whole conflict, as ``ConflictMarkerProbe`` describes. A file larger than
  /// ``largestFileWithConflicts``, a folder, a file that cannot be read, and a look that goes
  /// on while `isOver` says it is over count as files without conflicts; without `isOver`, a
  /// look is over once it is cancelled or has taken ``longestLookForConflicts``. Whether the
  /// markers after the first conflict are whole as well, reading the sides finds out.
  @concurrent
  static func resolvingConflicts(
    inFileAt url: URL, endingWhen isOver: (@Sendable () -> Bool)? = nil
  ) async -> FileComparison? {
    let deadline = ContinuousClock.now + longestLookForConflicts
    let isOver = isOver ?? { Task.isCancelled || ContinuousClock.now >= deadline }
    do {
      let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
      guard values.isRegularFile == true, let size = values.fileSize,
        size <= largestFileWithConflicts,
        try ConflictMarkerProbe().holdsConflict(in: url, endingWhen: isOver)
      else { return nil }
    } catch {
      logger.notice("Cannot look for conflict markers: \(error, privacy: .public)")
      return nil
    }
    return FileComparison(resolvingConflictsIn: url)
  }
}
