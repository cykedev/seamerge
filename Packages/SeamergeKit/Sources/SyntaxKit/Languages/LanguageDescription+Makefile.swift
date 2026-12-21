extension LanguageDescription {
  /// Makefiles, whose directives such as `ifeq` and `include` are keywords; quotes are
  /// strings, as in the shell that runs the recipes.
  static let makefile = LanguageDescription(
    name: "Makefile", fileExtensions: ["mk", "mak"],
    fileNames: ["Makefile", "makefile", "GNUmakefile"], interpreters: ["make"],
    syntax: .code(
      CodeSyntax(
        keywords: [
          "define", "else", "endef", "endif", "export", "ifdef", "ifeq", "ifndef", "ifneq",
          "include", "override", "private", "sinclude", "undefine", "unexport", "vpath",
        ],
        lineComments: ["#"],
        lineCommentsStartWords: true,
        strings: [StringSyntax("\""), StringSyntax("'", escape: .noEscapes)],
        variablePrefixes: "$",
        wordCharacters: "-")))
}
