import Foundation
import GRDB
import Testing
@testable import WeightAlbum

struct WeightUnitTests {
    let tokyo = TimeZone(identifier: "Asia/Tokyo")!

    private func set(_ kilograms: Double, _ reps: Int = 5) -> WorkoutSet {
        WorkoutSet(recordId: 0, position: 0, weight: kilograms, reps: reps)
    }

    @Test(arguments: [("ja_JP", WeightUnit.kg), ("en_US", .lb), ("en_GB", .kg), ("de_DE", .kg)])
    func 初めて開いたときの単位は端末の地域に合わせる(locale: String, unit: WeightUnit) {
        #expect(WeightUnit.initial(for: Locale(identifier: locale)) == unit)
    }

    @Test func 初めの単位は一度だけ保存し_選んだ単位や前の地域の単位を書き換えない() throws {
        let name = "WeightUnitTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        WeightUnit.saveInitial(in: defaults, locale: Locale(identifier: "en_US"))
        #expect(defaults.string(forKey: SettingsKey.weightUnit) == "lb")
        WeightUnit.saveInitial(in: defaults, locale: Locale(identifier: "ja_JP"))
        #expect(defaults.string(forKey: SettingsKey.weightUnit) == "lb")
    }

    @Test func どちらの単位でも_打てる重さは保存しても打ったとおりに出る() {
        // 0.25 刻みと、小数 2 桁の端数
        let values = stride(from: 0, through: 999.75, by: 0.25).map { $0 } + [0.01, 2.2, 45.35, 132.27, 999.99]
        for unit in WeightUnit.allCases {
            let wrong = values.filter { Format.weight(unit.toKilograms($0), unit: unit) != Format.number($0) }
            #expect(wrong == [])
        }
        #expect(Format.weight(WeightUnit.lb.toKilograms(135), unit: .lb) == "135")
        #expect(Format.weight(WeightUnit.lb.toKilograms(1102.25), unit: .lb) == "1102.25")
    }

    @Test func ほかの単位で打った重さは_端数を小数1桁に丸めて出す() {
        #expect(Format.weight(100, unit: .lb) == "220.5")
        #expect(Format.weight(60, unit: .lb) == "132.3")
        #expect(Format.weight(0, unit: .lb) == "0")
        #expect(Format.weight(WeightUnit.lb.toKilograms(135), unit: .kg) == "61.2")
        #expect(Format.weight(102.25, unit: .kg) == "102.25")
    }

    @Test func 書き出しの数字は_どちらの単位で読み直しても同じ重さに戻る() {
        let typedInKilograms = stride(from: 0, through: 300, by: 0.25).map { $0 }
        let typedInPounds = stride(from: 0, through: 700, by: 0.25).map { WeightUnit.lb.toKilograms($0) }
        for unit in WeightUnit.allCases {
            let changed = (typedInKilograms + typedInPounds).filter { unit.toKilograms(Double(unit.exactText($0))!) != $0 }
            #expect(changed == [])
        }
        #expect(WeightUnit.lb.exactText(WeightUnit.lb.toKilograms(135)) == "135")
        #expect(WeightUnit.lb.exactText(WeightUnit.lb.toKilograms(2.5)) == "2.5")
        #expect(WeightUnit.kg.exactText(62.5) == "62.5")
    }

    @Test func 履歴とセットの右の値をポンドで出す() {
        let kilograms = WeightUnit.lb.toKilograms(135)
        let summary = RecordSummary(record: WorkoutRecord(exerciseId: 0, performedAt: Date()), sets: [set(kilograms), set(kilograms)])
        #expect(HistoryColumn.volume.value(summary, unit: .lb) == "1350")
        #expect(HistoryColumn.estimated1RM.value(summary, unit: .lb) == "151.9")
        #expect(HistoryColumn.maxWeight.value(summary, unit: .lb) == "135.0")
        #expect(HistoryColumn.topSet.value(summary, unit: .lb) == "135×5")
        #expect(HistoryColumn.volume.heading(.lb) == "ボリューム(lb)")
        #expect(HistoryColumn.setCount.heading(.lb) == "セット数")
        #expect(SetTrailing.volume.text(weight: kilograms, reps: 5, unit: .lb) == "675lb")
        #expect(SetTrailing.estimated1RM.text(weight: kilograms, reps: 5, unit: .lb) == "1RM 151.9lb")
        #expect(Format.sets(summary.sets, unit: .lb) == "135lb×5×2")
    }

    @Test func ポンドの重さは整数4桁まで打てる() {
        #expect(NumberInput.weight("1102.255", unit: .lb) == "1102.25")
        #expect(NumberInput.weight("12345", unit: .lb) == "1234")
        // 規定の桁数で打つ欄では、kg と同じく 3 桁で小数部に回す
        #expect(NumberInput.weightInsertingDot(old: "13", new: "1355", integer: 3, unit: .lb) == "135.5")
        #expect(NumberInput.weightInsertingDot(old: "097", new: "0975", integer: 3, unit: .lb) == "097.5")
    }

    // MARK: - CSV と共有

    /// kg で打ったセットとポンドで打ったセットが混ざった記録を入れる
    private func insertMixedRecord(_ db: Database) throws {
        var bench = Exercise(name: "ベンチプレス", part: .chest)
        try bench.insert(db)
        var record = WorkoutRecord(exerciseId: bench.id!, performedAt: try Date("2026-11-01T10:30:00Z", strategy: .iso8601), timeZone: tokyo)
        try record.insert(db)
        for (i, weight) in [100, 62.5, WeightUnit.lb.toKilograms(135), WeightUnit.lb.toKilograms(137.25)].enumerated() {
            var set = WorkoutSet(recordId: record.id!, position: i, weight: weight, reps: 5, rpe: 8.5)
            try set.insert(db)
        }
    }

    @Test(arguments: WeightUnit.allCases, AppLanguage.allCases)
    func 書き出したCSVを読み込み直しても重さが変わらない(unit: WeightUnit, language: AppLanguage) throws {
        let weights = { (db: Database) in try WorkoutSet.order(Column("position")).fetchAll(db).map(\.weight) }
        let (csv, before) = try AppDatabase.empty().writer.write { db in
            try insertMixedRecord(db)
            return (try CSVExport.make(db, language: language, unit: unit), try weights(db))
        }
        #expect(csv.contains(language == .japanese ? "重さ(\(unit.label))" : "Weight (\(unit.label))"))
        // 設定の単位と違う単位の CSV でも、見出しの単位で読む
        for guideUnit in WeightUnit.allCases {
            let after = try AppDatabase.empty().writer.write { db in
                try CSVImport.save(db, try CSVImport.records(csv, guideUnit: guideUnit).get(), timeZone: tokyo)
                return try weights(db)
            }
            #expect(after == before)
        }
    }

    @Test func 見本のCSVはポンドでも読み込める() throws {
        let records = try CSVImport.records(CSVImport.sample(unit: .lb), guideUnit: .lb).get()
        #expect(records[0].sets.map { Format.weight($0.weight, unit: .lb) } == ["135", "140"])
    }

    @Test func 共有する文章は選んだ単位で書く() throws {
        let text = try AppDatabase.empty().writer.write { db in
            try insertMixedRecord(db)
            return try RecordText.make(db, unit: .lb)
        }
        #expect(text.contains("重さ(lb) × 回数"))
        #expect(text.contains("  1. 220.5 × 5  RPE 8.5\n"))
        #expect(text.contains("  3. 135 × 5  RPE 8.5\n"))
    }
}

/// ポンドで開いた記録の画面
@MainActor
struct PoundRecordModelTests {
    let database: AppDatabase

    init() throws {
        database = try AppDatabase.empty()
    }

    /// 今日の記録を 1 つ入れ、ポンドで開く。重さは kg
    private func open(_ weights: [Double]) async throws -> RecordModel {
        let recordId = try await database.writer.write { db in
            var exercise = Exercise(name: "ベンチプレス", part: .chest)
            try exercise.insert(db)
            var record = WorkoutRecord(exerciseId: exercise.id!, performedAt: Clock.now())
            try record.insert(db)
            for (i, weight) in weights.enumerated() {
                var set = WorkoutSet(recordId: record.id!, position: i, weight: weight, reps: 5)
                try set.insert(db)
            }
            return record.id!
        }
        let model = RecordModel()
        try await model.load(.existing(recordId: recordId), database: database, unit: .lb)
        return model
    }

    private func savedWeights() throws -> [Double] {
        try database.reader.read { db in try WorkoutSet.order(Column("position")).fetchAll(db).map(\.weight) }
    }

    @Test func ポンドで打った値はkgで保存し_開き直しても打ったとおりに出る() async throws {
        let model = try await open([])
        let row = model.rows[0].id
        model.setValue(row, \.weight, "135")
        model.setValue(row, \.reps, "5")
        #expect(try savedWeights() == [61.23496995])

        let reopened = RecordModel()
        try await reopened.load(.existing(recordId: model.record!.id!), database: database, unit: .lb)
        #expect(reopened.rows[0].weight == "135")
    }

    @Test func kgの記録をポンドで開いて回数だけを直しても_重さは変わらない() async throws {
        let model = try await open([100])
        let row = model.rows[0].id
        #expect(model.value(row, \.weight) == "220.5")
        model.setValue(row, \.reps, "6")
        model.tidy(row)
        model.setValue(row, \.weight, "")
        model.restoreIfCleared(row)
        model.setValue(row, \.reps, "7")
        #expect(try savedWeights() == [100])
        // 打ち直せば、打った重さになる
        model.setValue(row, \.weight, "225")
        #expect(try savedWeights() == [WeightUnit.lb.toKilograms(225)])
    }

    @Test func 上の行やいちばん下のセットを写すと_丸める前の重さを写す() async throws {
        let model = try await open([100])
        #expect(model.duplicateLastSet())
        let added = model.addRow()
        #expect(model.copyWeightAbove(added))
        model.setValue(added, \.reps, "5")
        #expect(try savedWeights() == [100, 100, 100])
    }

    @Test func 保存されないセットの知らせはポンドで出す() async throws {
        let model = try await open([])
        model.setValue(model.rows[0].id, \.weight, "132.5")
        #expect(model.unsavedSets.message == "このまま閉じると、132.5 lb のセットは保存されません。")
    }
}
