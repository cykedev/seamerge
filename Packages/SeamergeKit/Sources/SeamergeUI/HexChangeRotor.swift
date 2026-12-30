import AppKit
import MergeModel
import PaneKit

/// The rotor of VoiceOver that moves through the changes of the bytes of one side.
///
/// An item only names its change: the row that it leads to is most often out of view and has no
/// element yet. Once VoiceOver goes to the item, the panes move to the change and give its first
/// row. The current change stays as it is, as in text; the commands of the Go menu make a change
/// current.
@MainActor
final class HexChangeRotor: NSObject {
  private weak var panes: HexPanes?
  private let side: Side

  /// Creates the rotor through the changes of `side` as `panes` show it.
  init(of side: Side, in panes: HexPanes) {
    self.side = side
    self.panes = panes
  }

  /// The rotor as the pane of the side offers it.
  private(set) lazy var rotor: NSAccessibilityCustomRotor = {
    let rotor = NSAccessibilityCustomRotor(
      label: BlockRotors.changesLabel, itemSearchDelegate: self)
    rotor.itemLoadingDelegate = self
    return rotor
  }()
}

extension HexChangeRotor: @MainActor NSAccessibilityCustomRotorItemSearchDelegate {
  /// The change after or before the one VoiceOver is on whose summary contains the filter, if any.
  ///
  /// It looks at one change after the other, since a file may have a million, and holds the filter
  /// against its number, place and kind rather than its bytes, which would have to be read.
  func rotor(
    _ rotor: NSAccessibilityCustomRotor,
    resultFor searchParameters: NSAccessibilityCustomRotor.SearchParameters
  ) -> NSAccessibilityCustomRotor.ItemResult? {
    guard let panes else { return nil }
    let current = searchParameters.currentItem.flatMap(Self.change(of:))
    let goesBack = searchParameters.searchDirection == .previous
    let filter = searchParameters.filterString
    var index = current.map { goesBack ? $0 - 1 : $0 + 1 } ?? (goesBack ? panes.changeCount - 1 : 0)
    while index >= 0, index < panes.changeCount {
      if filter.isEmpty || panes.summary(ofChange: index).localizedStandardContains(filter) {
        return NSAccessibilityCustomRotor.ItemResult(
          itemLoadingToken: NSNumber(value: index), customLabel: panes.name(ofChange: index))
      }
      index += goesBack ? -1 : 1
    }
    return nil
  }

  /// The change that `item` names.
  private static func change(of item: NSAccessibilityCustomRotor.ItemResult) -> Int? {
    (item.itemLoadingToken as? NSNumber)?.intValue
  }
}

extension HexChangeRotor: @MainActor NSAccessibilityElementLoading {
  /// Brings the change of the item with `token` into view and gives the first of its rows.
  func accessibilityElement(
    withToken token: any NSAccessibilityLoadingToken
  ) -> (any NSAccessibilityElementProtocol)? {
    guard let panes, let index = (token as? NSNumber)?.intValue, index < panes.changeCount else {
      return nil
    }
    return panes.elementOfFirstRow(ofChange: index, on: side)
  }
}
