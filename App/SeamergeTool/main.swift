import Foundation
import SeamergeCLI

let environment = SeamergeCommand.takeEnvironment()
guard
  let executableURL = Bundle.main.executableURL,
  let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
  let buildNumber = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
else {
  preconditionFailure("The helper was built without its executable path, version or build")
}
let launcher = WorkspaceAppLauncher(executableURL: executableURL)
let command = SeamergeCommand.helper(
  version: version, buildNumber: buildNumber, app: launcher.appURL, appLauncher: launcher)
let result = await command.run(
  Array(CommandLine.arguments.dropFirst()), standardInput: .process, environment: environment)
result.write()
exit(result.exitStatus)
