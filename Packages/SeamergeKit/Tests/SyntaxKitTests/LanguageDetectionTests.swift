import Testing

@testable import SyntaxKit

struct LanguageDetectionTests {
  @Test(arguments: [
    ("Main.SWIFT", "Swift"), ("View.h", "Objective-C"), ("main.cc", "C++"),
    ("App.tsx", "TypeScript"), ("App.jsx", "JavaScript"), ("Info.plist", "XML"),
    ("Localizable.xcstrings", "JSON"), ("docker-compose.yml", "YAML"),
    ("/path/to/archive.tar.toml", "TOML"),
  ])
  func fileExtensionDecidesTheLanguage(fileName: String, language: String) {
    #expect(LanguageDescription(fileName: fileName).name == language)
  }

  @Test(arguments: [
    ("Gemfile", "Ruby"), ("project/Podfile", "Ruby"), (".zshrc", "Shell"),
    ("Cargo.lock", "TOML"),
  ])
  func wholeFileNameDecidesTheLanguage(fileName: String, language: String) {
    #expect(LanguageDescription(fileName: fileName).name == language)
  }

  @Test(arguments: [
    ("#!/bin/bash", "Shell"), ("#!/bin/sh -e", "Shell"),
    ("#!/usr/bin/env python3.12", "Python"), ("#!/usr/bin/env -S node --no-warnings", "JavaScript"),
    ("#!/usr/bin/env RUBYOPT=-w ruby", "Ruby"), ("#!/usr/bin/swift", "Swift"),
    ("#! /usr/bin/env zsh\r\n", "Shell"),
  ])
  func interpreterOfTheFirstLineDecidesForAFileWithoutExtension(
    firstLine: String, language: String
  ) {
    #expect(LanguageDescription(fileName: "script", firstLine: firstLine).name == language)
  }

  @Test func fileExtensionWinsOverTheFirstLine() {
    #expect(LanguageDescription(fileName: "tool.rb", firstLine: "#!/bin/sh").name == "Ruby")
  }

  @Test(arguments: [
    ("README", ""), ("notes.unknown", ""), (".gitignore", ""), ("script", "#!/usr/bin/awk"),
    ("script", "#!"), ("script", "echo hi"), ("", ""), ("session.sc", ""),
    ("haproxy.cfg", ""),
  ])
  func unrecognizedFileIsPlainText(fileName: String, firstLine: String) {
    #expect(LanguageDescription(fileName: fileName, firstLine: firstLine) == .plainText)
  }

  @Test(arguments: [
    ("Main.scala", "", "Scala"), ("build.sbt", "", "Scala"),
    ("script", "#!/usr/bin/env scala", "Scala"),
    ("Tool.groovy", "", "Groovy"), ("build.gradle", "", "Groovy"),
    ("settings.gradle", "", "Groovy"), ("Jenkinsfile", "", "Groovy"),
    ("script", "#!/usr/bin/env groovy", "Groovy"), ("build.gradle.kts", "", "Kotlin"),
    ("init.lua", "", "Lua"), ("script", "#!/usr/bin/env lua5.4", "Lua"),
    ("tool.pl", "", "Perl"), ("Module.pm", "", "Perl"), ("script", "#!/usr/bin/perl -w", "Perl"),
    ("Deploy.ps1", "", "PowerShell"), ("Tools.psm1", "", "PowerShell"),
    ("Manifest.psd1", "", "PowerShell"), ("script", "#!/usr/bin/env pwsh", "PowerShell"),
    ("Dockerfile", "", "Dockerfile"), ("Containerfile", "", "Dockerfile"),
    ("api.dockerfile", "", "Dockerfile"), ("Makefile", "", "Makefile"),
    ("makefile", "", "Makefile"), ("GNUmakefile", "", "Makefile"), ("rules.mk", "", "Makefile"),
    ("build.mak", "", "Makefile"), ("script", "#!/usr/bin/make -f", "Makefile"),
    ("main.tf", "", "HCL"), ("prod.tfvars", "", "HCL"), ("job.hcl", "", "HCL"),
    ("settings.ini", "", "INI"), (".editorconfig", "", "INI"), (".gitconfig", "", "INI"),
    ("setup.cfg", "", "INI"), ("application.properties", "", "Java Properties"),
    ("user.proto", "", "Protocol Buffers"), ("schema.graphql", "", "GraphQL"),
    ("query.gql", "", "GraphQL"), ("schema.graphqls", "", "GraphQL"),
    ("main.dart", "", "Dart"), ("script", "#!/usr/bin/env dart", "Dart"),
  ])
  func filesOfTheLaterLanguagesAreRecognized(
    fileName: String, firstLine: String, language: String
  ) {
    #expect(LanguageDescription(fileName: fileName, firstLine: firstLine).name == language)
  }

  /// Each extension, file name and interpreter reaches the language that claims it, so no
  /// language added later takes one from a language before it.
  @Test(arguments: LanguageDescription.all.map(\.name))
  func everyClaimOfALanguageReachesIt(name: String) throws {
    let language = try #require(LanguageDescription.all.first { $0.name == name })
    for fileExtension in language.fileExtensions {
      #expect(LanguageDescription(fileName: "file.\(fileExtension)") == language)
    }
    for fileName in language.fileNames {
      #expect(LanguageDescription(fileName: fileName) == language)
    }
    for interpreter in language.interpreters {
      let firstLine = "#!/usr/bin/env \(interpreter)"
      #expect(LanguageDescription(fileName: "script", firstLine: firstLine) == language)
    }
  }

  /// The extensions, file names and interpreters of the first release with their languages,
  /// which they keep as languages are added.
  private static let firstReleaseRecognition:
    [(language: String, fileExtensions: [String], fileNames: [String], interpreters: [String])] = [
      ("Swift", ["swift"], [], ["swift"]),
      ("Objective-C", ["m", "mm", "h"], [], []),
      ("C", ["c"], [], []),
      (
        "C++", ["cpp", "cc", "cxx", "c++", "hpp", "hh", "hxx", "h++", "ipp", "tpp", "inl"], [],
        []
      ),
      ("Java", ["java"], [], []),
      ("Kotlin", ["kt", "kts"], [], []),
      ("C#", ["cs", "csx"], [], []),
      ("JavaScript", ["js", "mjs", "cjs", "jsx"], [], ["node"]),
      ("TypeScript", ["ts", "mts", "cts", "tsx"], [], ["ts-node", "deno", "bun"]),
      ("Python", ["py", "pyi", "pyw"], [], ["python"]),
      (
        "Ruby", ["rb", "rake", "gemspec", "ru"],
        ["Gemfile", "Rakefile", "Podfile", "Fastfile", "Brewfile", "Guardfile"], ["ruby"]
      ),
      ("Go", ["go"], [], []),
      ("Rust", ["rs"], [], []),
      ("PHP", ["php", "phtml"], [], ["php"]),
      (
        "Shell", ["sh", "bash", "zsh", "ksh", "command"],
        [".bashrc", ".bash_profile", ".profile", ".zshrc", ".zprofile", ".zshenv"],
        ["sh", "bash", "zsh", "ksh", "dash"]
      ),
      ("SQL", ["sql"], [], []),
      ("HTML", ["html", "htm", "xhtml"], [], []),
      (
        "XML",
        [
          "xml", "plist", "xib", "storyboard", "svg", "xsd", "xsl", "xslt", "entitlements",
          "xcscheme", "xcworkspacedata", "resx", "csproj", "props", "targets",
        ], [], []
      ),
      ("CSS", ["css"], [], []),
      ("SCSS", ["scss"], [], []),
      ("JSON", ["json", "jsonc", "geojson", "xcstrings", "resolved", "webmanifest"], [], []),
      ("YAML", ["yml", "yaml"], [], []),
      ("TOML", ["toml"], ["Cargo.lock"], []),
      ("Markdown", ["md", "markdown", "mdown", "mkd"], [], []),
    ]

  @Test func recognitionOfTheFirstReleaseStaysAsItWas() {
    for (language, fileExtensions, fileNames, interpreters) in Self.firstReleaseRecognition {
      for fileExtension in fileExtensions {
        #expect(LanguageDescription(fileName: "file.\(fileExtension)").name == language)
      }
      for fileName in fileNames {
        #expect(LanguageDescription(fileName: fileName).name == language)
      }
      for interpreter in interpreters {
        let firstLine = "#!/usr/bin/env \(interpreter)"
        #expect(LanguageDescription(fileName: "script", firstLine: firstLine).name == language)
      }
    }
  }
}
