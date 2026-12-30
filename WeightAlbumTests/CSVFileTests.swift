import Foundation
import Testing
@testable import WeightAlbum

struct CSVFileTests {
    @Test func 書き出すファイル名に書き出した日の日付を入れる() throws {
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        // 東京では 12 月 13 日の 8 時、UTC ではまだ 12 日
        let now = try Date("2026-12-12T23:00:00Z", strategy: .iso8601)
        #expect(CSVFile.recordsName(now: now, timeZone: tokyo) == "workout-log-2026-12-13")
        #expect(CSVFile.recordsName(now: now, timeZone: TimeZone(identifier: "UTC")!) == "workout-log-2026-12-12")
    }

    @Test func 月と日は2桁にそろえる() throws {
        let now = try Date("2026-03-05T12:00:00Z", strategy: .iso8601)
        #expect(CSVFile.recordsName(now: now, timeZone: TimeZone(identifier: "UTC")!) == "workout-log-2026-03-05")
    }

    @Test func 書き出すCSVの先頭にUTF8のBOMを付ける() {
        let data = CSVFile.data("種目\r\n")
        #expect(Array(data.prefix(3)) == [0xEF, 0xBB, 0xBF])
        #expect(String(decoding: data.dropFirst(3), as: UTF8.self) == "種目\r\n")
    }

    @Test func 書き出したCSVはBOMを付けたまま読み込める() throws {
        let data = CSVFile.data(CSVImport.sample(unit: .kg))
        let records = try CSVImport.records(data, guideUnit: .kg).get()
        #expect(!records.isEmpty)
    }
}
