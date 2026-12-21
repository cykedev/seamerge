extension LanguageDescription {
  /// Dart, with nested block comments, raw and multi-line strings, and interpolation.
  ///
  /// The contextual keywords that are also common names, such as `on`, `show` and `of` in
  /// Flutter’s `Theme.of(context)`, stay plain.
  static let dart = LanguageDescription(
    name: "Dart", fileExtensions: ["dart"], interpreters: ["dart"],
    syntax: .code(
      CodeSyntax(
        keywords: [
          "abstract", "as", "assert", "async", "await", "break", "case", "catch", "class", "const",
          "continue", "covariant", "default", "deferred", "do", "dynamic", "else", "enum", "export",
          "extends", "extension", "external", "factory", "false", "final", "finally", "for",
          "Function", "get", "if", "implements", "import", "in", "interface", "is", "late",
          "library", "mixin", "new", "null", "operator", "required", "rethrow", "return", "sealed",
          "set", "static", "super", "switch", "this", "throw", "true", "try", "typedef", "var",
          "void", "while", "with", "yield",
        ],
        lineComments: ["//", "#!"],
        blockComments: [BlockCommentSyntax(open: "/*", close: "*/", nests: true)],
        strings: [
          StringSyntax("'''", prefixes: ["r"], escape: .noEscapes, spansLines: true),
          StringSyntax("\"\"\"", prefixes: ["r"], escape: .noEscapes, spansLines: true),
          StringSyntax("'", prefixes: ["r"], escape: .noEscapes),
          StringSyntax("\"", prefixes: ["r"], escape: .noEscapes),
          StringSyntax("'''", spansLines: true, interpolations: [interpolation]),
          StringSyntax("\"\"\"", spansLines: true, interpolations: [interpolation]),
          StringSyntax("'", interpolations: [interpolation]),
          StringSyntax("\"", interpolations: [interpolation]),
        ])))

  /// An expression such as `${count + 1}` whose value a string takes.
  private static let interpolation = StringSyntax.Interpolation(open: "${", close: "}")
}
