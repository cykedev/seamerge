import SessionIPC

/// The line the command writes when the running Seamerge is not the copy it belongs to: another
/// version, or the same version of another app, such as a build of another clone.
///
/// The session goes on in the copy that runs; the line says where it went and how to reach the
/// command's own copy instead.
enum OtherCopyNotice {
  /// The most characters of a path the line shows: enough for any usual place of an app, and a
  /// longer path, which another program at the socket may name, loses its beginning, so that the
  /// line stays short and the name of the app stays in it.
  static let maximumShownPathLength = 120

  /// The line for the answer of `app` to the command of `tool`, or `nil` if `app` is `tool`.
  ///
  /// - Parameter app: The copy the app names, or `nil` for an app that names none it can read:
  ///   one of version 1.1.0 or earlier, or something else at the socket. The line then says
  ///   only that, since it cannot tell which.
  static func line(app: SeamergeCopy?, tool: SeamergeCopy) -> String? {
    guard app != tool else { return nil }
    let own = "\(tool.version) (\(tool.buildNumber)) at \(shown(tool.appPath))"
    guard let app else {
      return CommandResult.errorLine(
        "The running Seamerge does not tell its version and is not the one this command belongs "
          + "to, \(own). Quit it to use this one.")
    }
    return CommandResult.errorLine(
      "The running Seamerge is \(app.version) (\(app.buildNumber)) at \(shown(app.appPath)), not "
        + "the one this command belongs to, \(own). Quit it to use this one.")
  }

  /// `path` as the line shows it: as ``CommandResult/errorLine(_:)`` writes it, and shortened at
  /// its beginning to at most ``maximumShownPathLength`` characters, from a slash on where there
  /// is one.
  ///
  /// The path is shortened after its characters are replaced: one character of the path, such
  /// as a letter with many joiners, may become many.
  private static func shown(_ path: String) -> String {
    let printable = CommandResult.shownOnTheTerminal(path)
    guard printable.count > maximumShownPathLength else { return printable }
    let end = printable.suffix(maximumShownPathLength - 1)
    return "…" + (end.firstIndex(of: "/").map { end[$0...] } ?? end)
  }
}
