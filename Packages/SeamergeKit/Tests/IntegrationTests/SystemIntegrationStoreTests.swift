import ChildProcessTestSupport
import Foundation
import GitSupport
import Testing

@testable import Integration

/// The settings of a Mac of its own: a copy of the app, a global Git configuration, Tower's
/// folder of tools and user defaults, all in a temporary folder.
@Suite(.timeLimit(.minutes(1))) struct SystemIntegrationStoreTests {
  @Test func setUpAndRemoveLeaveGitAndTowerAsTheyWere() async throws {
    let mac = try TemporaryMac()
    defer { mac.remove() }
    try mac.writeGitConfiguration("[merge]\n\ttool = Kaleidoscope\n[diff]\n\ttool = Kaleidoscope\n")
    let before = try mac.gitConfiguration()
    let store = try mac.store()

    let offer = try await store.status()
    #expect(offer.gitState?.merge == .other("Kaleidoscope"))
    #expect(offer.tower == .notAdded(.createsList))
    #expect(offer.backup == nil)
    #expect(offer.problem == nil)

    try await store.setUp(addingToTower: true)
    let setUp = try await mac.store().status()
    #expect(setUp.isSetUp)
    #expect(setUp.tower == .added)
    #expect(setUp.backup?.restoredTools.merge == "Kaleidoscope")

    try await store.remove()
    #expect(try mac.gitConfiguration() == before)
    #expect(try FileManager.default.contentsOfDirectory(atPath: mac.towerFolder.path).isEmpty)
    #expect(try await store.status().backup == nil)
  }

  /// The app sets up the configuration of the user, not one that the command of Git which started
  /// the app was pointed to.
  @Test(.inAChildProcess) func configurationInheritedFromACommandOfGitDoesNotCount() async throws {
    let mac = try TemporaryMac()
    defer { mac.remove() }
    try mac.writeGitConfiguration("[merge]\n\ttool = Kaleidoscope\n")
    let other = mac.folder.appending(path: "other.gitconfig")
    try Data("[merge]\n\ttool = opendiff\n".utf8).write(to: other)

    await #expect(processExitsWith: .success) {
      [
        bundle = mac.bundle.path as String, home = mac.home.path as String,
        other = other.path as String
      ] in
      setenv("HOME", home, 1)
      setenv("GIT_CONFIG_GLOBAL", other, 1)
      setenv("GIT_CONFIG_COUNT", "1", 1)
      setenv("GIT_CONFIG_KEY_0", "merge.tool", 1)
      setenv("GIT_CONFIG_VALUE_0", "vimdiff", 1)

      let status = try await SystemIntegrationStore(
        bundle: URL(filePath: bundle), home: URL(filePath: home)
      ).status()

      #expect(status.gitState?.merge == .other("Kaleidoscope"))
    }
  }

  /// A setup that version 0.10.0 made over Kaleidoscope, read by this version: the values it
  /// remembered are read, and removing gives Git its earlier configuration back.
  @Test func setupOfVersionZeroTenIsReadAndRemovedAsItWasMade() async throws {
    let mac = try TemporaryMac()
    defer { mac.remove() }
    try mac.writeGitConfiguration(Self.configurationBeforeSetupOfVersionZeroTen)
    let before = try mac.gitConfiguration()
    // Version 0.10.0 set up the copy in /Applications; this test's copy lies elsewhere.
    try mac.writeGitConfiguration(
      Self.configurationAfterSetupOfVersionZeroTen.replacing(
        "/Applications/Seamerge.app", with: mac.bundle.path))
    UserDefaults(suiteName: mac.defaultsSuite)?
      .set(Data(Self.backupOfVersionZeroTen.utf8), forKey: "GitIntegrationBackup")
    let store = try mac.store()

    let status = try await store.status()
    #expect(status.isSetUp)
    #expect(
      status.backup
        == GitBackup(values: [
          "merge.tool": "Kaleidoscope", "diff.tool": "Kaleidoscope", "mergetool.prompt": "true",
          "mergetool.keepBackup": String?.none, "difftool.prompt": String?.none,
          "difftool.trustExitCode": String?.none,
        ]))
    try await store.remove()

    #expect(try mac.gitConfiguration() == before)
    #expect(try await store.status().backup == nil)
  }

  @Test func failedSetupOfGitPutsTheEarlierTowerEntryBack() async throws {
    let mac = try TemporaryMac()
    defer { mac.remove() }
    try TowerConfiguration(
      helper: URL(filePath: "/Volumes/Seamerge/Seamerge.app/Contents/Helpers/seamerge"),
      folder: mac.towerFolder
    ).add()
    let before = try mac.towerFiles()
    let store = try mac.store(failingOn: "--replace-all diff.tool ")
    #expect(try await store.status().tower == .notAdded(.replacesEntry))

    await #expect(throws: IntegrationFailure.self) { try await store.setUp(addingToTower: true) }

    #expect(try mac.towerFiles() == before)
  }

  @Test func addingToTowerLeavesGitAlone() async throws {
    let mac = try TemporaryMac()
    defer { mac.remove() }
    let before = try mac.gitConfiguration()
    let store = try mac.store()

    try await store.addToTower()

    #expect(try await store.status().tower == .added)
    #expect(try mac.gitConfiguration() == before)
  }

  @Test func failedSetupOfGitTakesSeamergeOutOfTowerAgain() async throws {
    let mac = try TemporaryMac()
    defer { mac.remove() }
    let before = try mac.gitConfiguration()
    let store = try mac.store(failingOn: "--replace-all diff.tool ")

    await #expect(throws: IntegrationFailure.self) { try await store.setUp(addingToTower: true) }

    #expect(try mac.gitConfiguration() == before)
    #expect(try FileManager.default.contentsOfDirectory(atPath: mac.towerFolder.path).isEmpty)
    #expect(try await store.status().backup == nil)
  }

  /// The global Git configuration before version 0.10.0 set up its integration.
  private static let configurationBeforeSetupOfVersionZeroTen = #"""
    [merge]
    	tool = Kaleidoscope
    [diff]
    	tool = Kaleidoscope
    [mergetool]
    	prompt = true
    [mergetool "Kaleidoscope"]
    	cmd = ksdiff --merge --output "$MERGED" --base "$BASE" -- "$LOCAL" "$REMOTE"
    	trustExitCode = true
    [difftool "Kaleidoscope"]
    	cmd = ksdiff --partial-changeset --relative-path "$MERGED" -- "$LOCAL" "$REMOTE"
    """#

  /// The global Git configuration after version 0.10.0 set up its integration.
  private static let configurationAfterSetupOfVersionZeroTen = #"""
    [merge]
    	tool = seamerge
    [diff]
    	tool = seamerge
    [mergetool]
    	prompt = false
    	keepBackup = false
    [mergetool "Kaleidoscope"]
    	cmd = ksdiff --merge --output "$MERGED" --base "$BASE" -- "$LOCAL" "$REMOTE"
    	trustExitCode = true
    [difftool "Kaleidoscope"]
    	cmd = ksdiff --partial-changeset --relative-path "$MERGED" -- "$LOCAL" "$REMOTE"
    [mergetool "seamerge"]
    	cmd = /Applications/Seamerge.app/Contents/Helpers/seamerge merge --from-git --base \"$BASE\" --local \"$LOCAL\" --remote \"$REMOTE\" --output \"$MERGED\"
    	trustExitCode = true
    [difftool "seamerge"]
    	cmd = /Applications/Seamerge.app/Contents/Helpers/seamerge diff --collect --path \"$MERGED\" -- \"$LOCAL\" \"$REMOTE\"
    [difftool]
    	prompt = false
    	trustExitCode = true
    """#

  /// The value of `GitIntegrationBackup` in the user defaults that version 0.10.0 wrote.
  private static let backupOfVersionZeroTen = #"""
    {"values":{"diff.tool":"Kaleidoscope","difftool.trustExitCode":null,"mergetool.keepBackup":null,"merge.tool":"Kaleidoscope","difftool.prompt":null,"mergetool.prompt":"true"}}
    """#
}

/// A temporary folder that stands in for a Mac: a home folder with a Git configuration, Tower's
/// folder of tools, and a copy of the app with its helper.
private struct TemporaryMac {
  let folder = FileManager.default.temporaryDirectory
    .appending(path: "SystemIntegrationStore-\(UUID().uuidString)", directoryHint: .isDirectory)
  let defaultsSuite = "app.eiden.seamerge.tests.\(UUID().uuidString)"

  var home: URL { folder.appending(path: "home") }
  var bundle: URL { folder.appending(path: "Applications/Seamerge.app") }
  var towerFolder: URL { TowerConfiguration.folder(inHome: home) }
  var gitConfigurationFile: URL { home.appending(path: ".gitconfig") }

  var environment: [String: String] {
    var environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("GIT_") }
    environment["HOME"] = home.path
    environment["GIT_CONFIG_NOSYSTEM"] = "1"
    environment["GIT_CONFIG_GLOBAL"] = gitConfigurationFile.path
    return environment
  }

  init() throws {
    try FileManager.default.createDirectory(at: towerFolder, withIntermediateDirectories: true)
    try writeExecutable(at: AppLocation.helper(inBundle: bundle), script: "exit 0")
    try Data().write(to: gitConfigurationFile)
  }

  /// The store of this Mac; with `failingOn`, its `git` refuses every command that contains it.
  func store(failingOn refused: String? = nil) throws -> SystemIntegrationStore {
    var environment = environment
    if let refused {
      let git = try #require(Git.installed(environment: environment))
      let failing = folder.appending(path: "bin/git")
      try writeExecutable(
        at: failing,
        script: """
          case "$*" in *"\(refused)"*) echo "error: cannot lock" >&2; exit 255;; esac
          exec '\(git.executableURL.path)' "$@"
          """)
      let path = environment["PATH"] ?? ""
      environment["PATH"] = failing.deletingLastPathComponent().path + ":" + path
    }
    return SystemIntegrationStore(
      bundle: bundle, environment: environment, gitTimeout: .seconds(10), towerFolder: towerFolder,
      defaultsSuite: defaultsSuite)
  }

  /// The files in Tower's folder of tools with their contents.
  func towerFiles() throws -> [String: Data] {
    var files: [String: Data] = [:]
    for name in try FileManager.default.contentsOfDirectory(atPath: towerFolder.path) {
      files[name] = try Data(contentsOf: towerFolder.appending(path: name))
    }
    return files
  }

  func writeGitConfiguration(_ text: String) throws {
    try Data(text.utf8).write(to: gitConfigurationFile)
  }

  /// The entries of the global Git configuration, in the order of their keys.
  func gitConfiguration() throws -> [String] {
    let git = try #require(Git.installed(environment: environment))
    do {
      let list = String(decoding: try git.run(["config", "--global", "--list"]), as: UTF8.self)
      return list.split(separator: "\n").map(String.init).sorted()
    } catch .failed(_, status: 1, _) {
      return []
    }
  }

  func remove() {
    UserDefaults.standard.removePersistentDomain(forName: defaultsSuite)
    #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) }
  }

  private func writeExecutable(at url: URL, script: String) throws {
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("#!/bin/sh\n\(script)\n".utf8).write(to: url)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
  }
}
