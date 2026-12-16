import AppKit
import Darwin
import GitSupport
import MergeModel
import Testing
import UniformTypeIdentifiers

@testable import FolderCompare
@testable import SeamergeUI

/// Measures the processor time and the memory that a window that compares several images takes
/// to open with the first and to go to another one, each until both images show and their
/// pixels are compared, and how many pixels the panes decode for it.
///
/// The measurement runs only on demand, never in the check of the repository: the environment
/// variable `SEAMERGE_MEASURE_IMAGES` gives the side of the images in pixels, such as 4000 for
/// photos of 4000 by 3000. The values go to the standard output; the time of the clock is not
/// measured, since other work on the Mac would change it.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(10)))
struct ImageMeasurements {
  nonisolated static var width: Int? {
    ProcessInfo.processInfo.environment["SEAMERGE_MEASURE_IMAGES"].flatMap { Int($0) }
  }

  @Test(.enabled(if: width != nil))
  func measureOpeningAndGoingToAnotherImage() async throws {
    let width = try #require(Self.width)
    let height = width * 3 / 4
    let folder = try SampleImages.folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    var files: [CollectedFile] = []
    for number in 1...3 {
      let path = "Photos/photo\(number).jpg"
      let old = try Self.photo(
        width: width, height: height, seed: number, changed: false, in: folder)
      let new = try Self.photo(
        width: width, height: height, seed: number, changed: true, in: folder)
      files.append(
        CollectedFile(
          old: SessionFile(url: old, label: path), new: SessionFile(url: new, label: path),
          difftool: DifftoolContext(
            path: path, filePosition: FilePosition(number: number, count: 3))))
    }
    var opening: [Usage] = []
    var switching: [Usage] = []
    for _ in 1...3 {
      let before = Usage.now
      let controller = try await Windows.controller(for: FileCollection(files: files))
      controller.showFile(at: 0)
      await controller.fileLoad?.value
      try await Self.waitUntilShown(controller)
      opening.append(Usage.now - before)
      let images = try #require(controller.phase.images)
      let decoded = images.panes.values.compactMap(SampleImages.drawnSize(in:))
      print(
        "MEASURE images \(width)x\(height) decoded \(decoded.map { "\(Int($0.width))x\(Int($0.height))" })"
      )

      let beforeSwitch = Usage.now
      controller.showFile(at: 2)
      await controller.fileLoad?.value
      try await Self.waitUntilShown(controller)
      switching.append(Usage.now - beforeSwitch)
      controller.window?.close()
    }
    let megapixels = Double(width * height) / 1_000_000
    print("MEASURE images \(width)x\(height) (\(megapixels) MP each, JPEG)")
    print("MEASURE open \(Usage.minimum(opening))")
    print("MEASURE other-file \(Usage.minimum(switching))")
    print("MEASURE footprint-now \(Usage.footprint.now) MB peak \(Usage.footprint.peak) MB")
  }

  /// Waits until the window shows both images and has compared them.
  private static func waitUntilShown(_ controller: SessionWindowController) async throws {
    let images = try #require(controller.phase.images)
    await images.waitForComparison()
    for pane in images.panes.values {
      await pane.waitForRendition()
    }
    #expect(images.panes.values.allSatisfy { SampleImages.drawnSize(in: $0) != nil })
  }

  /// A photo-like JPEG of `width` by `height` pixels: gradients and circles from `seed`, the
  /// changed one with a square inverted.
  private static func photo(
    width: Int, height: Int, seed: Int, changed: Bool, in folder: URL
  ) throws -> URL {
    try SampleImages.write(
      width: width, height: height, as: .jpeg, named: "\(seed)-\(changed ? "new" : "old").jpg",
      in: folder
    ) { context in
      let colors = [
        CGColor(srgbRed: 0.1 * Double(seed), green: 0.4, blue: 0.7, alpha: 1),
        CGColor(srgbRed: 0.9, green: 0.6, blue: 0.2, alpha: 1),
      ]
      if let gradient = CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray,
        locations: [0, 1])
      {
        context.drawLinearGradient(
          gradient, start: .zero, end: CGPoint(x: width, y: height), options: [])
      }
      for index in 0..<40 {
        let side = CGFloat(width) / CGFloat(8 + index % 5)
        context.setFillColor(CGColor(gray: CGFloat(index % 7) / 7, alpha: 0.5))
        context.fillEllipse(
          in: CGRect(
            x: CGFloat((index * 7919 + seed * 104_729) % width),
            y: CGFloat((index * 6151 + seed * 15_485) % height), width: side, height: side))
      }
      if changed {
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: width / 3, y: height / 3, width: width / 20, height: height / 20))
      }
    }
  }
}

/// The processor time of the process and of the main thread.
private struct Usage: CustomStringConvertible {
  var process: Duration
  var mainThread: Duration

  static var now: Usage {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    let seconds = { (time: timeval) in
      Duration.seconds(time.tv_sec) + .microseconds(Int64(time.tv_usec))
    }
    return Usage(
      process: seconds(usage.ru_utime) + seconds(usage.ru_stime), mainThread: ThreadTime.now)
  }

  static func - (later: Usage, earlier: Usage) -> Usage {
    Usage(
      process: later.process - earlier.process, mainThread: later.mainThread - earlier.mainThread)
  }

  /// The smallest of each time among `usages`.
  static func minimum(_ usages: [Usage]) -> Usage {
    Usage(
      process: usages.map(\.process).min() ?? .zero,
      mainThread: usages.map(\.mainThread).min() ?? .zero)
  }

  var description: String {
    "process-cpu \(milliseconds(process)) ms main-thread-cpu \(milliseconds(mainThread)) ms"
  }

  private func milliseconds(_ duration: Duration) -> Int {
    Int(duration / .milliseconds(1))
  }

  /// The memory of the process now and at most so far, in megabytes.
  static var footprint: (now: Int, peak: Int) {
    var usage = rusage_info_v4()
    let result = withUnsafeMutablePointer(to: &usage) {
      $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
        proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
      }
    }
    guard result == 0 else { return (0, 0) }
    return (
      Int(usage.ri_phys_footprint >> 20), Int(usage.ri_lifetime_max_phys_footprint >> 20)
    )
  }
}
