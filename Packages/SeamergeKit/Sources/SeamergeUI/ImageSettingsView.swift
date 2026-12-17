import SwiftUI

/// The form of the page Images of Settings: how the changes of images are drawn, which every
/// window shows at once, and how each new window of images starts.
struct ImageSettingsView: View {
  @Bindable var settings: UserSettings

  var body: some View {
    Form {
      Section {
        slider(
          Self.dimmingLabel, value: $settings.imageDimming, in: UserSettings.imageDimmings,
          text: Self.percentText)
        slider(
          Self.highlightOpacityLabel, value: $settings.imageHighlightOpacity,
          in: UserSettings.imageHighlightOpacities, text: Self.percentText)
      } header: {
        Text(
          "Changes", bundle: .module,
          comment: "Settings: heading of the group of how the changes of images are drawn.")
      } footer: {
        Text(SettingsView.appliesAtOnceNote)
      }
      Section {
        Picker(selection: $settings.imageView) {
          ForEach(ImageView.allCases, id: \.self) { view in
            Text(view.command.title).tag(view)
          }
        } label: {
          Text(
            "Open Comparisons In", bundle: .module,
            comment: "Settings: the view in which a new window shows images, such as Swipe.")
        }
        Toggle(SessionCommand.toggleChangeSpotlight.title, isOn: $settings.showsImageSpotlight)
        slider(
          SessionCommand.imageToleranceLabel, value: toleranceSelection, in: Self.tolerances
        ) { SessionWindowController.toleranceText(Float($0)) }
      } header: {
        Text(SettingsView.newWindowsHeading)
      } footer: {
        Text(
          "Each window starts like this; its footer changes only that window.", bundle: .module,
          comment: "Settings: note below the group of how a new window of images starts.")
      }
    }
    .formStyle(.grouped)
    .frame(width: WindowMetrics.settingsWidth)
    .fixedSize()
  }

  /// A slider named `label` for `value` within `range`, with the value it chooses after it as
  /// `text` says it, which VoiceOver reads as its value.
  ///
  /// The slider has no tick marks, which would crowd the form; Settings keep the value in whole
  /// percent, which the text after it shows.
  private func slider(
    _ label: String, value: Binding<CGFloat>, in range: ClosedRange<CGFloat>,
    text: @escaping (CGFloat) -> String
  ) -> some View {
    LabeledContent(label) {
      HStack(spacing: WindowMetrics.settingsValueSpacing) {
        Slider(value: value, in: range) {
          Text(label)
        }
        .labelsHidden()
        .accessibilityValue(text(value.wrappedValue))
        Text(text(value.wrappedValue))
          .monospacedDigit()
          .foregroundStyle(.secondary)
          .frame(width: WindowMetrics.settingsValueWidth, alignment: .trailing)
          .accessibilityHidden(true)
      }
    }
  }

  /// The tolerance of a new window as the slider shows and changes it.
  var toleranceSelection: Binding<CGFloat> {
    Binding(
      get: { CGFloat(settings.imageTolerance) },
      set: { settings.imageTolerance = Float($0) })
  }

  /// The tolerances the slider offers, as Settings keeps them.
  private static let tolerances = 0...CGFloat(UserSettings.imageTolerances.upperBound)

  /// `share`, from 0 to 1, in whole percent, such as 25 %.
  static func percentText(_ share: CGFloat) -> String {
    let percent = Int((share * 100).rounded())
    return String(
      localized: "\(percent) %", bundle: .module,
      comment: "Settings: a share in percent after a slider, such as 25 %.")
  }

  /// The name of the slider of how strongly the spotlight dims.
  static var dimmingLabel: String {
    String(
      localized: "Spotlight Dimming", bundle: .module,
      comment: "Settings: how strongly Spotlight Changes dims the images around their changes.")
  }

  /// The name of the slider of how opaque the magenta of Highlight lies.
  static var highlightOpacityLabel: String {
    String(
      localized: "Highlight Opacity", bundle: .module,
      comment: "Settings: how opaque the magenta of the view Highlight lies over changed pixels.")
  }
}
