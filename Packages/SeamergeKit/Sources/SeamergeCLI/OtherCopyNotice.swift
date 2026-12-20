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
      return "seamerge: The running Seamerge does not tell its version and is not the one this "
        + "command belongs to, \(own). Quit it to use this one.\n"
    }
    return "seamerge: The running Seamerge is \(app.version) (\(app.buildNumber)) at "
      + "\(shown(app.appPath)), not the one this command belongs to, \(own). Quit it to use "
      + "this one.\n"
  }

  /// `path` as the line shows it: every control and format character replaced, since a path may
  /// hold any and the line goes to a terminal, and shortened at its beginning to at most
  /// ``maximumShownPathLength`` characters, from a slash on where there is one.
  private static func shown(_ path: String) -> String {
    let printable = String(
      String.UnicodeScalarView(
        path.unicodeScalars.map { scalar in
          switch scalar.properties.generalCategory {
          case .control, .format, .lineSeparator, .paragraphSeparator: "?"
          default: scalar
          }
        }))
    guard printable.count > maximumShownPathLength else { return printable }
    let end = printable.suffix(maximumShownPathLength - 1)
    return "…" + (end.firstIndex(of: "/").map { end[$0...] } ?? end)
  }
}
