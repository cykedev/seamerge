extension LanguageDescription {
  /// HCL, the configuration language of Terraform, with interpolations and directives in
  /// strings and here documents.
  static let hcl = LanguageDescription(
    name: "HCL", fileExtensions: ["tf", "tfvars", "hcl"],
    syntax: .code(
      CodeSyntax(
        keywords: [
          "else", "endfor", "endif", "false", "for", "if", "in", "null", "true",
        ],
        lineComments: ["#", "//"],
        blockComments: [BlockCommentSyntax(open: "/*", close: "*/")],
        strings: [
          StringSyntax(
            "\"",
            interpolations: [
              StringSyntax.Interpolation(open: "${", close: "}"),
              StringSyntax.Interpolation(open: "%{", close: "}"),
            ])
        ],
        hereDocuments: HereDocumentSyntax(
          introducers: ["<<-", "<<"], allowsSpaceBeforeWord: false),
        wordCharacters: "-")))
}
