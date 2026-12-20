import Foundation
import GitSupport

extension GitContext {
  /// What Git is doing with the file with conflict markers at `file`, found out as the helper
  /// finds it out for `seamerge resolve`, away from the main actor: the labels of the markers,
  /// completed by the state of the repository the file lies in.
  ///
  /// Each query of the `git` that `findGit` finds has its time limit, and one that fails leaves
  /// out only what it was asked for; all of them together get `limit`, after which only the
  /// labels count, so that the window does not wait for a slow repository. Without `git`, which
  /// might ask the system to install the developer tools, only the labels count as well.
  @concurrent
  static func detect(
    forConflictsIn file: URL, findGit: @escaping @Sendable () -> Git?, within limit: Duration
  ) async -> GitContext {
    let folder = file.deletingLastPathComponent()
    let (answers, answer) = AsyncStream.makeStream(
      of: GitContext.self, bufferingPolicy: .bufferingOldest(1))
    // Git cannot be interrupted between its queries; the detection ends on its own, within the
    // time limits of its queries, while the window goes on without it.
    Task.detached(priority: .userInitiated) {
      answer.yield(detect(workingDirectory: folder, mergedFile: file, git: findGit()))
    }
    let deadline = Task {
      do {
        try await Task.sleep(for: limit)
      } catch {
        return
      }
      answer.yield(detect(workingDirectory: folder, mergedFile: file, git: nil))
    }
    defer { deadline.cancel() }
    for await context in answers {
      return context
    }
    return detect(workingDirectory: folder, mergedFile: file, git: nil)
  }
}
