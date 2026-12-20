import AppKit
import MergeModel
import SessionStorage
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
  func reloadChangedConflictFile() async {
    guard var saving, let url = saving.url, let copy = context.conflicts, let window,
      let bytes = FileManager.default.contents(atPath: url.path(percentEncoded: false)),
      bytes != saving.diskBytes
    else { return }
    saving.diskBytes = bytes
    saving.saved = nil
    self.saving = saving
    defer { stateDidChange() }
    let name = url.lastPathComponent
    guard await prompts.confirmReloadingChangedFile(name, in: window) else { return }
    let sides: ConflictFile
    switch await Self.sides(of: bytes) {
    case .success(let read):
      sides = read
    case .failure(.noConflictMarkers):
      if await prompts.confirmClosingWithoutConflicts(name, in: window) {
        finish(.saved)
        close()
      }
      return
    case .failure(let error):
      if case .malformedMarkers(let markup) = error {
        await prompts.reportFailedReading(
          SessionLoadingError.malformedConflictMarkers(url, markup), in: window)
      }
      return
    }
    await reloadSides(sides, of: copy)
  }

  /// Compares `sides`, which the file of `copy` holds now, in place of those the window shows,
  /// as one step of undo, after asking if decisions would be lost; only then puts them in place
  /// of the sides that `copy` keeps, so that window and copy hold the same sides either way.
  private func reloadSides(_ sides: ConflictFile, of copy: ConflictCopy) async {
    guard let window else { return }
    let session = presentation.changes.session
    let places = copy.places(of: sides)
    let file = { (bytes: Data, url: URL, role: Role) in
      SourceFile(bytes: bytes, label: session.inputs[role]?.label ?? "", url: url)
    }
    let inputs = Session.Inputs(
      base: sides.base.flatMap { bytes in places.base.map { file(bytes, $0, .base) } },
      a: file(sides.a, places.a, .a), b: file(sides.b, places.b, .b))
    guard let reloaded = await compare(inputs, as: session) else { return }
    let isReplaced = await replaceSession(with: reloaded) { count, window in
      await self.prompts.confirmReloading(
        copy.file.lastPathComponent, discarding: count, in: window)
    }
    guard isReplaced else { return }
    // The window has seen these bytes: the watch of the copies asks nothing about them.
    for input in inputs.values {
      if let url = input.url {
        diskWatch.remember(input.bytes, at: url)
      }
    }
    do {
      context.conflicts = try await copy.replacingSides(with: sides)
    } catch {
      Self.logger.error("Cannot keep the new sides of \(copy.file.lastPathComponent): \(error)")
      await prompts.reportFailedReading(.comparisonFailed, in: window)
    }
    watchFiles()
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
