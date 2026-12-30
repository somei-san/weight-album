import Foundation
import Testing
@testable import WeightAlbum

struct AnalysisTests {
    let today: LocalDay

    init() throws {
        today = LocalDay(try Date("2026-10-17T12:00:00Z", strategy: .iso8601), timeZone: .gmt)
    }

    /// 日付ごとに、重さ value kg × 1 回のセット 1 つの記録を、古い順に作る
    private func summaries(_ items: [(day: String, value: Double)]) throws -> [RecordSummary] {
        try items.map { item in
            RecordSummary(record: WorkoutRecord(exerciseId: 0, performedAt: try Date(item.day + "T12:00:00Z", strategy: .iso8601), timeZone: .gmt),
                          sets: [WorkoutSet(recordId: 0, position: 0, weight: item.value, reps: 1)])
        }
    }

    private func values(_ points: [AnalysisView.Point]) -> [Double] {
        points.map(\.value)
    }

    @Test func 指標は推定1RMと最大重量とボリュームから選ぶ() throws {
        let record = WorkoutRecord(exerciseId: 0, performedAt: try Date("2026-10-10T12:00:00Z", strategy: .iso8601), timeZone: .gmt)
        let s = [RecordSummary(record: record, sets: [
            WorkoutSet(recordId: 0, position: 0, weight: 100, reps: 5),
            WorkoutSet(recordId: 0, position: 1, weight: 90, reps: 10),
        ])]
        func value(_ metric: AnalysisView.Metric) -> [Double] {
            values(AnalysisView.points(s, metric: metric, range: .all, display: .raw, today: today, unit: .kg))
        }
        // 90kg × 10 回の推定 1RM 120 が、100kg × 5 回の 112.5 より高い
        #expect(value(.estimated1RM) == [120])
        #expect(value(.maxWeight) == [100])
        #expect(value(.volume) == [1400])
    }

    @Test func ポンドでは_線と点の値をポンドにする() throws {
        let kilograms = WeightUnit.lb.toKilograms(225)
        let s = try summaries([("2026-10-01", kilograms), ("2026-10-08", kilograms)])
        for display in AnalysisView.Display.allCases {
            let points = AnalysisView.points(s, metric: .maxWeight, range: .all, display: display, today: today, unit: .lb)
            #expect(points.map { Format.decimal($0.value) } == ["225.0", "225.0"])
            #expect(points.map { Format.decimal($0.recorded) } == ["225.0", "225.0"])
        }
    }

    @Test func 記録ごとは各記録の値をそのまま出す() throws {
        let s = try summaries([("2026-10-01", 100), ("2026-10-08", 110)])
        #expect(values(AnalysisView.points(s, metric: .maxWeight, range: .all, display: .raw, today: today, unit: .kg)) == [100, 110])
        #expect(values(AnalysisView.points(s, metric: .volume, range: .all, display: .raw, today: today, unit: .kg)) == [100, 110])
    }

    @Test func 移動平均はその記録を含む直近5回の平均で_5回に満たない間はそれまでの全記録の平均() throws {
        let s = try summaries((1...7).map { (String(format: "2026-10-%02d", $0), Double($0 * 10)) })
        #expect(values(AnalysisView.points(s, metric: .maxWeight, range: .all, display: .movingAverage, today: today, unit: .kg))
            == [10, 15, 20, 25, 30, 40, 50])
    }

    @Test func 期間はnか月前の翌日からの記録に絞る() throws {
        let s = try summaries([("2026-08-01", 1), ("2026-09-17", 2), ("2026-09-18", 3), ("2026-10-17", 4)])
        #expect(values(AnalysisView.points(s, metric: .maxWeight, range: .month1, display: .raw, today: today, unit: .kg)) == [3, 4])
        #expect(values(AnalysisView.points(s, metric: .maxWeight, range: .month3, display: .raw, today: today, unit: .kg)) == [1, 2, 3, 4])
        #expect(values(AnalysisView.points(s, metric: .maxWeight, range: .all, display: .raw, today: today, unit: .kg)) == [1, 2, 3, 4])
    }

    @Test func 期間で絞っても移動平均は期間より前の記録も含めて求める() throws {
        let s = try summaries([("2026-08-01", 10), ("2026-09-01", 20), ("2026-10-10", 30)])
        #expect(values(AnalysisView.points(s, metric: .maxWeight, range: .month1, display: .movingAverage, today: today, unit: .kg)) == [20])
    }

    @Test func Proでなければ3か月までの期間と記録ごとの表示だけを出す() {
        #expect(AnalysisView.Range.allCases.map { $0.available(isPro: false) } == [.month1, .month3, .month3, .month3, .month3])
        #expect(AnalysisView.Display.allCases.map { $0.available(isPro: false) } == [.raw, .raw, .raw])
        #expect(AnalysisView.Range.allCases.map { $0.available(isPro: true) } == AnalysisView.Range.allCases)
        #expect(AnalysisView.Display.allCases.map { $0.available(isPro: true) } == AnalysisView.Display.allCases)
    }

    @Test func 期間に記録が無ければ点は無い() throws {
        let s = try summaries([("2025-01-01", 100)])
        #expect(AnalysisView.points(s, metric: .maxWeight, range: .year1, display: .raw, today: today, unit: .kg).isEmpty)
    }

    @Test func 代表線は1回だけの外れ値に引っぱられない() throws {
        let s = try summaries((1...9).map { (String(format: "2026-10-%02d", $0), $0 == 5 ? 1000 : 100) })
        let points = AnalysisView.points(s, metric: .maxWeight, range: .all, display: .trend, today: today, unit: .kg)
        #expect(values(points) == Array(repeating: 100, count: 9))
        // 後ろに出す点は、外れ値も元の記録のまま
        #expect(points.map(\.recorded) == [100, 100, 100, 100, 1000, 100, 100, 100, 100])
    }

    @Test func 代表線は最後の記録が外れ値でも引っぱられない() throws {
        let s = try summaries((1...6).map { (String(format: "2026-10-%02d", $0), $0 == 6 ? 1000 : 100) })
        #expect(values(AnalysisView.points(s, metric: .maxWeight, range: .all, display: .trend, today: today, unit: .kg)) == Array(repeating: 100, count: 6))
    }

    @Test func 代表線は90日を超えて空いた前後の記録を混ぜない() throws {
        let s = try summaries([("2026-01-01", 100), ("2026-01-08", 100), ("2026-10-01", 50), ("2026-10-08", 50)])
        #expect(values(AnalysisView.points(s, metric: .maxWeight, range: .all, display: .trend, today: today, unit: .kg)) == [100, 100, 50, 50])
    }

    @Test func 期間で絞っても代表線は期間より前の記録も含めて求める() throws {
        let s = try summaries([("2026-09-01", 10), ("2026-09-08", 10), ("2026-10-10", 40)])
        #expect(values(AnalysisView.points(s, metric: .maxWeight, range: .month1, display: .trend, today: today, unit: .kg)) == [10])
    }

    @Test func 記録が1件だけでも代表線の値を出す() throws {
        let s = try summaries([("2026-10-01", 100)])
        #expect(values(AnalysisView.points(s, metric: .maxWeight, range: .all, display: .trend, today: today, unit: .kg)) == [100])
    }
}
