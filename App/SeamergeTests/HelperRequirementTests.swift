import Foundation
import Security
import Testing

/// The app serves the helper of its own bundle and no other program: a release any helper of its
/// team, a build signed ad hoc only the helper it was built with.
struct HelperRequirementTests {
  @Test func releaseServesTheHelperOfItsTeam() throws {
    let text = HelperRequirement.text(team: "AB12CD34EF")

    #expect(
      text
        == #"anchor apple generic and certificate leaf[subject.OU] = "AB12CD34EF" "#
        + #"and identifier "app.eiden.seamerge.tool""#)
    #expect(try Self.requirement(text) != nil)
  }

  /// The process of the tests carries no team, as every build but a release, so the built app
  /// is served by the hash of its helper: that helper, also while it runs, but not a program of
  /// the system.
  @Test(.timeLimit(.minutes(1))) func buildWithoutTeamServesTheHelperItWasBuiltWith() throws {
    let app = try builtApp()
    let helper = app.appending(path: "Contents/Helpers/seamerge")
    let text = HelperRequirement.text(forHelperIn: app)
    let requirement = try #require(try Self.requirement(text))

    #expect(text.hasPrefix(#"cdhash H""#))
    #expect(try Self.staticValidity(of: helper, against: requirement) == errSecSuccess)
    #expect(
      try Self.staticValidity(of: URL(filePath: "/usr/bin/nc"), against: requirement)
        == errSecCSReqFailed)
    // A patch from standard input keeps the helper waiting for its end, and an empty one ends it
    // without opening the app.
    let process = Process()
    process.executableURL = helper
    process.arguments = ["patch"]
    let input = Pipe()
    process.standardInput = input
    process.standardError = FileHandle.nullDevice
    try process.run()
    var code: SecCode?
    let attributes = [kSecGuestAttributePid: process.processIdentifier] as CFDictionary
    let found = SecCodeCopyGuestWithAttributes(nil, attributes, [], &code)
    let validity = SecCodeCheckValidity(try #require(code), [], requirement)
    try input.fileHandleForWriting.close()
    process.waitUntilExit()

    #expect(found == errSecSuccess)
    #expect(validity == errSecSuccess)
    #expect(process.terminationStatus == 0)
  }

  /// Without a team and without a helper to read, no program is served.
  @Test func appWhoseHelperCannotBeReadServesNoProgram() throws {
    let text = HelperRequirement.text(forHelperIn: URL(filePath: "/nonexistent/Seamerge.app"))

    #expect(text == "never")
    #expect(try Self.requirement(text) != nil)
  }

  private static func requirement(_ text: String) throws -> SecRequirement? {
    var requirement: SecRequirement?
    let status = SecRequirementCreateWithString(text as CFString, [], &requirement)
    return status == errSecSuccess ? requirement : nil
  }

  private static func staticValidity(
    of url: URL, against requirement: SecRequirement
  ) throws -> OSStatus {
    var code: SecStaticCode?
    try #require(SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess)
    return SecStaticCodeCheckValidity(try #require(code), [], requirement)
  }
}
