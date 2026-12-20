import AppKit
import Integration
import SeamergeUI
import SessionIPC
import SessionStorage

let application = NSApplication.shared
let delegate = AppDelegate(
  arguments: CommandLine.arguments, defaults: .standard,
  socketURL: SessionSocket.url(
    launchedWith: UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)),
  clientRequirement: HelperRequirement.text(forHelperIn: Bundle.main.bundleURL),
  workStore: MergeWorkStore(folder: MergeWorkStore.standardFolder), pasteboard: .general,
  pastedTextCache: .standard, patchCache: .standard, conflictCache: .standard,
  presenter: ApplicationPresenter(),
  integrationStore: SystemIntegrationStore(
    bundle: Bundle.main.bundleURL, home: FileManager.default.homeDirectoryForCurrentUser),
  commandLineTool: CommandLineTool(bundle: Bundle.main.bundleURL), bundle: Bundle.main.bundleURL,
  updateServices: { NSUpdateDynamicServices() })
application.delegate = delegate
application.run()
