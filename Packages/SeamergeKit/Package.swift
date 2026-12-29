// swift-tools-version: 6.2

import PackageDescription

// Imports are internal unless marked otherwise, and a file uses only the members of the modules
// it imports itself, so that every dependency a file and an interface take on is written down.
let swiftSettings: [SwiftSetting] = [
  .treatAllWarnings(as: .error),
  .enableUpcomingFeature("InternalImportsByDefault"),
  .enableUpcomingFeature("MemberImportVisibility"),
]

/// The modules of the app and the modules each of them may import.
///
/// A module that is not listed as a dependency cannot be imported, so this
/// table is the module graph. Arrows only point downwards: the user interface
/// knows the model, the model never knows the user interface.
let modules: [(name: String, dependencies: [Target.Dependency])] = [
  ("TextBasics", []),
  ("TextIO", ["TextBasics"]),
  (
    "MergeModel",
    [.product(name: "MergeEngine", package: "MergeEngine"), "TextBasics", "TextIO"]
  ),
  ("GitSupport", ["TextBasics"]),
  ("SessionIPC", []),
  ("SeamergeCLI", ["SessionIPC", "GitSupport", "TextBasics", "TextIO"]),
  ("SyntaxKit", []),
  ("PaneKit", ["TextBasics"]),
  ("FolderCompare", ["MergeModel", "GitSupport"]),
  ("Integration", ["GitSupport"]),
  ("SessionStorage", ["MergeModel", "TextBasics"]),
  ("ImageCompare", ["TextIO"]),
  ("ByteCompare", []),
  (
    "SeamergeUI",
    [
      "PaneKit", "MergeModel", "SyntaxKit", "GitSupport", "TextBasics", "TextIO",
      "FolderCompare", "Integration", "SessionStorage", "ImageCompare", "ByteCompare",
    ]
  ),
  (
    "SessionService",
    ["SessionIPC", "FolderCompare", "SeamergeUI", "SessionStorage", "GitSupport", "MergeModel"]
  ),
]

/// What the tests of more than one module share, with the modules whose tests use it: samples
/// on disk, the generator of random numbers that makes random tests repeatable, a folder of the
/// work of merges with a timer that the test fires, and the mark of tests that run in a process
/// of their own.
let testSupport: [(name: String, dependencies: [Target.Dependency], users: Set<String>)] = [
  ("ChildProcessTestSupport", [], ["GitSupport", "Integration", "SeamergeCLI"]),
  (
    "FolderCompareTestSupport", ["FolderCompare", "MergeModel", "GitSupport"],
    ["FolderCompare", "SeamergeUI"]
  ),
  (
    "RandomTestSupport", [],
    [
      "ByteCompare", "FolderCompare", "MergeModel", "PaneKit", "SeamergeUI", "SyntaxKit", "TextIO",
    ]
  ),
  (
    "SessionStorageTestSupport", ["SessionStorage", "MergeModel"], ["SeamergeUI", "SessionStorage"]
  ),
]

let package = Package(
  name: "SeamergeKit",
  defaultLocalization: "en",
  platforms: [.macOS("26.1")],
  products: [
    // Only the modules the app and the command-line tool link directly.
    .library(name: "SessionService", targets: ["SessionService"]),
    .library(name: "SeamergeUI", targets: ["SeamergeUI"]),
    .library(name: "FolderCompare", targets: ["FolderCompare"]),
    .library(name: "Integration", targets: ["Integration"]),
    .library(name: "SessionStorage", targets: ["SessionStorage"]),
    .library(name: "MergeModel", targets: ["MergeModel"]),
    .library(name: "SeamergeCLI", targets: ["SeamergeCLI"]),
    .library(name: "SessionIPC", targets: ["SessionIPC"]),
    .library(name: "GitSupport", targets: ["GitSupport"]),
  ],
  dependencies: [
    .package(path: "../MergeEngine")
  ],
  targets: modules.flatMap { module in
    [
      .target(
        name: module.name,
        dependencies: module.dependencies,
        swiftSettings: swiftSettings
      ),
      // A test may use what its module uses, such as the types of the module's interface.
      .testTarget(
        name: "\(module.name)Tests",
        dependencies: [.target(name: module.name)] + module.dependencies
          + testSupport.filter { $0.users.contains(module.name) }.map { .target(name: $0.name) },
        swiftSettings: swiftSettings
      ),
    ]
  }
    + testSupport.map { support in
      .target(
        name: support.name,
        dependencies: support.dependencies,
        path: "Tests/\(support.name)",
        swiftSettings: swiftSettings
      )
    },
  swiftLanguageModes: [.v6]
)
