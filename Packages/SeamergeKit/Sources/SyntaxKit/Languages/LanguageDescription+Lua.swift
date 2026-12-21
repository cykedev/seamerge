extension LanguageDescription {
  /// Lua, with long strings and long comments in brackets of level 0 to 2, such as `[[…]]`
  /// and `--[==[…]==]`.
  static let lua = LanguageDescription(
    name: "Lua", fileExtensions: ["lua"], interpreters: ["lua"],
    syntax: .code(
      CodeSyntax(
        keywords: [
          "and", "break", "do", "else", "elseif", "end", "false", "for", "function", "goto",
          "if", "in", "local", "nil", "not", "or", "repeat", "return", "then", "true",
          "until", "while",
        ],
        lineComments: ["--", "#!"],
        blockComments: [
          BlockCommentSyntax(open: "--[[", close: "]]"),
          BlockCommentSyntax(open: "--[=[", close: "]=]"),
          BlockCommentSyntax(open: "--[==[", close: "]==]"),
        ],
        strings: [
          StringSyntax("[[", close: "]]", escape: .noEscapes, spansLines: true),
          StringSyntax("[=[", close: "]=]", escape: .noEscapes, spansLines: true),
          StringSyntax("[==[", close: "]==]", escape: .noEscapes, spansLines: true),
          StringSyntax("\""),
          StringSyntax("'"),
        ])))
}
