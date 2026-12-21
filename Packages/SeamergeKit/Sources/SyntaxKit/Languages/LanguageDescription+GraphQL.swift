extension LanguageDescription {
  /// GraphQL documents and schemas, with block strings; variables such as `$id` are never
  /// keywords.
  static let graphQL = LanguageDescription(
    name: "GraphQL", fileExtensions: ["graphql", "gql", "graphqls"],
    syntax: .code(
      CodeSyntax(
        keywords: [
          "directive", "enum", "extend", "false", "fragment", "implements", "interface", "mutation",
          "null", "repeatable", "scalar", "schema", "subscription", "true", "union",
        ],
        lineComments: ["#"],
        strings: [StringSyntax("\"\"\"", spansLines: true), StringSyntax("\"")],
        variablePrefixes: "$")))
}
