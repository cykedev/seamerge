import Foundation
import GitSupport
import SessionIPC
import Testing

@testable import SessionService

/// The coordinator of the sessions, driven through a real socket by a client in the test, as the
/// helper drives it.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SessionCoordinatorTests {
  @Test func namesFromGitReachTheWindowAsTheHelperSentThem() throws {
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    let request = SessionRequest.MergeContext(
      operation: .rebase,
      remote: .init(
        name: .commit(abbreviatedHash: "1a2b3c4", subject: "Fix it", branch: "feature"),
        role: .yourCommit,
        commit: .init(
          hash: "1a2b3c4d5e", abbreviatedHash: "1a2b3c4", subject: "Fix it", authorName: "Ada",
          authorDate: date)),
      local: .init(name: .reference("main"), role: .rebaseTarget),
      base: .init(name: .stash),
      rebaseProgress: .init(targetName: .reference("main"), commitNumber: 2, commitCount: 3),
      remainingConflictedFileCount: 4)

    let context = GitContext(request, hasCommonAncestor: false)

    #expect(context.operation == .rebase)
    #expect(
      context.remote.name
        == .commit(abbreviatedHash: "1a2b3c4", subject: "Fix it", branch: "feature"))
    #expect(context.remote.role == .yourCommit)
    #expect(
      context.remote.commit
        == CommitDetails(
          hash: "1a2b3c4d5e", abbreviatedHash: "1a2b3c4", authorName: "Ada", authorDate: date,
          subject: "Fix it"))
    #expect(context.local == MergeSide(name: .reference("main"), role: .rebaseTarget))
    #expect(context.base == MergeSide(name: .stash))
    #expect(!context.hasCommonAncestor)
    #expect(
      context.rebaseProgress
        == RebaseProgress(targetName: .reference("main"), commitNumber: 2, commitCount: 3))
    #expect(context.remainingConflictedFileCount == 4)
  }
}
