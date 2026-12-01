import Foundation
import MergeModel
import SeamergeUI
import Testing

/// The settings as an earlier version left them in the user defaults, read by this version: every
/// setting that an update keeps has the value the user chose.
@MainActor
struct EarlierSettingsTests {
  @Test func everySettingThatVersionZeroTenWroteIsReadAsTheUserLeftIt() throws {
    let name = "SeamergeUITests.\(UUID().uuidString)"
    let defaults = UserDefaults.privateSuite(named: name)
    defer { defaults.removePersistentDomain(forName: name) }
    let domain = try #require(
      try PropertyListSerialization.propertyList(
        from: Data(Self.domainOfVersionZeroTen.utf8), format: nil)
        as? [String: Any])
    defaults.setPersistentDomain(domain, forName: name)

    let settings = UserSettings(defaults: defaults)

    #expect(settings.fontFamily == "Menlo")
    #expect(settings.fontSize == 15)
    #expect(settings.lineSpacing == .spacious)
    #expect(settings.tabWidth == 2)
    #expect(settings.comparisonMode == .ignoreAllWhitespace)
    #expect(!settings.showsBase)
    #expect(!settings.highlightsSyntax)
    #expect(settings.wrapsLines)
    #expect(!settings.alignsLines)
    #expect(settings.showsSingleColumn)
    #expect(settings.showsInvisibles)
    #expect(!settings.goesToNextChange)
    #expect(settings.enabledBuiltInIgnoreRules == [.timestamps, .memoryAddresses])
    #expect(
      settings.customIgnoreRules == [
        IgnoreRule(name: "Build number", pattern: #"build \d+"#, isEnabled: true),
        IgnoreRule(name: "Copyright year", pattern: #"© \d{4}"#, isEnabled: false),
      ])
  }

  /// The domain of the user defaults that version 0.10.0 wrote after the user changed every
  /// setting away from its standard and set up the Git integration, exported as XML.
  private static let domainOfVersionZeroTen = #"""
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <dict>
    	<key>CodeFontFamily</key>
    	<string>Menlo</string>
    	<key>CodeFontSize</key>
    	<real>15</real>
    	<key>ComparisonMode</key>
    	<string>ignoreAllWhitespace</string>
    	<key>ConnectsChanges</key>
    	<true/>
    	<key>EnabledBuiltInIgnoreRules</key>
    	<array>
    		<string>timestamps</string>
    		<string>memoryAddresses</string>
    	</array>
    	<key>GitIntegrationBackup</key>
    	<data>
    	eyJ2YWx1ZXMiOnsiZGlmZi50b29sIjoiS2FsZWlkb3Njb3BlIiwiZGlmZnRvb2wudHJ1
    	c3RFeGl0Q29kZSI6bnVsbCwibWVyZ2V0b29sLmtlZXBCYWNrdXAiOm51bGwsIm1lcmdl
    	LnRvb2wiOiJLYWxlaWRvc2NvcGUiLCJkaWZmdG9vbC5wcm9tcHQiOm51bGwsIm1lcmdl
    	dG9vbC5wcm9tcHQiOiJ0cnVlIn19
    	</data>
    	<key>HidesBase</key>
    	<true/>
    	<key>HighlightsNoSyntax</key>
    	<true/>
    	<key>IgnoreRules</key>
    	<array>
    		<dict>
    			<key>Enabled</key>
    			<true/>
    			<key>Name</key>
    			<string>Build number</string>
    			<key>Pattern</key>
    			<string>build \d+</string>
    		</dict>
    		<dict>
    			<key>Enabled</key>
    			<false/>
    			<key>Name</key>
    			<string>Copyright year</string>
    			<key>Pattern</key>
    			<string>© \d{4}</string>
    		</dict>
    	</array>
    	<key>LineSpacing</key>
    	<string>spacious</string>
    	<key>ShowsInvisibles</key>
    	<true/>
    	<key>ShowsSingleColumn</key>
    	<true/>
    	<key>StaysOnDecidedConflict</key>
    	<true/>
    	<key>TabWidth</key>
    	<integer>2</integer>
    	<key>WrapsLines</key>
    	<true/>
    </dict>
    </plist>
    """#
}
