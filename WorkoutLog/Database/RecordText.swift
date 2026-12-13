import CoreTransferable
import Foundation
import GRDB

/// 記録を、AI のアプリに渡して読ませる文章にする（#131）。
/// 全部を渡すので、CSV より小さくなるよう、種目と日付は 1 回だけ書く。
/// 種目ごとにまとめ、その中は新しい順。AI のアプリが長い文章の後ろを切っても、最近の記録が残るように
enum RecordText {
    /// exerciseId を渡すとその種目だけ、nil なら全種目
    static func make(_ db: Database, exerciseId: Int64? = nil) throws -> String {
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
        let scope = exerciseId == nil ? "全種目" : exercises.first?.name ?? ""
        var lines = [
            "筋トレの記録（\(scope)・全部・\(count)回分）",
            exerciseId == nil ? "種目ごとに新しい順。" : "新しい順。",
            "セットは「番号. 重さ(kg) × 回数」。RPE・RIR は入れたときだけ。",
        ]
        for (exercise, records) in ordered {
            lines.append("")
            lines.append("■ \(exercise.name)（\(exercise.part.label)）")
            for record in records {
                lines.append(Format.date(record.performedAt, timeZone: record.timeZone, time: true))
                for (i, set) in (setsByRecord[record.id!] ?? []).enumerated() {
                    lines.append("  " + setLine(i + 1, set))
                }
                let memo = record.memo.trimmingCharacters(in: .whitespacesAndNewlines)
                if !memo.isEmpty {
                    // 複数行のメモは、2 行目からも字下げして、どの記録のメモか分かるようにする
                    lines.append("  メモ: " + memo.components(separatedBy: .newlines).joined(separator: "\n    "))
                }
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// 「1. 60 × 10  RPE 7」
    static func setLine(_ number: Int, _ set: WorkoutSet) -> String {
        var parts = ["\(number). \(Format.weight(set.weight)) × \(set.reps)"]
        if let rpe = set.rpe { parts.append("RPE \(Format.weight(rpe))") }
        if let rir = set.rir { parts.append("RIR \(rir)") }
        return parts.joined(separator: "  ")
    }
}

/// 共有シートに渡す記録の文章。共有先を選んだときに作る。
/// 画面を出すたびに全部の記録を読まないようにするため
struct RecordShare: Transferable, Sendable {
    let database: AppDatabase
    /// nil なら全種目
    let exerciseId: Int64?

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation { (share: RecordShare) in
            try await share.database.reader.read { db in try RecordText.make(db, exerciseId: share.exerciseId) }
        }
    }
}
