import Foundation
import RandomTestSupport
import Synchronization
import Testing

@testable import ByteCompare

/// How far a comparison tells that it is.
@Suite(.timeLimit(.minutes(1)))
struct ComparisonProgressTests {
  /// The percents that comparing `old` with `new` tells, in their order.
  private static func percents(
    _ old: Data, _ new: Data, alignment: ByteAlignment = .insertedBytes
  ) async throws -> [Int] {
    let percents = Mutex<[Int]>([])
    _ = try await ByteComparison.compare(
      ByteSource(old), ByteSource(new), alignment: alignment
    ) { percent in percents.withLock { $0.append(percent) } }
    return percents.withLock(\.self)
  }

  private static func bytes(_ count: Int, seed: UInt64) -> Data {
    var random = SplitMix64(seed: seed)
    return Data(
      (0..<count / 8).flatMap { _ in withUnsafeBytes(of: random.next()) { Array($0) } })
  }

  /// Pairs of files whose comparisons spend their time in different steps.
  enum Pair: String, CaseIterable {
    case same, foreign, inserted, manyChanges, longerNew

    var bytes: (old: Data, new: Data) {
      let old = ComparisonProgressTests.bytes(4 << 20, seed: 1)
      switch self {
      case .same: return (old, old)
      case .foreign: return (old, ComparisonProgressTests.bytes(4 << 20, seed: 2))
      case .inserted:
        return (old, old[..<(2 << 20)] + Data(repeating: 7, count: 100) + old[(2 << 20)...])
      case .manyChanges:
        var new = old
        for offset in stride(from: 0, to: old.count, by: 4_096) { new[offset] ^= 1 }
        return (old, Data([1, 2, 3]) + new)
      case .longerNew: return (Data(old.prefix(1 << 20)), old)
      }
    }
  }

  /// Whatever the files, the progress goes ahead, in more than a few steps, and never back.
  @Test(arguments: Pair.allCases, [ByteAlignment.insertedBytes, .offset])
  func progressGoesAheadStepByStep(pair: Pair, alignment: ByteAlignment) async throws {
    let (old, new) = pair.bytes

    let percents = try await Self.percents(old, new, alignment: alignment)

    #expect(percents == Array(Set(percents)).sorted())
    #expect(percents.allSatisfy { (1...100).contains($0) })
    let steps = zip([0] + percents, percents).map { $1 - $0 }
    if alignment == .offset || pair == .same || pair == .foreign {
      // Each is read from its start to its end as often as the parts expect.
      #expect((percents.last ?? 0) >= 85, "\(percents)")
      #expect((steps.max() ?? 100) <= 20, "\(percents)")
    } else {
      #expect(percents.count >= 5, "\(percents)")
    }
  }

  @Test func filesWithoutBytesHaveNoProgressToTell() async throws {
    #expect(try await Self.percents(Data(), Data()).isEmpty)
  }

  @Test func percentsAreToldOnceWhileAPartReadsMoreThanItExpects() {
    let percents = Mutex<[Int]>([])
    let meter = ProgressMeter { percent in percents.withLock { $0.append(percent) } }

    meter.begin(0..<0.5, reading: 100)
    for _ in 0..<4 { meter.didRead(50) }
    // Behind what was told already.
    meter.begin(0.1..<0.3, reading: 10)
    meter.didRead(10)
    meter.begin(0.5..<1, reading: 100)
    meter.didRead(100)

    #expect(percents.withLock(\.self) == [25, 50, 100])
  }
}
