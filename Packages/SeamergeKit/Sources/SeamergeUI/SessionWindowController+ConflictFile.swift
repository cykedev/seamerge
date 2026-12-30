import AppKit
import MergeModel
import TextBasics
import os

/// The file with conflict markers that a merge came from: read anew when another app changes it.
extension SessionWindowController {
  /// Compares `sides`, which `file` holds now, in place of those the window shows, keeping each
  /// decision that belongs to the same block without doubt, and writes the result in `format` from
  /// now on, as one step of undo; tells whether it did, which it asks about first if more than
  /// `count` decisions would be lost.
  func reloadSides(
    _ sides: ConflictFile, of file: URL, format: ResultFormat?, discardingUnasked count: Int
  ) async -> Bool {
    guard let reloaded = await comparison(of: sides) else { return false }
    return await replaceSession(with: reloaded, format: format) { discardedCount, window in
      if discardedCount <= count { return true }
      return await self.prompts.confirmReloading(
        file.lastPathComponent, discarding: discardedCount, in: window)
    }
  }

  /// The comparison of `sides`, those of the file with conflict markers now, as the window
  /// compares them, or `nil` if they cannot be compared.
  func comparison(of sides: ConflictFile) async -> Session? {
    let session = presentation.changes.session
    let side = { (bytes: Data, role: Role) in
      SourceFile(bytes: bytes, label: session.inputs[role]?.label ?? "")
    }
    let inputs = Session.Inputs(
      base: sides.base.map { side($0, .base) }, a: side(sides.a, .a), b: side(sides.b, .b))
    return await compare(inputs, as: session)
  }

  /// The sides of the file with conflict markers that holds `bytes`, read away from the main
  /// actor.
  @concurrent
  static func sides(of bytes: Data) async -> Result<ConflictFile, ConflictFileError> {
    do throws(ConflictFileError) {
      return .success(try ConflictFile(bytes: bytes))
    } catch {
      return .failure(error)
    }
  }
}
