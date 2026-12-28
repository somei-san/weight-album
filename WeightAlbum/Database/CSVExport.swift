import CoreTransferable
import Foundation
import GRDB
import UniformTypeIdentifiers

/// すべてのセットを、1 セット 1 行の CSV にする。
/// セットの無いメモだけの記録は、セットから RIR までを空にした 1 行にする。メモが書き出しから抜け落ちないようにするため
enum CSVExport {
    /// 列の見出し。書き出すときは画面と同じ言語にし、読み込むときはどの言語の見出しでも受け取る
    static func header(in language: AppLanguage) -> [String] {
        switch language {
        case .japanese: ["種目", "部位", "日付", "時刻", "セット", "重さ(kg)", "回数", "RPE", "RIR", "メモ"]
        case .english: ["Exercise", "Muscle", "Date", "Time", "Set", "Weight (kg)", "Reps", "RPE", "RIR", "Notes"]
        }
    }

    static func make(_ db: Database, language: AppLanguage = .current) throws -> String {
        let exercises = Dictionary(uniqueKeysWithValues: try Exercise.fetchAll(db).map { ($0.id!, $0) })
        let records = try WorkoutRecord.order(Column("performedAt"), Column("id")).fetchAll(db)
        let setsByRecord = Dictionary(grouping: try WorkoutSet.order(Column("position")).fetchAll(db), by: \.recordId)
        var lines = [header(in: language)]
        for record in records {
            guard let exercise = exercises[record.exerciseId] else { continue }
            let (date, time) = dateAndTime(record)
            let sets = setsByRecord[record.id!] ?? []
            if sets.isEmpty {
                // 中身の無い記録は書き出さない。メモだけの記録はメモを残す
                guard !record.memo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                lines.append([exercise.name, exercise.part.label(in: language), date, time, "", "", "", "", "", record.memo])
                continue
            }
            for (i, set) in sets.enumerated() {
                lines.append([
                    exercise.name, exercise.part.label(in: language), date, time, "\(i + 1)",
                    Format.weight(set.weight), "\(set.reps)",
                    set.rpe.map(Format.weight) ?? "", set.rir.map(String.init) ?? "", record.memo,
                ])
            }
        }
        return text(lines)
    }

    /// 記録した場所の時刻での、記録の日付(2026/11/07)と時刻(19:30)
    static func dateAndTime(_ record: WorkoutRecord) -> (date: String, time: String) {
        let dateTime = Format.numericDateTime(record.performedAt, timeZone: record.timeZone)
        return (String(dateTime.prefix(10)), String(dateTime.suffix(5)))
    }

    static func text(_ lines: [[String]]) -> String {
        lines.map { $0.map(escape).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    /// カンマ・ダブルクォート・改行を含む値は、ダブルクォートで囲む
    static func escape(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

/// 共有シートに渡す CSV のファイル。共有先を選んだときに中身を作る。
/// 画面を出すたびに全部の記録を読まないようにするため。
/// 共有シートにすると、ファイルへの保存(Dropbox なども含む)・AirDrop・メール・Numbers などを一度に選べる（#138）
struct CSVFile: Transferable, Sendable {
    /// 拡張子を除いたファイル名
    let name: String
    let make: @Sendable () async throws -> String

    /// 全部の記録。ファイル名に今日の日付を入れ、いつ書き出したものか分かるようにする
    static func records(_ database: AppDatabase, now: Date = .now, timeZone: TimeZone = .current) -> CSVFile {
        CSVFile(name: recordsName(now: now, timeZone: timeZone)) {
            try await database.reader.read { db in try CSVExport.make(db) }
        }
    }

    /// 読み込む CSV の見本
    static let sample = CSVFile(name: "workout-log-sample") { CSVImport.sample }

    /// 「workout-log-2026-12-13」の形
    static func recordsName(now: Date, timeZone: TimeZone) -> String {
        "workout-log-" + fileDay(now: now, timeZone: timeZone)
    }

    /// ファイル名に入れる日付。「2026-12-13」の形。並べたときに日付の順になるよう、年月日をハイフンでつなぐ
    static func fileDay(now: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let day = calendar.dateComponents([.year, .month, .day], from: now)
        return String(format: "%04d-%02d-%02d", day.year!, day.month!, day.day!)
    }

    /// Excel で開いたときに文字化けしないよう、UTF-8 の BOM を付ける
    static func data(_ text: String) -> Data {
        Data("\u{FEFF}".utf8) + Data(text.utf8)
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { (file: CSVFile) in
            // 書き出すたびに別のフォルダにする。前に共有したファイルを、共有先が読み終わる前に上書きしないため
            let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appending(path: "\(file.name).csv")
            try data(try await file.make()).write(to: url)
            return SentTransferredFile(url)
        }
    }
}
