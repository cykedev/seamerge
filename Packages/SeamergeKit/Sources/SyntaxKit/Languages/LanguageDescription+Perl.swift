extension LanguageDescription {
  /// Perl, with here documents and Pod as comments.
  ///
  /// Strings end with their line, so that a quote inside a regular expression or a quote-like
  /// operator such as `qw(…)`, which stay plain, colors at most the rest of its line.
  static let perl = LanguageDescription(
    name: "Perl", fileExtensions: ["pl", "pm"], interpreters: ["perl"],
    syntax: .code(
      CodeSyntax(
        keywords: [
          "ADJUST", "and", "AUTOLOAD", "BEGIN", "catch", "CHECK", "__CLASS__", "cmp", "continue",
          "CORE", "__DATA__", "defer", "DESTROY", "do", "else", "elseif", "elsif", "END", "__END__",
          "eq", "__FILE__", "finally", "for", "foreach", "ge", "given", "goto", "gt", "if", "INIT",
          "last", "le", "__LINE__", "local", "lt", "my", "ne", "next", "no", "not", "or", "our",
          "package", "__PACKAGE__", "redo", "require", "return", "state", "sub", "__SUB__", "try",
          "UNITCHECK", "unless", "until", "use", "when", "while", "xor",
        ],
        lineComments: ["#"],
        lineCommentsStartWords: true,
        blockComments: podCommands.map {
          BlockCommentSyntax(open: "=\($0)", close: "=cut", standsOnOwnLines: true)
        },
        strings: [StringSyntax("\""), StringSyntax("'"), StringSyntax("`")],
        hereDocuments: HereDocumentSyntax(
          introducers: ["<<~", "<<"], allowsSpaceBeforeWord: false),
        variablePrefixes: "$@%")))

  /// The commands that start a block of Pod, the documentation that runs to `=cut`.
  private static let podCommands = [
    "pod", "head1", "head2", "head3", "head4", "head5", "head6", "over", "item", "back",
    "begin", "end", "for", "encoding",
  ]
}
