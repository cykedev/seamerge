import Foundation
import Security
import os

/// The code that a program must run for the app to serve it at its socket: the helper of its own
/// bundle, as the signature of the running app calls for.
///
/// A release carries the team of its Developer ID and serves a helper of the same team with the
/// identifier of the helper; so the helper of an update still reaches a copy of the app that runs
/// since before. A build without a team, signed ad hoc as in development, serves the very helper
/// of its bundle, which it knows by the hash of its code. Either way, no other program is served.
enum HelperRequirement {
  /// The signing identifier of the helper.
  static let helperIdentifier = "app.eiden.seamerge.tool"

  private static let logger = Logger(category: "App")

  /// The requirement for the helper in `bundle`, the bundle of the running app.
  ///
  /// Should neither the team of the app nor the code of the helper be readable, the requirement
  /// is one that no program meets, as no helper can be told apart then.
  static func text(forHelperIn bundle: URL) -> String {
    do {
      if let team = try teamOfTheRunningApp() {
        return text(team: team)
      }
      return text(codeHash: try codeHash(of: bundle.appending(path: "Contents/Helpers/seamerge")))
    } catch {
      logger.error("Cannot tell the helper of the app: \(error, privacy: .public)")
      return "never"
    }
  }

  /// The requirement of a release signed by `team`.
  static func text(team: String) -> String {
    "anchor apple generic and certificate leaf[subject.OU] = \"\(team)\" "
      + "and identifier \"\(helperIdentifier)\""
  }

  /// The requirement of the code whose code directory has the hash `codeHash`.
  static func text(codeHash: Data) -> String {
    "cdhash H\"\(codeHash.map { String(format: "%02x", $0) }.joined())\""
  }

  /// The team the running app is signed by, or `nil` if it is signed without one.
  private static func teamOfTheRunningApp() throws(SigningInformationError) -> String? {
    var code: SecCode?
    try SigningInformationError.check(SecCodeCopySelf([], &code), "SecCodeCopySelf")
    var staticCode: SecStaticCode?
    if let code {
      try SigningInformationError.check(
        SecCodeCopyStaticCode(code, [], &staticCode), "SecCodeCopyStaticCode")
    }
    return try signingInformation(of: staticCode)[kSecCodeInfoTeamIdentifier as String] as? String
  }

  /// The hash of the code directory of the executable at `url`.
  private static func codeHash(of url: URL) throws(SigningInformationError) -> Data {
    var staticCode: SecStaticCode?
    try SigningInformationError.check(
      SecStaticCodeCreateWithPath(url as CFURL, [], &staticCode), "SecStaticCodeCreateWithPath")
    guard let hash = try signingInformation(of: staticCode)[kSecCodeInfoUnique as String] as? Data
    else {
      throw SigningInformationError(call: "SecCodeCopySigningInformation", status: errSecCSUnsigned)
    }
    return hash
  }

  private static func signingInformation(
    of staticCode: SecStaticCode?
  ) throws(SigningInformationError) -> [String: Any] {
    guard let staticCode else {
      throw SigningInformationError(call: "SecStaticCode", status: errSecCSStaticCodeNotFound)
    }
    var information: CFDictionary?
    try SigningInformationError.check(
      SecCodeCopySigningInformation(
        staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &information),
      "SecCodeCopySigningInformation")
    return (information as? [String: Any]) ?? [:]
  }
}

/// A call of the Security framework that failed to read a signature.
private struct SigningInformationError: Error, CustomStringConvertible {
  /// The function that failed.
  let call: String

  /// What it returned.
  let status: OSStatus

  var description: String {
    "\(call): \((SecCopyErrorMessageString(status, nil) as String?) ?? "OSStatus \(status)")"
  }

  /// Throws the error of `call` unless `status` says it succeeded.
  static func check(_ status: OSStatus, _ call: String) throws(SigningInformationError) {
    guard status == errSecSuccess else { throw SigningInformationError(call: call, status: status) }
  }
}
