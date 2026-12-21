extension LanguageDescription {
  /// Groovy and Gradle build scripts, with interpolation in double-quoted and dollar-slashy
  /// strings.
  static let groovy = LanguageDescription(
    name: "Groovy", fileExtensions: ["groovy", "gradle"], fileNames: ["Jenkinsfile"],
    interpreters: ["groovy"],
    syntax: .code(
      CodeSyntax(
        keywords: [
          "abstract", "as", "assert", "boolean", "break", "byte", "case", "catch", "char", "class",
          "const", "continue", "def", "default", "do", "double", "else", "enum", "extends", "false",
          "final", "finally", "float", "for", "goto", "if", "implements", "import", "in",
          "instanceof", "int", "interface", "long", "native", "new", "null", "package", "permits",
          "private", "protected", "public", "return", "sealed", "short", "static", "strictfp",
          "super", "switch", "synchronized", "this", "threadsafe", "throw", "throws", "trait",
          "transient", "true", "try", "var", "void", "while",
        ],
        lineComments: ["//", "#!"],
        blockComments: [BlockCommentSyntax(open: "/*", close: "*/")],
        strings: [
          StringSyntax("'''", spansLines: true),
          StringSyntax(
            "\"\"\"", spansLines: true,
            interpolations: [StringSyntax.Interpolation(open: "${", close: "}")]),
          StringSyntax(
            "$/", close: "/$", escape: .noEscapes, spansLines: true,
            interpolations: [StringSyntax.Interpolation(open: "${", close: "}")]),
          StringSyntax("'"),
          StringSyntax(
            "\"", interpolations: [StringSyntax.Interpolation(open: "${", close: "}")]),
        ])))
}
