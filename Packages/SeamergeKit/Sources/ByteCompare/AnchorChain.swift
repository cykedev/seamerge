/// The anchors that together tell best how two files lie against each other: those with the most
/// equal bytes among all that follow one another in both files.
struct AnchorChain {
  /// How many equal bytes each shift against the anchor before costs.
  ///
  /// Without a cost, bytes that are the same by chance would pull files of a fixed layout off the
  /// offsets at which their fields face each other.
  private static let costOfShift = 32

  /// The anchors of the chain, in the order of both files.
  let anchors: [BlockAnchor]

  /// How many equal bytes the anchors hold.
  var equalCount: Int { anchors.reduce(0) { $0 + $1.count } }

  /// Finds the chain among `candidates`, which come in the order of the new file.
  ///
  /// The best chain that ends with an anchor goes on from the best one that ends before it. A
  /// tree over the ends in the old file finds that one in logarithmic time; one with the same
  /// shift, which costs nothing, is the last one seen with it.
  init(of candidates: [BlockAnchor]) throws {
    guard candidates.count > 1 else {
      anchors = candidates
      return
    }
    var bestByEnd = BestChainTree(ends: candidates.map(\.oldEnd))
    var lastByShift: [Int: Int32] = [:]
    var weights = [Int](repeating: 0, count: candidates.count)
    var previous = [Int32?](repeating: nil, count: candidates.count)
    var heaviest = 0
    for (index, anchor) in candidates.enumerated() {
      if index.isMultiple(of: 1 << 16) { try Task.checkCancellation() }
      // The bytes before the block may be left to the anchor before.
      if let best = bestByEnd.best(endingBy: anchor.old + anchor.lead),
        best.weight > Self.costOfShift
      {
        weights[index] = best.weight - Self.costOfShift
        previous[index] = best.anchor
      }
      if let neighbor = lastByShift[anchor.shift], weights[Int(neighbor)] > weights[index] {
        weights[index] = weights[Int(neighbor)]
        previous[index] = neighbor
      }
      weights[index] += anchor.count
      lastByShift[anchor.shift] = Int32(index)
      bestByEnd.insert(Int32(index), weight: weights[index], end: anchor.oldEnd)
      if weights[index] > weights[heaviest] { heaviest = index }
    }
    var chain: [BlockAnchor] = []
    var next: Int32? = Int32(heaviest)
    while let index = next {
      chain.append(candidates[Int(index)])
      next = previous[Int(index)]
    }
    anchors = chain.reversed()
  }
}

/// The heaviest chain that ends by any offset of the old file: a binary indexed tree over the
/// offsets at which anchors end.
private struct BestChainTree {
  /// The offsets at which anchors end, in ascending order.
  private let ends: [Int]

  /// At place `n`, counted from 1, the heaviest chain among as many ends up to the `n`th as the
  /// lowest bit set in `n` says; without an anchor where there is none yet.
  private var nodes: [(weight: Int, anchor: Int32?)]

  init(ends: [Int]) {
    self.ends = ends.sorted()
    nodes = Array(repeating: (weight: 0, anchor: nil), count: ends.count + 1)
  }

  /// The heaviest chain that ends at `offset` or before, with its last anchor.
  func best(endingBy offset: Int) -> (weight: Int, anchor: Int32)? {
    var best: (weight: Int, anchor: Int32)?
    var place = ends.firstIndex(after: offset)
    while place > 0 {
      let node = nodes[place]
      if let anchor = node.anchor, node.weight > best?.weight ?? 0 {
        best = (node.weight, anchor)
      }
      place &= place - 1
    }
    return best
  }

  /// Adds the chain of `weight` whose last anchor, `anchor`, ends at `end`, one of the ends.
  mutating func insert(_ anchor: Int32, weight: Int, end: Int) {
    var place = ends.firstIndex(after: end - 1) + 1
    while place < nodes.count {
      if weight > nodes[place].weight {
        nodes[place] = (weight, anchor)
      }
      place += place & -place
    }
  }
}

extension [Int] {
  /// The index of the first of these ascending offsets that lies after `offset`.
  fileprivate func firstIndex(after offset: Int) -> Int {
    var (low, high) = (0, count)
    while low < high {
      let middle = low + (high - low) / 2
      if self[middle] > offset {
        high = middle
      } else {
        low = middle + 1
      }
    }
    return low
  }
}
