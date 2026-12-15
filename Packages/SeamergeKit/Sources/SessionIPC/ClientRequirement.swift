import Darwin
import Foundation
import Security

/// The code a program must run to be served at the socket, and the check of a connected program
/// against it.
///
/// Every program of the user may connect to the socket; only one whose code meets the requirement
/// gets its request read.
struct ClientRequirement: Sendable {
  /// The requirement, in the language of code requirements.
  let text: String

  /// Takes `text` as the requirement after checking that it is one.
  ///
  /// - Throws: ``SessionError/invalidClientRequirement(_:)`` if `text` is no code requirement.
  init(_ text: String) throws(SessionError) {
    _ = try Self.compile(text)
    self.text = text
  }

  /// Checks that the program at the other end of `descriptor` meets the requirement.
  ///
  /// The program is the process that connected, as the system recorded it with the connection:
  /// one that has ended since, or another that took its number, fails the check.
  ///
  /// - Throws: ``SessionError/untrustedClient(reason:)`` if the program cannot be identified or
  ///   does not meet the requirement.
  func check(peerOf descriptor: SocketDescriptor) throws(SessionError) {
    var token = audit_token_t()
    var length = socklen_t(MemoryLayout<audit_token_t>.size)
    guard getsockopt(descriptor.rawValue, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &length) == 0 else {
      throw .untrustedClient(reason: "getsockopt: \(String(cString: strerror(errno)))")
    }
    let attributes = [kSecGuestAttributeAudit: withUnsafeBytes(of: token) { Data($0) }]
    var code: SecCode?
    let found = SecCodeCopyGuestWithAttributes(nil, attributes as CFDictionary, [], &code)
    guard found == errSecSuccess, let code else {
      throw .untrustedClient(reason: Self.message(found))
    }
    let validity = SecCodeCheckValidity(code, [], try Self.compile(text))
    guard validity == errSecSuccess else {
      throw .untrustedClient(reason: Self.message(validity))
    }
  }

  private static func compile(_ text: String) throws(SessionError) -> SecRequirement {
    var requirement: SecRequirement?
    let status = SecRequirementCreateWithString(text as CFString, [], &requirement)
    guard status == errSecSuccess, let requirement else {
      throw .invalidClientRequirement(text)
    }
    return requirement
  }

  /// What the Security framework says about `status`.
  private static func message(_ status: OSStatus) -> String {
    (SecCopyErrorMessageString(status, nil) as String?) ?? "OSStatus \(status)"
  }
}
