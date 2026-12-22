import AppKit
import SeamergeUI
import Testing

/// File > Resolve Conflicts in File… in the menu bar of the app, which opens a file with conflict
/// markers as the merge of its sides.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct ConflictFileOpeningTests {
  /// File > Resolve Conflicts in File… stands below Merge Files…, has a name for VoiceOver, and
  /// works while the welcome window can show its panel: also over a sheet of files, which gives
  /// way, but not over another sheet.
  @Test func menuCommandWorksWhileTheWelcomeWindowCanShowItsPanel() throws {
    let sandbox = try AppSandbox()
    let delegate = Self.delegate(in: sandbox)
    let fileMenu = try #require(delegate.mainMenu.menu.items[1].submenu)
    let titles = fileMenu.items.map(\.title)
    let index = try #require(titles.firstIndex(of: "Resolve Conflicts in File…"))
    #expect(titles[index - 1] == "Merge Files…")
    let item = fileMenu.items[index]
    #expect(item.action == #selector(AppDelegate.showResolveConflicts(_:)))
    #expect(delegate.validateMenuItem(item))

    delegate.showMergeFiles(nil)
    #expect(delegate.validateMenuItem(item))
    delegate.welcomeWindowController?.close()

    let other = Self.delegate(in: try AppSandbox())
    other.showCommandLineTool(nil)
    #expect(!other.validateMenuItem(item))
    other.welcomeWindowController?.close()
  }

  /// The delegate of an app started by the helper in `sandbox`.
  private static func delegate(in sandbox: AppSandbox) -> AppDelegate {
    AppDelegate(
      arguments: ["Seamerge", HelperLaunch.argument], defaults: sandbox.defaults,
      socketURL: sandbox.socketURL, clientRequirement: sandbox.clientRequirement,
      collectionCache: sandbox.collectionCache, workStore: sandbox.workStore,
      pasteboard: sandbox.pasteboard, pastedTextCache: sandbox.pastedTextCache,
      patchCache: sandbox.patchCache, conflictCache: sandbox.conflictCache,
      presenter: sandbox.presenter, integrationStore: sandbox.integrationStore,
      commandLineTool: sandbox.commandLineTool,
      makeSoftwareUpdater: { _ in SoftwareUpdaterDouble() }, bundle: sandbox.bundle,
      updateServices: {})
  }
}
