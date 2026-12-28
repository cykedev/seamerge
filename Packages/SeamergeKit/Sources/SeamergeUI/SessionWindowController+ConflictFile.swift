import AppKit
import MergeModel
import TextBasics
import os

/// The file with conflict markers that a merge came from: read anew when another app changes it.
extension SessionWindowController {
  /// Compares `sides`, which `file` holds now, in place of those the window shows, keeping each
  /// decision that belongs to the same block without doubt, and writes the result in `format` from
  /// now on, as one step of undo; tells whether it did, which it asks about first if decisions
  /// would be lost.
  func reloadSides(
    _ sides: ConflictFile, of file: URL, format: ResultFormat?
  ) async -> Bool {
    let session = presentation.changes.session
    let side = { (bytes: Data, role: Role) in
      SourceFile(bytes: bytes, label: session.inputs[role]?.label ?? "")
    }
    let inputs = Session.Inputs(
      base: sides.base.map { side($0, .base) }, a: side(sides.a, .a), b: side(sides.b, .b))
    guard let reloaded = await compare(inputs, as: session) else { return false }
    return await replaceSession(with: reloaded, format: format) { count, window in
      await self.prompts.confirmReloading(file.lastPathComponent, discarding: count, in: window)
    }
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
