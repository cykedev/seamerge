import AppKit

/// The changed areas of the image of a pane for VoiceOver: an element for each change, named by
/// its number, size and place, and the rotor of changes that moves through them.
///
/// An item of the rotor is the element of its change, so that VoiceOver lands on the change as
/// it lands on the lines of a change of text; moving to it reads the change and leaves the
/// current change as it is. The commands of the Go menu make a change current.
@MainActor
final class ImageChangeElements: NSObject, @MainActor NSAccessibilityCustomRotorItemSearchDelegate {
  /// The elements of the changes, in their order.
  private(set) var elements: [ImageChangeElement] = []

  /// The rotor of changes, or `nil` while there are none.
  private(set) var rotor: NSAccessibilityCustomRotor?

  private weak var pane: ImagePaneView?

  /// Creates the elements of `changes` in `pane`.
  init(changes: ImageChanges, in pane: ImagePaneView) {
    self.pane = pane
    super.init()
    elements = changes.areas.indices.map { index in
      let element = ImageChangeElement(index: index) { [weak pane] in
        pane?.screenFrame(ofChange: index) ?? .zero
      }
      element.setAccessibilityRole(.image)
      element.setAccessibilityLabel(changes.spokenName(of: index))
      element.setAccessibilityParent(pane)
      return element
    }
    if !elements.isEmpty {
      rotor = NSAccessibilityCustomRotor(label: BlockRotors.changesLabel, itemSearchDelegate: self)
    }
  }

  /// The change after or before the one VoiceOver is on, among those whose name contains the
  /// filter, if any.
  func rotor(
    _ rotor: NSAccessibilityCustomRotor,
    resultFor searchParameters: NSAccessibilityCustomRotor.SearchParameters
  ) -> NSAccessibilityCustomRotor.ItemResult? {
    let filter = searchParameters.filterString
    let candidates = elements.indices.filter { index in
      let name = elements[index].accessibilityLabel() ?? ""
      return filter.isEmpty || name.localizedStandardContains(filter)
    }
    let currentIndex = searchParameters.currentItem.flatMap { item in
      (item.targetElement as? ImageChangeElement)?.index
    }
    let index =
      switch searchParameters.searchDirection {
      case .previous: candidates.last { $0 < currentIndex ?? elements.count }
      default: candidates.first { $0 > currentIndex ?? -1 }
      }
    guard let index else { return nil }
    let item = NSAccessibilityCustomRotor.ItemResult(targetElement: elements[index])
    item.customLabel = elements[index].accessibilityLabel()
    return item
  }
}

/// The element of a changed area of an image, which the rotor of changes leads to, framed on the
/// screen where the outline of the change stands whenever VoiceOver asks, as the image lies then.
///
/// `NSAccessibilityElement` does not take on the protocol that a target of the rotor needs; the
/// element does, with an identifier of its own.
final class ImageChangeElement: NSAccessibilityElement, NSAccessibilityElementProtocol {
  /// The index of the change.
  let index: Int

  private let screenFrame: @MainActor @Sendable () -> CGRect

  /// Creates the element of change `index`, which `screenFrame` frames on the screen.
  init(index: Int, screenFrame: @escaping @MainActor @Sendable () -> CGRect) {
    self.index = index
    self.screenFrame = screenFrame
    super.init()
  }

  override func accessibilityFrame() -> NSRect {
    let screenFrame = screenFrame
    // VoiceOver asks for the frame on the main thread.
    return MainActor.assumeIsolated { screenFrame() }
  }

  override func accessibilityIdentifier() -> String {
    "change-\(index + 1)"
  }
}
