import Foundation
import Testing
@testable import WeightAlbum

/// 日本語と英語の出し分け。単体テストは日本語で回るので、英語は言語を渡すか、英語の文字の一覧を直接読んで確かめる
struct LocalizationTests {
    /// アプリに入った、その言語の文字の一覧。数で形の変わる文は stringsdict に入る
    private func table(_ language: String) throws -> [String: Any] {
        var table: [String: Any] = [:]
        for type in ["strings", "stringsdict"] {
            guard let path = Bundle.main.path(forResource: "Localizable", ofType: type, inDirectory: nil, forLocalization: language) else { continue }
            let contents = try #require(NSDictionary(contentsOfFile: path) as? [String: Any])
            table.merge(contents) { value, _ in value }
        }
        return table
    }

    @Test func 日本語と英語があり_どちらでもない端末では英語になる() {
        #expect(Set(Bundle.main.localizations).isSuperset(of: ["ja", "en"]))
        #expect(Bundle.preferredLocalizations(from: Bundle.main.localizations.filter { $0 != "Base" }, forPreferences: ["en-US"]) == ["en"])
        #expect(Bundle.main.developmentLocalization == "en")
        #expect(AppLanguage.current == .japanese)
    }

    @Test func どの文字にも日本語と英語があり_英語に日本語が残っていない() throws {
        let japanese = try table("ja"), english = try table("en")
        #expect(!english.isEmpty)
        #expect(Set(japanese.keys) == Set(english.keys))
        let untranslated = english.filter { "\($0.value)".contains(/[ぁ-んァ-ヶ一-龠]/) }
        #expect(untranslated.keys.sorted() == [])
    }

    @Test func 英語の日付は端末の地域の並びで出す() throws {
        let date = try Date("2026-12-09T09:30:00Z", strategy: .iso8601)
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        let us = Locale(identifier: "en_US"), uk = Locale(identifier: "en_GB")
        #expect(Format.date(date, timeZone: tokyo, language: .english, locale: us) == "Dec 9, 2026")
        #expect(Format.date(date, timeZone: tokyo, weekday: true, language: .english, locale: us) == "Wed, Dec 9, 2026")
        #expect(Format.date(date, timeZone: tokyo, language: .english, locale: uk) == "9 Dec 2026")
        #expect(Format.shortDate(date, timeZone: tokyo, now: date, language: .english, locale: us) == "Wed, 12/9")
        #expect(Format.monthDay(LocalDay(date, timeZone: tokyo), language: .english, locale: us) == "12/9")
    }

    @Test func CSVと文章の日付は言語によらず同じ形にする() throws {
        let date = try Date("2026-12-09T09:30:00Z", strategy: .iso8601)
        #expect(Format.numericDateTime(date, timeZone: TimeZone(identifier: "Asia/Tokyo")!) == "2026/12/09 18:30")
    }

    @Test(arguments: AppLanguage.allCases)
    func どちらの言語で書き出したCSVも読み込める(language: AppLanguage) throws {
        let records = try CSVImport.records(CSVExport.text(CSVImport.sampleLines(in: language, unit: .kg)), guideUnit: .kg).get()
        #expect(records.map(\.part) == [.chest, .back])
        #expect(records.map(\.sets.count) == [2, 1])
    }

    @Test func 部位の英語の名前は大文字と小文字を区別せずに読む() {
        #expect(Part(csvLabel: "chest") == .chest)
        #expect(Part(csvLabel: "SHOULDERS") == .shoulder)
        #expect(Part(csvLabel: "背中") == .back)
        #expect(Part(csvLabel: "neck") == nil)
    }

    @Test func 小数点がカンマの地域のキーパッドでも小数を打てる() {
        #expect(NumberInput.decimal("102,5", decimalSeparator: ",") == "102.5")
        #expect(NumberInput.decimal("1,000", decimalSeparator: ".") == "1000")
    }
}
