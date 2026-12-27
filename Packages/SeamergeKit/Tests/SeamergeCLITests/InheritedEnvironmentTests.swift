import ChildProcessTestSupport
import Darwin
import Foundation
import SeamergeCLI
import Testing

/// What the app inherits from the helper that starts it.
struct InheritedEnvironmentTests {
  /// The helper keeps the variables of Git for its own commands, while an app that it starts
  /// inherits none of them.
  @Test(.inAChildProcess, .timeLimit(.minutes(1))) func variablesOfGitStayWithTheHelper() async {
    await #expect(processExitsWith: .success) {
      setenv("GIT_DIR", "/repository/.git", 1)
      setenv("GIT_EXTERNAL_DIFF", "", 1)
      setenv("SEAMERGE_TEST", "stays", 1)

      let taken = SeamergeCommand.takeEnvironment()

      #expect(taken["GIT_DIR"] == "/repository/.git")
      #expect(taken["GIT_EXTERNAL_DIFF"] == "")
      #expect(taken["SEAMERGE_TEST"] == "stays")
      #expect(getenv("GIT_DIR") == nil)
      #expect(getenv("GIT_EXTERNAL_DIFF") == nil)
      #expect(getenv("SEAMERGE_TEST") != nil)
      #expect(getenv("PATH") != nil)
    }
  }
}
