import Foundation
import GRDB
import Testing
@testable import WeightAlbum

struct RecordTextTests {
    let database: AppDatabase
    let tokyo = TimeZone(identifier: "Asia/Tokyo")!

    init() throws {
        database = try AppDatabase.empty()
    }

    /// 記録を足す。sets は (重さ, 回数, RPE, RIR)
    @discardableResult
    private func record(_ db: Database, _ exercise: Exercise, _ iso: String, memo: String = "", sets: [(Double, Int, Double?, Int?)] = []) throws -> WorkoutRecord {
        var record = WorkoutRecord(exerciseId: exercise.id!, performedAt: try Date(iso, strategy: .iso8601), timeZone: tokyo, memo: memo)
        try record.insert(db)
        for (i, (weight, reps, rpe, rir)) in sets.enumerated() {
            var set = WorkoutSet(recordId: record.id!, position: i, weight: weight, reps: reps, rpe: rpe, rir: rir)
            try set.insert(db)
        }
        return record
    }

    @Test func 種目ごとにまとめ_種目も記録も新しい順に並べる() throws {
        let text = try database.writer.write { db in
            var bench = Exercise(name: "ベンチプレス", part: .chest)
            try bench.insert(db)
            var squat = Exercise(name: "スクワット", part: .leg)
            try squat.insert(db)
            var unused = Exercise(name: "懸垂", part: .back)
            try unused.insert(db)
            try record(db, bench, "2026-12-06T11:05:00Z", sets: [(60, 10, nil, nil), (67.5, 8, nil, nil)])
            try record(db, bench, "2026-12-10T10:30:00Z", memo: "右肩に少し違和感", sets: [(60, 10, 7, nil), (70, 8, 8.5, 2)])
            try record(db, squat, "2026-12-11T11:10:00Z", sets: [(80, 8, nil, nil)])
            // メモだけの記録は出し、中身の無い記録は出さない
            try record(db, bench, "2026-12-03T10:50:00Z", memo: "肩が痛いので休んだ")
            try record(db, squat, "2026-12-01T10:00:00Z")
            return try RecordText.make(db, unit: .kg)
        }

        #expect(text == """
            筋トレの記録（全種目・全部・4回分）
            種目ごとに新しい順。
            セットは「番号. 重さ(kg) × 回数」。RPE・RIR は入れたときだけ。

            ■ スクワット（\(Part.leg.label)）
            2026/12/11 20:10
              1. 80 × 8

            ■ ベンチプレス（\(Part.chest.label)）
            2026/12/10 19:30
              1. 60 × 10  RPE 7
              2. 70 × 8  RPE 8.5  RIR 2
              メモ: 右肩に少し違和感
            2026/12/06 20:05
              1. 60 × 10
              2. 67.5 × 8
            2026/12/03 19:50
              メモ: 肩が痛いので休んだ

            """)
    }

    @Test func 種目を渡すと_その種目の記録だけにする() throws {
        let text = try database.writer.write { db in
            var bench = Exercise(name: "ベンチプレス", part: .chest)
            try bench.insert(db)
            var squat = Exercise(name: "スクワット", part: .leg)
            try squat.insert(db)
            try record(db, bench, "2026-12-10T10:30:00Z", memo: "1 行目\n2 行目", sets: [(60, 10, nil, nil)])
            try record(db, squat, "2026-12-11T11:10:00Z", sets: [(80, 8, nil, nil)])
            return try RecordText.make(db, exerciseId: bench.id!, unit: .kg)
        }

        #expect(text == """
            筋トレの記録（ベンチプレス・全部・1回分）
            新しい順。
            セットは「番号. 重さ(kg) × 回数」。RPE・RIR は入れたときだけ。

            ■ ベンチプレス（\(Part.chest.label)）
            2026/12/10 19:30
              1. 60 × 10
              メモ: 1 行目
                2 行目

            """)
    }
}

struct RecordShareTests {
    let tokyo = TimeZone(identifier: "Asia/Tokyo")!

    @Test func 共有するファイル名に種目名と共有した日の日付を入れる() throws {
        // 東京では 12 月 13 日の 8 時、UTC ではまだ 12 日
        let now = try Date("2026-12-12T23:00:00Z", strategy: .iso8601)
        #expect(RecordShare.fileName(exerciseName: nil, now: now, timeZone: tokyo) == "筋トレの記録-2026-12-13")
        #expect(RecordShare.fileName(exerciseName: "ベンチプレス", now: now, timeZone: tokyo) == "筋トレの記録-ベンチプレス-2026-12-13")
    }

    @Test func 種目名のスラッシュとコロンはハイフンにする() throws {
        let now = try Date("2026-03-05T03:00:00Z", strategy: .iso8601)
        #expect(RecordShare.fileName(exerciseName: "プッシュ/プル:A", now: now, timeZone: tokyo) == "筋トレの記録-プッシュ-プル-A-2026-03-05")
    }
}
