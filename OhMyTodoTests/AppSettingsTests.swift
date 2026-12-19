import XCTest
@testable import OhMyTodo

@MainActor
final class AppSettingsTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        suiteName = "com.ohmytodo.settings.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() async throws {
        if let suiteName {
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
        }
    }

    func testDefaultValues() {
        let settings = AppSettings(userDefaults: defaults, applySystemAppearance: false)

        XCTAssertEqual(settings.appearanceMode, .system)
        XCTAssertEqual(settings.accentTheme, .blue)
        XCTAssertEqual(settings.glassStyle, .vivid)
        XCTAssertEqual(settings.fontStyle, .rounded)
        XCTAssertEqual(settings.customFontFamily, "")
        XCTAssertEqual(settings.fontSize, 16.0)
        XCTAssertEqual(settings.fontScale, 1.0)
        XCTAssertFalse(settings.alwaysOnTop)
        XCTAssertTrue(settings.showMenuBarIcon)
        XCTAssertFalse(settings.iCloudSyncEnabled)
    }

    func testLanguageChoiceIsLocalPersistentAndResettable() {
        let settings = AppSettings(userDefaults: defaults, applySystemAppearance: false)
        XCTAssertEqual(settings.language, .system)
        XCTAssertEqual(settings.language.resolved(preferredLanguages: ["fr", "en-GB"]), .english)
        XCTAssertEqual(settings.language.resolved(preferredLanguages: ["zh-Hans-CN", "en"]), .simplifiedChinese)
        settings.language = .english
        let reloaded = AppSettings(userDefaults: defaults, applySystemAppearance: false)
        XCTAssertEqual(reloaded.language.resolved(preferredLanguages: ["zh"]), .english)
        XCTAssertEqual(reloaded.language.text("隐私政策"), "Privacy Policy")
        XCTAssertEqual(AppLanguage.simplifiedChinese.text("隐私政策"), "隐私政策")
        reloaded.resetToDefaults()
        XCTAssertEqual(AppLanguage.saved(in: defaults), .system)
    }

    func testPersistenceAcrossReinitialization() {
        let settings = AppSettings(userDefaults: defaults, applySystemAppearance: false)
        settings.appearanceMode = .dark
        settings.accentTheme = .indigo
        settings.glassStyle = .frosted
        settings.fontStyle = .serif
        settings.customFontFamily = "PingFang SC"
        settings.fontSize = 19.0
        settings.alwaysOnTop = true
        settings.showMenuBarIcon = false
        settings.iCloudSyncEnabled = true

        let reloaded = AppSettings(userDefaults: defaults, applySystemAppearance: false)
        XCTAssertEqual(reloaded.appearanceMode, .dark)
        XCTAssertEqual(reloaded.accentTheme, .indigo)
        XCTAssertEqual(reloaded.glassStyle, .frosted)
        XCTAssertEqual(reloaded.fontStyle, .serif)
        XCTAssertEqual(reloaded.customFontFamily, "PingFang SC")
        XCTAssertEqual(reloaded.fontSize, 19.0)
        XCTAssertTrue(reloaded.alwaysOnTop)
        XCTAssertFalse(reloaded.showMenuBarIcon)
        XCTAssertTrue(reloaded.iCloudSyncEnabled)
    }

    func testFontSizeClampingAndScale() {
        let settings = AppSettings(userDefaults: defaults, applySystemAppearance: false)

        settings.fontSize = 8.0
        XCTAssertEqual(settings.fontSize, AppSettings.minFontSize)

        settings.fontSize = 40.0
        XCTAssertEqual(settings.fontSize, AppSettings.maxFontSize)

        settings.fontSize = 20.0
        XCTAssertEqual(settings.fontScale, 1.25, accuracy: 0.0001)
    }

    func testResetToDefaultsRestoresAndPersistsAllFields() {
        let settings = AppSettings(userDefaults: defaults, applySystemAppearance: false)
        settings.appearanceMode = .light
        settings.accentTheme = .pink
        settings.glassStyle = .subtle
        settings.fontStyle = .monospaced
        settings.customFontFamily = "Menlo"
        settings.fontSize = 21.0
        settings.alwaysOnTop = true
        settings.showMenuBarIcon = false
        settings.iCloudSyncEnabled = true

        settings.resetToDefaults()

        let reloaded = AppSettings(userDefaults: defaults, applySystemAppearance: false)
        XCTAssertEqual(reloaded.appearanceMode, .system)
        XCTAssertEqual(reloaded.accentTheme, .blue)
        XCTAssertEqual(reloaded.glassStyle, .vivid)
        XCTAssertEqual(reloaded.fontStyle, .rounded)
        XCTAssertEqual(reloaded.customFontFamily, "")
        XCTAssertEqual(reloaded.fontSize, 16.0)
        XCTAssertFalse(reloaded.alwaysOnTop)
        XCTAssertTrue(reloaded.showMenuBarIcon)
        XCTAssertFalse(reloaded.iCloudSyncEnabled)
    }

    func testMacBackdropCacheReusesRenderedBitmapByThemeStyleAndPolarity() {
        let vividDarkA = MacBackdropCache.image(accentTheme: .blue, style: .vivid, isDark: true)
        let vividDarkB = MacBackdropCache.image(accentTheme: .blue, style: .vivid, isDark: true)
        let vividLight = MacBackdropCache.image(accentTheme: .blue, style: .vivid, isDark: false)
        let frostedDark = MacBackdropCache.image(accentTheme: .indigo, style: .frosted, isDark: true)

        XCTAssertTrue(vividDarkA === vividDarkB)
        XCTAssertFalse(vividDarkA === vividLight)
        XCTAssertFalse(vividDarkA === frostedDark)
        XCTAssertEqual(vividDarkA.size.width, 240)
        XCTAssertEqual(vividDarkA.size.height, 320)
        XCTAssertFalse(vividDarkA.representations.isEmpty)
    }
}
