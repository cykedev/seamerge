import Foundation

/// What a merge window says about the earlier work it put back as it opened: a note in its
/// subtitle until the user takes a step of their own, and word for VoiceOver once the window
/// shows.
struct RestoredWorkNote {
  /// The work put back, while the subtitle names it.
  private(set) var work: RestoredWork?

  /// What VoiceOver hears of the work, until it has heard it.
  private var announcement: String?

  /// Notes `work`, which the window put back, and what VoiceOver hears of it: how many of
  /// `conflictCount` conflicts are resolved with `openConflictCount` open, or how many blocks
  /// start over.
  mutating func note(_ work: RestoredWork, conflictCount: Int, openConflictCount: Int) {
    self.work = work
    announcement = work.announcement(
      conflictCount: conflictCount, openConflictCount: openConflictCount)
  }

  /// Ends the note in the subtitle, as the user takes a step, and tells whether there was one.
  mutating func end() -> Bool {
    guard work != nil else { return false }
    work = nil
    return true
  }

  /// What the subtitle says about the work while it names it, with the time or date the work is
  /// from as `now` and `calendar` and `locale` tell; `nil` once it names none.
  func subtitle(now: Date, calendar: Calendar, locale: Locale) -> String? {
    work?.note(now: now, calendar: calendar, locale: locale)
  }

  /// Whether VoiceOver has yet to hear of the work.
  var hasAnnouncement: Bool {
    announcement != nil
  }

  /// What VoiceOver hears of the work, once: `nil` after the first time, and without work.
  mutating func takeAnnouncement() -> String? {
    defer { announcement = nil }
    return announcement
  }
}
