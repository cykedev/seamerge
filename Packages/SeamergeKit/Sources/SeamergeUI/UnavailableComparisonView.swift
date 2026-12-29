import AppKit

/// What a comparison window shows in place of the lines of files it cannot compare: a title that
/// says so and a message with the reason and the next step, centered on the background of text.
///
/// For files that are not text, the view compares their bytes as long as it is in a window, and
/// says between the two how they differ.
@MainActor
final class UnavailableComparisonView: NSView {
  /// The fields of the title, of how the files differ and of the message, from the top.
  private let titleField = NSTextField(wrappingLabelWithString: "")
  private let findingField = NSTextField(wrappingLabelWithString: "")
  private let messageField = NSTextField(wrappingLabelWithString: "")

  /// The files whose bytes the view compares, until it knows how they differ.
  private var uncomparedFiles: BinaryComparison?

  /// The comparison of the bytes, which ends once the view leaves its window or the window
  /// closes.
  private(set) var comparison: Task<Void, Never>?

  /// Whether the view says that it compares the files, once that has taken a moment.
  let progress = ComparisonProgress()

  /// How the files differ, until VoiceOver has heard it.
  private var unspokenFinding: String?

  /// Tells VoiceOver how the files differ; by default an announcement of the window, after
  /// whatever it says about the file.
  lazy var announce: (String) -> Void = { [weak self] text in
    guard let window = self?.window else { return }
    NSAccessibility.post(
      element: window, notification: .announcementRequested,
      userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
  }

  /// Creates the view with `title` above `message`, if there is one.
  convenience init(title: String, message: String?) {
    self.init(BinaryComparison.Text(title: title, message: message))
  }

  /// Creates the view with `title` above `message`.
  convenience init(title: String, message: UnavailableMessage) {
    switch message {
    case .reason(let reason):
      self.init(title: title, message: reason)
    case .bytes(let files):
      self.init(files.textWhileComparing)
      uncomparedFiles = files
    }
  }

  private init(_ text: BinaryComparison.Text) {
    super.init(frame: .zero)
    titleField.font = .preferredFont(forTextStyle: .title3)
    findingField.font = .preferredFont(forTextStyle: .body)
    messageField.font = .preferredFont(forTextStyle: .body)
    let fields = [titleField, findingField, messageField]
    for field in fields {
      field.alignment = .center
      field.textColor = .labelColor
      field.isSelectable = false
    }
    // Two lines hold a shortened name in most scripts; the title of the window names the file too.
    titleField.maximumNumberOfLines = 2
    titleField.cell?.truncatesLastVisibleLine = true
    show(text)
    let stack = NSStackView(views: fields)
    stack.orientation = .vertical
    stack.spacing = WindowMetrics.unavailableSpacing
    stack.translatesAutoresizingMaskIntoConstraints = false
    addSubview(stack)
    NSLayoutConstraint.activate([
      stack.centerXAnchor.constraint(equalTo: centerXAnchor),
      stack.centerYAnchor.constraint(equalTo: centerYAnchor),
      stack.widthAnchor.constraint(lessThanOrEqualToConstant: WindowMetrics.unavailableWidth),
      stack.leadingAnchor.constraint(
        greaterThanOrEqualTo: leadingAnchor, constant: WindowMetrics.unavailableInset),
      stack.trailingAnchor.constraint(
        lessThanOrEqualTo: trailingAnchor, constant: -WindowMetrics.unavailableInset),
    ])
  }

  /// Such views are never archived.
  required init?(coder: NSCoder) {
    nil
  }

  override var wantsUpdateLayer: Bool { true }

  override func updateLayer() {
    layer?.backgroundColor = NSColor.textBackgroundColor.cgColor
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    NotificationCenter.default.removeObserver(
      self, name: NSWindow.willCloseNotification, object: nil)
    stopComparing()
    guard let window, uncomparedFiles != nil else { return }
    NotificationCenter.default.addObserver(
      self, selector: #selector(windowWillClose(_:)), name: NSWindow.willCloseNotification,
      object: window)
    compareFiles()
  }

  /// Tells VoiceOver how the files differ, once, if that is known and the window shows.
  ///
  /// Small files are compared before their window shows, which calls this as it does.
  func announceFindingOnce() {
    guard window?.isVisible == true, let finding = unspokenFinding else { return }
    unspokenFinding = nil
    announce(finding)
  }

  /// Ends the comparison, whose outcome no one would see any more.
  @objc private func windowWillClose(_ notification: Notification) {
    stopComparing()
  }

  private func stopComparing() {
    comparison?.cancel()
    comparison = nil
    progress.end()
  }

  /// Compares the bytes of the files and says how they differ; says meanwhile that it compares
  /// them if that takes a moment, so that small files show no words that go at once.
  private func compareFiles() {
    guard let files = uncomparedFiles else { return }
    progress.begin(after: ComparisonProgress.comparingAnewDelay) { [weak self] in
      self?.findingField.stringValue = String(
        localized: "Comparing…", bundle: .module,
        comment: "Comparison window: the bytes of files that are not text are being compared.")
    }
    comparison = Task { [weak self] in
      do {
        let text = try await files.compare()
        guard !Task.isCancelled, let self else { return }
        progress.end()
        uncomparedFiles = nil
        show(text)
        unspokenFinding = files.spokenText(of: text)
        announceFindingOnce()
      } catch {
        // The view left its window, and compares anew if it comes back.
      }
    }
  }

  private func show(_ text: BinaryComparison.Text) {
    titleField.stringValue = text.title
    findingField.stringValue = text.finding ?? ""
    findingField.isHidden = text.finding == nil
    messageField.stringValue = text.message ?? ""
    messageField.isHidden = text.message == nil
  }
}
