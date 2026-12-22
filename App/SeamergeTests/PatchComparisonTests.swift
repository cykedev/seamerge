import AppKit
import Testing

/// The copies of patches that a crash left behind, which the next launch of the app clears out.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct PatchComparisonTests {
  @Test func launchClearsOutCopiesOfPatchesThatACrashLeftBehind() async throws {
    let sandbox = try AppSandbox()
    let folder = sandbox.folder.appending(path: "Patch", directoryHint: .isDirectory)
    for (name, age) in [("leftover", -3600.0), ("fresh", 3600.0)] {
      let copy = folder.appending(path: name, directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: copy, withIntermediateDirectories: true)
      try FileManager.default.setAttributes(
        [.creationDate: Date.now.addingTimeInterval(age)], ofItemAtPath: copy.path)
    }
    let delegate = AppDelegate(
      arguments: ["Seamerge", HelperLaunch.argument], defaults: sandbox.defaults,
      socketURL: sandbox.socketURL,
      clientRequirement: sandbox.clientRequirement, collectionCache: sandbox.collectionCache,
      workStore: sandbox.workStore, pasteboard: sandbox.pasteboard,
      pastedTextCache: sandbox.pastedTextCache, patchCache: sandbox.patchCache,
      conflictCache: sandbox.conflictCache,
      presenter: sandbox.presenter, integrationStore: sandbox.integrationStore,
      commandLineTool: sandbox.commandLineTool,
      makeSoftwareUpdater: { _ in SoftwareUpdaterDouble() }, bundle: sandbox.bundle,
      updateServices: {})

    delegate.applicationDidFinishLaunching(
      Notification(name: NSApplication.didFinishLaunchingNotification))
    await delegate.clearingCopies?.value

    #expect(try sandbox.keptPatches == ["fresh"])
    await delegate.coordinator.finish()
  }
}
