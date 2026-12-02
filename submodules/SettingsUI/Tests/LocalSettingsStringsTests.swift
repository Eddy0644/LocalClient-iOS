import XCTest
import TelegramCore
@testable import SettingsUI

final class LocalSettingsStringsTests: XCTestCase {
    func testChineseVariantsAndEnglishFallback() {
        let chinese = LocalSettingsStrings(languageCode: "zh-Hans")
        let english = LocalSettingsStrings(languageCode: "en")
        XCTAssertEqual(chinese[.ghostTitle], "隐身模式")
        XCTAssertEqual(english[.ghostTitle], "Ghost Mode")
        for language in ["zh-Hant", "zh_TW", "ZH-CN", "zh-hans-raw"] {
            XCTAssertEqual(LocalSettingsStrings(languageCode: language), chinese)
        }
        for language in ["de", "ru", "es", "", "en-US"] {
            let fallback = LocalSettingsStrings(languageCode: language)
            for key in LocalSettingsStrings.Key.allCases {
                XCTAssertEqual(fallback[key], english[key])
            }
        }
    }

    func testEveryBuiltInLabelHasBothTranslations() {
        let english = LocalSettingsStrings(languageCode: "en")
        let chinese = LocalSettingsStrings(languageCode: "zh")
        for key in LocalSettingsStrings.Key.allCases {
            XCTAssertFalse(english[key].isEmpty, "\(key)")
            XCTAssertFalse(chinese[key].isEmpty, "\(key)")
            XCTAssertNotEqual(english[key], chinese[key], "\(key)")
        }
        XCTAssertNotEqual(english, chinese)
    }

    func testCustomPacksUseChinesePrimaryOrBaseLanguage() {
        let chinese = LocalSettingsStrings(languageCode: "zh-Hans")
        let english = LocalSettingsStrings(languageCode: "en")
        XCTAssertEqual(LocalSettingsStrings(languageCode: "custom-pack", baseLanguageCode: "zh-Hans"), chinese)
        XCTAssertEqual(LocalSettingsStrings(languageCode: "custom-pack", baseLanguageCode: "zh-Hant"), chinese)
        XCTAssertEqual(LocalSettingsStrings(languageCode: "zh-custom", baseLanguageCode: "en"), chinese)
        XCTAssertEqual(LocalSettingsStrings(languageCode: "custom-pack", baseLanguageCode: "ru"), english)
        XCTAssertEqual(LocalSettingsStrings(languageCode: "custom-pack", baseLanguageCode: nil), english)
    }

    func testUserCountZeroOneAndMany() {
        let english = LocalSettingsStrings(languageCode: "en")
        let chinese = LocalSettingsStrings(languageCode: "zh-Hans")
        XCTAssertEqual(english.userCount(0), "No Users")
        XCTAssertEqual(english.userCount(1), "1 User")
        XCTAssertEqual(english.userCount(12), "12 Users")
        XCTAssertEqual(chinese.userCount(0), "0 位用户")
        XCTAssertEqual(chinese.userCount(1), "1 位用户")
        XCTAssertEqual(chinese.userCount(12), "12 位用户")
    }

    func testGhostCountIsAnIndependentSwitchCountNotAPresetLevel() {
        XCTAssertEqual(GhostModeOption.allCases.count, 5)
        for option in GhostModeOption.allCases {
            var preferences = GhostModePreferences()
            XCTAssertEqual(preferences.enabledCount, 0)
            option.update(&preferences, value: true)
            XCTAssertEqual(preferences.enabledCount, 1)
            for other in GhostModeOption.allCases {
                XCTAssertEqual(other.value(in: preferences), other == option)
            }
            XCTAssertEqual(LocalSettingsStrings(languageCode: "en").enabledCount(preferences.enabledCount), "1/5 Enabled")
            XCTAssertEqual(LocalSettingsStrings(languageCode: "zh").enabledCount(preferences.enabledCount), "已开启 1/5")
            option.update(&preferences, value: false)
            XCTAssertEqual(preferences, GhostModePreferences())
        }
        var preferences = GhostModePreferences()
        for option in GhostModeOption.allCases {
            option.update(&preferences, value: true)
        }
        XCTAssertEqual(preferences.enabledCount, 5)
        XCTAssertEqual(LocalSettingsStrings(languageCode: "en").enabledCount(0), "0/5 Enabled")
        XCTAssertEqual(LocalSettingsStrings(languageCode: "en").enabledCount(5), "5/5 Enabled")
    }

}
