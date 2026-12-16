import Foundation
import GitSupport
import SeamergeCLI
import SessionIPC
import Testing

/// Runs `git mergetool` on a conflict in an image, against an app in the test: the app gets the
/// base and both sides, and Git takes the end of the window as the end of the merge.
@Suite("Image mergetool", .timeLimit(.minutes(1)))
struct ImageMergetoolTests {
  @Test func savedMergeOfAnImageStagesTheFile() async throws {
    try await withSandbox { sandbox in
      let repository = try sandbox.makeRepository("merge-image")
      let tool = try sandbox.configureTool()
      var app = try ScriptedApp(at: sandbox.socketURL, ending: .close(.saved))

      let (gitResult, result) = try await runGit(["mergetool"], in: repository, sandbox: sandbox) {
        try await tool.runNextInvocation(of: sandbox.command())
      }

      #expect(result == CommandResult(exitStatus: 0))
      #expect(gitResult.status == 0, "\(gitResult.output)")
      #expect(try sandbox.git.output(["ls-files", "--unmerged"], in: repository).isEmpty)
      let merge = try #require(try await app.nextRequest().merge)
      #expect(merge.output.lastPathComponent == "logo.png" && merge.isRunByGit)
      // Git removes its copies of the stages once the tool ends; their names keep the extension.
      let base = try #require(merge.base)
      #expect([base, merge.remote, merge.local].allSatisfy { $0.pathExtension == "png" })
      await app.stop()
    }
  }

  @Test func mergeOfAnImageLeftUnresolvedFailsAndKeepsTheConflict() async throws {
    try await withSandbox { sandbox in
      let repository = try sandbox.makeRepository("merge-image")
      let tool = try sandbox.configureTool()
      let app = try ScriptedApp(at: sandbox.socketURL, ending: .close(.cancelled))
      let merged = repository.appending(path: "logo.png")
      let before = try Data(contentsOf: merged)

      let (gitResult, result) = try await runGit(["mergetool"], in: repository, sandbox: sandbox) {
        try await tool.runNextInvocation(of: sandbox.command())
      }

      #expect(result == CommandResult(exitStatus: 1))
      #expect(gitResult.status != 0)
      #expect(try Data(contentsOf: merged) == before)
      #expect(!(try sandbox.git.output(["ls-files", "--unmerged"], in: repository).isEmpty))
      await app.stop()
    }
  }
}
