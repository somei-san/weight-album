import Foundation
import GRDB

/// 記録を、AI のアプリに渡して読ませる文章にする（#131）。
/// 全部を渡すので、CSV より小さくなるよう、種目と日付は 1 回だけ書く。
/// 種目ごとにまとめ、その中は新しい順。AI のアプリが長い文章の後ろを切っても、最近の記録が残るように
enum RecordText {
    /// exerciseId を渡すとその種目だけ、nil なら全種目。重さは unit の単位で書く
    static func make(_ db: Database, exerciseId: Int64? = nil, unit: WeightUnit) throws -> String {
        var exerciseRequest = Exercise.all()
        if let exerciseId { exerciseRequest = exerciseRequest.filter(Column("id") == exerciseId) }
        let exercises = try exerciseRequest.fetchAll(db)
        var recordRequest = WorkoutRecord.order(Column("performedAt").desc, Column("id").desc)
        if let exerciseId { recordRequest = recordRequest.filter(Column("exerciseId") == exerciseId) }
        let records = try recordRequest.fetchAll(db)
        let setsByRecord = Dictionary(grouping: try WorkoutSet.order(Column("position")).fetchAll(db), by: \.recordId)

        // 中身の無い記録は出さない。メモだけの記録は出す
        let recordsByExercise = Dictionary(grouping: records.filter { record in
            !(setsByRecord[record.id!] ?? []).isEmpty || !record.memo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }, by: \.exerciseId)
        // 種目は、最後にやった日が新しい順。records は新しい順なので、各種目の先頭が最後にやった記録
        let ordered = exercises
            .compactMap { exercise in recordsByExercise[exercise.id!].map { (exercise, $0) } }
            .sorted { ($0.1[0].performedAt, $0.1[0].id!) > ($1.1[0].performedAt, $1.1[0].id!) }

        let count = ordered.reduce(0) { $0 + $1.1.count }
        let scope = exerciseId == nil ? String(localized: "全種目") : exercises.first?.name ?? ""
        var lines = [
            String(localized: "筋トレの記録（\(scope)・全部・\(count)回分）"),
            exerciseId == nil ? String(localized: "種目ごとに新しい順。") : String(localized: "新しい順。"),
            String(localized: "セットは「番号. 重さ(\(unit.label)) × 回数」。RPE・RIR は入れたときだけ。"),
        ]
        for (exercise, records) in ordered {
            lines.append("")
            lines.append(String(localized: "■ \(exercise.name)（\(exercise.part.label)）"))
            for record in records {
                lines.append(Format.numericDateTime(record.performedAt, timeZone: record.timeZone))
                for (i, set) in (setsByRecord[record.id!] ?? []).enumerated() {
                    lines.append("  " + setLine(i + 1, set, unit: unit))
                }
                let memo = record.memo.trimmingCharacters(in: .whitespacesAndNewlines)
                if !memo.isEmpty {
                    // 複数行のメモは、2 行目からも字下げして、どの記録のメモか分かるようにする
                    lines.append("  " + String(localized: "メモ: ") + memo.components(separatedBy: .newlines).joined(separator: "\n    "))
                }
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// 「1. 60 × 10  RPE 7」
    static func setLine(_ number: Int, _ set: WorkoutSet, unit: WeightUnit) -> String {
        var parts = ["\(number). \(Format.weight(set.weight, unit: unit)) × \(set.reps)"]
        if let rpe = set.rpe { parts.append("RPE \(Format.number(rpe))") }
        if let rir = set.rir { parts.append("RIR \(rir)") }
        return parts.joined(separator: "  ")
    }
}

/// 共有シートに渡す記録の文章。「筋トレの記録-2026-12-13.txt」のような名前のテキストファイルにする。
/// 文字列のまま渡すと、受け取ったアプリによっては「テキスト-….data」のような名前の分からないファイルになるため。
/// 中身は「記録を共有」を押したときに作る。画面を出すたびに全部の記録を読まないようにするため
struct RecordShare: Sendable {
    let database: AppDatabase
    /// nil なら全種目
    let exerciseId: Int64?
    let unit: WeightUnit
    /// 拡張子を除いたファイル名
    let name: String

    /// 全種目の記録
    static func all(_ database: AppDatabase, unit: WeightUnit, now: Date = .now, timeZone: TimeZone = .current) -> RecordShare {
        RecordShare(database: database, exerciseId: nil, unit: unit, name: fileName(exerciseName: nil, now: now, timeZone: timeZone))
    }

    /// 1 つの種目の記録
    static func exercise(_ database: AppDatabase, _ exercise: Exercise, unit: WeightUnit, now: Date = .now, timeZone: TimeZone = .current) -> RecordShare {
        RecordShare(database: database, exerciseId: exercise.id!, unit: unit, name: fileName(exerciseName: exercise.name, now: now, timeZone: timeZone))
    }

    /// 「筋トレの記録-2026-12-13」「筋トレの記録-ベンチプレス-2026-12-13」の形。
    /// 種目名の「/」と「:」は、ファイル名に使えないので「-」にする
    static func fileName(exerciseName: String?, now: Date, timeZone: TimeZone) -> String {
        let exercise = exerciseName.map { name in
            "-" + name.map { $0 == "/" || $0 == ":" ? "-" : String($0) }.joined()
        } ?? ""
        return String(localized: "筋トレの記録") + exercise + "-" + CSVFile.fileDay(now: now, timeZone: timeZone)
    }

    /// 文章を書いたテキストファイルを作り、その URL を返す
    func makeFile() async throws -> URL {
        let text = try await database.reader.read { [exerciseId, unit] db in try RecordText.make(db, exerciseId: exerciseId, unit: unit) }
        // 共有するたびに別のフォルダにする。前に共有したファイルを、共有先が読み終わる前に上書きしないため
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "\(name).txt")
        try Data(text.utf8).write(to: url)
        return url
    }
}
