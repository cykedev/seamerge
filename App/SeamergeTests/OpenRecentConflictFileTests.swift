import AppKit
import SeamergeUI
import Testing

/// A file with conflict markers in File > Open Recent: its line, its merge opened again, and the
/// sheet once its conflicts are gone.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct OpenRecentConflictFileTests {
  @Test func recentFileOpensItsMergeAgainAndSaysWhenItsConflictsAreGone() async throws {
    let sandbox = try AppSandbox()
    let delegate = AppDelegate(
      arguments: ["Seamerge", HelperLaunch.argument], defaults: sandbox.defaults,
      socketURL: sandbox.socketURL, clientRequirement: sandbox.clientRequirement,
      collectionCache: sandbox.collectionCache, workStore: sandbox.workStore,
      pasteboard: sandbox.pasteboard, pastedTextCache: sandbox.pastedTextCache,
      patchCache: sandbox.patchCache, conflictCache: sandbox.conflictCache,
      presenter: sandbox.presenter, integrationStore: sandbox.integrationStore,
      commandLineTool: sandbox.commandLineTool,
      makeSoftwareUpdater: { _ in SoftwareUpdaterDouble() }, bundle: sandbox.bundle,
      updateServices: {})
    let recorder = WindowRecorder()
    delegate.coordinator.delegate = recorder
    let file = try sandbox.file(
      "story.txt", "one\n<<<<<<< main\nmine\n=======\ntheirs\n>>>>>>> feature\n")
    let resolved = FileComparison(resolvingConflictsIn: file)
    delegate.recentComparisons.add(resolved)
    let menu = delegate.recentComparisonsMenu.menu
    delegate.recentComparisonsMenu.menuNeedsUpdate(menu)
    let item = menu.items[0]
    #expect(item.title == "story.txt")
    #expect(item.subtitle == resolved.folder)
    #expect(item.image?.accessibilityDescription == "Conflicts in File")
    #expect(delegate.recentComparisonsMenu.validateMenuItem(item))

    menu.performActionForItem(at: 0)
    let controller = await recorder.nextOpened()
    #expect(controller.window?.representedURL == file)
    #expect(controller.context.waitingCaller == nil)
    controller.close()

    try Data("one\ntheirs\n".utf8).write(to: file)
    menu.performActionForItem(at: 0)
    while sandbox.presenter.errors.isEmpty, !Task.isCancelled {
      await Task.yield()
    }
    #expect(sandbox.presenter.messages == ["“story.txt” has no conflict markers."])
    #expect(delegate.coordinator.windowControllers.isEmpty)
  }
}
