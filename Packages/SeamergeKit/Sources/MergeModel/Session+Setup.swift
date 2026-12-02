public import Foundation

extension Session {
  /// What a comparison of two files compares, without what comparing it gives: the bytes, names
  /// and encodings of its files, its comparison mode and its ignore rules.
  ///
  /// A setup takes about as much memory as the bytes of the files, which it shares with the
  /// session and with every other setup or session that holds the same bytes; the session also
  /// holds the text of each file, its lines and what the comparison found. Comparing the setup
  /// anew gives the comparison again.
  public struct Setup: Sendable {
    /// What a file of a setup keeps of the file.
    private struct File: Sendable {
      let bytes: Data
      let label: String
      let url: URL?
      let encoding: FileEncoding
      let patchSide: PatchFile.Side?

      init(_ file: SourceFile) {
        guard let encoding = file.encoding else {
          preconditionFailure("A session never compares a binary file")
        }
        bytes = file.bytes
        label = file.label
        url = file.url
        self.encoding = encoding
        patchSide = file.patchSide
      }

      /// The file as the session held it, decoded in the encoding it was read in.
      var sourceFile: SourceFile {
        let file = SourceFile(bytes: bytes, label: label, url: url, encoding: encoding)
        return patchSide.map(file.holding) ?? file
      }
    }

    /// The comparison mode the session was compared in.
    private let mode: ComparisonMode

    /// The ignore rules, as the session has them.
    private let ignoreRules: [IgnoreRule]

    /// The rules that took no effect in the session, and why.
    ///
    /// A rule that took too long once may take less time when the setup is compared anew, or
    /// the other way round; the comparison then differs from the one of the session.
    public let ignoreRuleProblems: [IgnoreRule: IgnoreRule.Problem]

    private let files: (a: File, b: File)

    init(_ session: Session) {
      precondition(session.kind == .diff, "Only a comparison of two files has a setup")
      mode = session.options.mode
      ignoreRules = session.ignoreRules
      ignoreRuleProblems = session.ignoreRuleProblems
      files = (File(session.files.a.file), File(session.files.b.file))
    }

    /// Compares the files anew as the session compared them, which gives the same comparison
    /// unless a rule meets ``IgnoreRule/timeLimit`` differently than before.
    ///
    /// Each file is decoded again in the encoding it was read in. The comparison runs off the
    /// calling actor.
    ///
    /// - Throws: The error of the comparison.
    @concurrent
    public func session() async throws(MergeModelError) -> Session {
      try await Session.diff(
        old: files.a.sourceFile, new: files.b.sourceFile, mode: mode, ignoring: ignoreRules)
    }
  }

  /// What the comparison compares, to compare it anew later at a fraction of the memory the
  /// session takes.
  ///
  /// - Precondition: The session is a comparison of two files.
  public var setup: Setup {
    Setup(self)
  }
}
