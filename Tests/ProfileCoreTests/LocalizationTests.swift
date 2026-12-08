import Foundation
import XCTest
@testable import ProfileCore

final class LocalizationTests: XCTestCase {
    private func strings(for language: String) throws -> [String: String] {
        let url = try XCTUnwrap(L10n.resources.url(forResource: "Localizable", withExtension: "strings",
                                                   subdirectory: nil, localization: language))
        let data = try Data(contentsOf: url)
        return try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
    }

    func testLanguagesHaveMatchingKeysAndFormatArguments() throws {
        let english = try strings(for: "en")
        let chinese = try strings(for: "zh-Hans")
        XCTAssertEqual(Set(english.keys), Set(chinese.keys))
        XCTAssertEqual(english["Search profiles…"], "Search profiles…")
        XCTAssertEqual(chinese["Search profiles…"], "搜索个人资料…")
        for (key, value) in english {
            let translation = try XCTUnwrap(chinese[key])
            XCTAssertFalse(translation.isEmpty, key)
            XCTAssertEqual(value.components(separatedBy: "%@").count,
                           translation.components(separatedBy: "%@").count, key)
        }
    }
}
