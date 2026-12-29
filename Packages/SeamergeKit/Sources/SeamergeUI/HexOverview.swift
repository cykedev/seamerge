import ByteCompare
import PaneKit
import TextBasics

/// The marks of the overview bar beside bytes: one for each change on each side of the bar, or one
/// for neighboring changes where there are more than the bar could tell apart.
struct HexOverview {
  /// The most places of the bar that have a mark: more than a bar has points, so that every mark
  /// still looks as it would alone.
  private static let placeCount = 2_000

  /// The marks, whose blocks are indices of ``firstChanges``.
  let marks: [OverviewMark]

  /// The first change of each place with a mark.
  private let firstChanges: [Int]

  /// Marks the changes of `layout`, those of the left side in `leadingStyle` and those of the
  /// right side in `trailingStyle`, with the names of `text` for VoiceOver.
  init(
    _ layout: HexLayout, leadingStyle: BlockStyle, trailingStyle: BlockStyle, text: HexChangeText
  ) {
    let rowsPerPlace = max(layout.rows.count / Self.placeCount, 1)
    let joins = layout.changes.count > Self.placeCount
    var firstChanges: [Int] = []
    var places: [Range<Int>] = []
    for index in layout.changes.indices {
      let rows = layout.rows.rows(ofChange: index)
      if joins, let last = places.last,
        last.lowerBound / rowsPerPlace == rows.lowerBound / rowsPerPlace
      {
        places[places.count - 1] = last.lowerBound..<rows.upperBound
      } else {
        firstChanges.append(index)
        places.append(rows)
      }
    }
    self.firstChanges = firstChanges
    marks = zip(firstChanges, places).enumerated().flatMap { place, mark in
      let name = text.summary(of: mark.0)
      return [(leadingStyle, OverviewMark.Placement.leading), (trailingStyle, .trailing)].map {
        OverviewMark(
          rows: mark.1, style: $0.0, placement: $0.1, block: place, accessibilityLabel: name)
      }
    }
  }

  /// The block of the mark that stands for `change`.
  func block(ofChange change: Int) -> Int {
    firstChanges.partitioningIndex { $0 > change } - 1
  }

  /// The change that a click on the mark of `block` leads to.
  func change(ofBlock block: Int) -> Int {
    firstChanges[block]
  }
}
