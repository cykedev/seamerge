/// Where the changed blocks of a window lie from the current block on: the blocks that the
/// commands of the Go menu jump to.
///
/// Every jump stops at the last block it can reach: past the last conflict or change, there is
/// no next one. The first and the last change can always be reached, since the user may have
/// scrolled away from the current one.
struct BlockNavigation: Equatable {
  /// Whether each changed block is a conflict that is still open, in the order of the blocks.
  let isOpenConflict: [Bool]

  /// The index of the current block, if there is one.
  let current: Int?

  /// Where the window stands while no block is current, if it stands between blocks, as after a
  /// copy: the index of the first block after the place, which may be past the last.
  var blockAfterPlace: Int? = nil

  /// The first block that a jump forward may land on.
  private var firstAhead: Int {
    current.map { $0 + 1 } ?? blockAfterPlace ?? 0
  }

  /// The block after the last one that a jump back may land on, or `nil` if none.
  private var endBehind: Int? {
    current ?? blockAfterPlace
  }

  /// The first open conflict after the current block, or the first one if no block is current.
  var nextOpenConflict: Int? {
    isOpenConflict.indices.first { $0 >= firstAhead && isOpenConflict[$0] }
  }

  /// The last open conflict before the current block, or `nil` if no block is current.
  var previousOpenConflict: Int? {
    guard let endBehind else { return nil }
    return isOpenConflict.indices.last { $0 < endBehind && isOpenConflict[$0] }
  }

  /// The change after the current block, or the first one if no block is current.
  var nextChange: Int? {
    isOpenConflict.indices.contains(firstAhead) ? firstAhead : nil
  }

  /// The change before the current block, or `nil` if no block is current.
  var previousChange: Int? {
    guard let endBehind, endBehind > 0, endBehind <= isOpenConflict.count else { return nil }
    return endBehind - 1
  }

  /// The first change, also if it is current.
  var firstChange: Int? {
    isOpenConflict.indices.first
  }

  /// The last change, also if it is current.
  var lastChange: Int? {
    isOpenConflict.indices.last
  }

  /// The first open conflict of all, wherever the current block is.
  var firstOpenConflict: Int? {
    isOpenConflict.firstIndex(of: true)
  }

  /// A jump from the current block.
  enum Jump {
    case nextOpenConflict, previousOpenConflict, nextChange, previousChange, firstChange
    case lastChange
  }

  /// The block that `jump` lands on, or `nil` if it lands nowhere.
  func target(of jump: Jump) -> Int? {
    switch jump {
    case .nextOpenConflict: nextOpenConflict
    case .previousOpenConflict: previousOpenConflict
    case .nextChange: nextChange
    case .previousChange: previousChange
    case .firstChange: firstChange
    case .lastChange: lastChange
    }
  }

  /// How many conflicts are still open.
  var openConflictCount: Int {
    isOpenConflict.count { $0 }
  }
}
