import Security
import Testing

/// The designated requirement of the code of the test process, which the app in the test sets
/// for the programs it serves, so that it serves the clients of the tests, which run in the same
/// process.
func requirementOfTheTestProcess() throws -> String {
  var code: SecCode?
  try #require(SecCodeCopySelf([], &code) == errSecSuccess)
  var staticCode: SecStaticCode?
  try #require(SecCodeCopyStaticCode(try #require(code), [], &staticCode) == errSecSuccess)
  var requirement: SecRequirement?
  try #require(
    SecCodeCopyDesignatedRequirement(try #require(staticCode), [], &requirement) == errSecSuccess)
  var text: CFString?
  try #require(SecRequirementCopyString(try #require(requirement), [], &text) == errSecSuccess)
  return try #require(text) as String
}
