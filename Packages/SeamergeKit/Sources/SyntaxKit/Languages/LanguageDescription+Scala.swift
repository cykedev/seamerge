extension LanguageDescription {
  /// Scala 2 and 3, with nested block comments, multi-line strings and interpolation in
  /// `s`, `f` and `raw` strings.
  static let scala = LanguageDescription(
    name: "Scala", fileExtensions: ["scala", "sbt"], interpreters: ["scala"],
    syntax: .code(
      CodeSyntax(
        keywords: [
          "abstract", "case", "catch", "class", "def", "derives", "do", "else", "enum", "export",
          "extends", "false", "final", "finally", "for", "forSome", "given", "if", "implicit",
          "import", "infix", "inline", "lazy", "macro", "match", "new", "null", "object", "opaque",
          "override", "package", "private", "protected", "return", "sealed", "super", "then",
          "this", "throw", "trait", "transparent", "true", "try", "type", "using", "val", "var",
          "while", "with", "yield",
        ],
        lineComments: ["//"],
        blockComments: [BlockCommentSyntax(open: "/*", close: "*/", nests: true)],
        strings: [
          StringSyntax(
            "\"\"\"", prefixes: interpolators, escape: .noEscapes, spansLines: true,
            interpolations: [StringSyntax.Interpolation(open: "${", close: "}")]),
          StringSyntax("\"\"\"", escape: .noEscapes, spansLines: true),
          StringSyntax(
            "\"", prefixes: interpolators,
            interpolations: [StringSyntax.Interpolation(open: "${", close: "}")]),
          StringSyntax("\""),
          StringSyntax("'", isCharacterLiteral: true),
        ])))

  /// The string interpolators of the standard library.
  private static let interpolators = ["s", "f", "raw"]
}
