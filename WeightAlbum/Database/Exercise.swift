import GRDB

/// 部位。並び順（allCases）は、部位の並び（PartOrder）の初期値。保存した並びに無い部位も、この順で後ろに付く
enum Part: String, Codable, CaseIterable, Sendable {
    case chest, shoulder, back, arm, abs, leg, other

    var label: String { label(in: .current) }

    /// CSV の部位の列は、書き出したときと違う言語でも読み込めるようにするので、画面の文字の一覧ではなくここに両方を持つ
    func label(in language: AppLanguage) -> String {
        let name: (japanese: String, english: String) = switch self {
        case .chest: ("胸", "Chest")
        case .shoulder: ("肩", "Shoulders")
        case .back: ("背中", "Back")
        case .arm: ("腕", "Arms")
        case .abs: ("腹", "Abs")
        case .leg: ("足", "Legs")
        case .other: ("その他", "Other")
        }
        return language == .japanese ? name.japanese : name.english
    }

    /// CSV の部位の列の値から。どの言語の名前でも読み、英語は大文字と小文字を区別しない
    init?(csvLabel: String) {
        guard let part = Part.allCases.first(where: { part in
            AppLanguage.allCases.contains { part.label(in: $0).caseInsensitiveCompare(csvLabel) == .orderedSame }
        }) else { return nil }
        self = part
    }
}

/// 種目
struct Exercise: Codable, Equatable, Identifiable, Sendable, FetchableRecord, MutablePersistableRecord {
    var id: Int64?
    var name: String
    var part: Part
    var isHidden = false
    /// 最初に並べるセット数(0〜10)
    var initialRowCount = 0
    /// 種目の記録で、最後のセットからの経過時間を出すか。設定の「最後のセットからの経過時間」と両方がオンのときだけ出す
    var showsElapsed = true
    /// 重さを規定の桁数で打つか。オンなら、整数部を打ち切ると「.」が入り、小数部を打ち切ると次の欄へ移る
    var fixesWeightDigits = false
    /// 重さの整数部の桁数(1〜3)。95kg を 3 桁で打つなら「095」と打つ
    var weightIntegerDigits = 3
    /// 重さの小数部の桁数(0〜2)。0 なら整数部を打ち切った時点で次の欄へ移る
    var weightFractionDigits = 1
    /// 回数を規定の桁数で打つか。オンなら、打ち切ると次の欄へ移る
    var fixesRepsDigits = false
    /// 回数の桁数(1〜3)
    var repsDigits = 2

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}
