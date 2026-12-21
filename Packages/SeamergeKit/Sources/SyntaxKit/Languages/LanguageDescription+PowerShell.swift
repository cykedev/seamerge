extension LanguageDescription {
  /// PowerShell, with here-strings and subexpressions in expandable strings; its keywords
  /// match regardless of case.
  ///
  /// A word that starts with a hyphen, such as the parameter `-Filter` or the operator `-in`,
  /// is never a keyword. Quoted strings end with their line, so that an escape with a
  /// backtick such as `` `" ``, which is not read, colors no more than the rest of the line;
  /// text over several lines is written as a here-string.
  static let powerShell = LanguageDescription(
    name: "PowerShell", fileExtensions: ["ps1", "psm1", "psd1"], interpreters: ["pwsh"],
    syntax: .code(
      CodeSyntax(
        keywords: [
          "begin", "break", "catch", "class", "clean", "continue", "data", "define", "do",
          "dynamicparam", "else", "elseif", "end", "enum", "exit", "filter", "finally", "for",
          "foreach", "from", "function", "hidden", "if", "in", "inlinescript", "parallel",
          "param", "process", "return", "sequence", "static", "switch", "throw", "trap",
          "try", "until", "using", "var", "while", "workflow",
        ],
        keywordsIgnoreCase: true,
        lineComments: ["#"],
        lineCommentsStartWords: true,
        blockComments: [BlockCommentSyntax(open: "<#", close: "#>")],
        strings: [
          StringSyntax(
            "@\"", close: "\"@", escape: .noEscapes, spansLines: true,
            interpolations: [subexpression]),
          StringSyntax("@'", close: "'@", escape: .noEscapes, spansLines: true),
          StringSyntax(
            "\"", escape: .doubledDelimiter, interpolations: [subexpression]),
          StringSyntax("'", escape: .doubledDelimiter),
        ],
        variablePrefixes: "$-",
        wordCharacters: "-")))

  /// A subexpression such as `$(Get-Date)`, whose value an expandable string takes.
  private static let subexpression = StringSyntax.Interpolation(open: "$(", close: ")")
}
