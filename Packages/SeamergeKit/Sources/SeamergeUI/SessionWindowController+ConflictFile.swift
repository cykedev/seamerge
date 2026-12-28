import AppKit
import MergeModel
import TextBasics
import os

/// The file with conflict markers that a merge came from: read anew when another app changes it.
extension SessionWindowController {
  /// Asks, as for any result file, whether to keep the window's version or to reload the file
  /// with conflict markers if another app changed it, and on reload reads its markers anew: the
  /// sides they set apart replace those of the window, keeping each decision that belongs to the
  /// same block without doubt, as one step of undo.
  ///
  /// A file without conflicts any more, as after another app resolved them, offers to close the
  /// window, which then counts as saved, since there is nothing left to resolve; one whose
  /// markers are broken says so. Either way, a window kept open counts as unsaved, as does one
  /// whose user keeps the window's version: Save writes it over the file.
  ///
  /// Tells whether the user chose to reload, after which a save under way has nothing to write.
  @discardableResult
  func reloadChangedConflictFile() async -> Bool {
    guard var saving, let url = saving.url, let file = context.conflictFile, let window,
      let bytes = FileManager.default.contents(atPath: url.path(percentEncoded: false)),
      bytes != saving.diskBytes
    else { return false }
    saving.diskBytes = bytes
    saving.saved = nil
    self.saving = saving
    defer { stateDidChange() }
    let name = url.lastPathComponent
    guard await prompts.confirmReloadingChangedFile(name, in: window) else { return false }
    let sides: ConflictFile
    switch await Self.sides(of: bytes) {
    case .success(let read):
      sides = read
    case .failure(.noConflictMarkers):
      if await prompts.confirmClosingWithoutConflicts(name, in: window) {
        finish(.saved)
        close()
      }
      return true
    case .failure(let error):
      if case .malformedMarkers(let markup) = error {
        await prompts.reportFailedReading(
          SessionLoadingError.malformedConflictMarkers(url, markup), in: window)
      }
      return true
    }
    await reloadSides(sides, of: file)
    return true
  }

  /// Compares `sides`, which `file` holds now, in place of those the window shows, as one step
  /// of undo, after asking if decisions would be lost.
  private func reloadSides(_ sides: ConflictFile, of file: URL) async {
    let session = presentation.changes.session
    let side = { (bytes: Data, role: Role) in
      SourceFile(bytes: bytes, label: session.inputs[role]?.label ?? "")
    }
    let inputs = Session.Inputs(
      base: sides.base.map { side($0, .base) }, a: side(sides.a, .a), b: side(sides.b, .b))
    guard let reloaded = await compare(inputs, as: session) else { return }
    await replaceSession(with: reloaded) { count, window in
      await self.prompts.confirmReloading(file.lastPathComponent, discarding: count, in: window)
    }
  }

  /// The sides of the file with conflict markers that holds `bytes`, read away from the main
  /// actor.
  @concurrent
  private static func sides(of bytes: Data) async -> Result<ConflictFile, ConflictFileError> {
    do throws(ConflictFileError) {
      return .success(try ConflictFile(bytes: bytes))
    } catch {
      return .failure(error)
    }
  }
}
