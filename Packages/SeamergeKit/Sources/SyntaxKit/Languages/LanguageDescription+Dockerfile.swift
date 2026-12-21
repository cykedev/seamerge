extension LanguageDescription {
  /// Dockerfiles and Containerfiles, with here documents and comments that start lines.
  ///
  /// Instructions are keywords when written in capitals, as is the custom, so that the same
  /// words in lowercase in a command, such as `run` or `from`, stay plain.
  static let dockerfile = LanguageDescription(
    name: "Dockerfile", fileExtensions: ["dockerfile"],
    fileNames: ["Dockerfile", "Containerfile"],
    syntax: .code(
      CodeSyntax(
        keywords: [
          "ADD", "ARG", "AS", "CMD", "COPY", "ENTRYPOINT", "ENV", "EXPOSE", "FROM",
          "HEALTHCHECK", "LABEL", "MAINTAINER", "ONBUILD", "RUN", "SHELL", "STOPSIGNAL",
          "USER", "VOLUME", "WORKDIR",
        ],
        lineComments: ["#"],
        lineCommentsStartLines: true,
        strings: [StringSyntax("\""), StringSyntax("'", escape: .noEscapes)],
        hereDocuments: HereDocumentSyntax(
          introducers: ["<<-", "<<"], allowsSpaceBeforeWord: false),
        variablePrefixes: "$",
        wordCharacters: "-")))
}
