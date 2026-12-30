import Foundation

extension WorkoutSet {
    /// 推定 1RM(Brzycki 式)。式は 37 回以上で割る数が 0 以下になるので、そのときは重さをそのまま使う
    var estimated1RM: Double {
        reps < 37 ? weight * 36 / Double(37 - reps) : weight
    }
}

/// 1 回の記録と、そのセットから計算する値
struct RecordSummary: Identifiable, Sendable {
    var record: WorkoutRecord
    var sets: [WorkoutSet]

    var id: Int64? { record.id }
    var volume: Double { sets.reduce(0) { $0 + $1.weight * Double($1.reps) } }
    var estimated1RM: Double? { sets.map(\.estimated1RM).max() }
    var maxWeight: Double? { sets.map(\.weight).max() }
    /// 最も重いセット。同じ重さなら回数の多いほう
    var topSet: WorkoutSet? { sets.max { ($0.weight, $0.reps) < ($1.weight, $1.reps) } }
}

enum Format {
    /// 経過時間を「分:秒」で（7:05）。時は付けないので、1 時間以上は「75:00」のように分で数える。負の値は 0 にする
    static func elapsed(_ seconds: Int) -> String {
        let seconds = max(0, seconds)
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    /// 数値。整数なら小数点を付けない(135、132.5)
    static func number(_ value: Double) -> String {
        String(format: "%g", value)
    }

    /// 保存した重さ（kg）を、unit の単位の数字にする。
    /// 小数 2 桁までで打てる値は打ったとおりに出し、ほかの単位で打ったために端数の出る値（100kg = 220.462… lb）は小数 1 桁に丸める
    static func weight(_ kilograms: Double, unit: WeightUnit) -> String {
        let value = unit.fromKilograms(kilograms)
        let typed = (value * 100).rounded() / 100
        return number(abs(value - typed) < 1e-6 ? typed : (value * 10).rounded() / 10)
    }

    /// 種目の履歴の値。小数 1 桁(1300.0)
    static func decimal(_ value: Double?) -> String {
        value.map { String(format: "%.1f", $0) } ?? "–"
    }

    /// ボリューム。小数 1 桁で、整数なら小数点を付けない(1300、1312.5)
    static func volume(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        return rounded == rounded.rounded() ? String(format: "%.0f", rounded) : String(format: "%.1f", rounded)
    }

    /// セットの並びを「135kg×5 / 125kg×5×2」の形の文字列にする。
    /// 重さは unit の単位で出す。続けて並んだ同じ重さと回数のセットは、セット数を付けて 1 つにまとめる。間に別のセットがあるときはまとめない。
    /// 重さと回数の推移を、並んだ順に残すため
    static func sets(_ sets: [WorkoutSet], unit: WeightUnit) -> String {
        var groups: [(weight: String, reps: Int, count: Int)] = []
        for set in sets {
            let weight = weight(set.weight, unit: unit)
            if let last = groups.last, last.weight == weight, last.reps == set.reps {
                groups[groups.count - 1].count += 1
            } else {
                groups.append((weight, set.reps, 1))
            }
        }
        return groups.map { "\($0.weight)\(unit.label)×\($0.reps)" + ($0.count > 1 ? "×\($0.count)" : "") }.joined(separator: " / ")
    }

    /// 日本語では「2026/12/09(水) 18:30」、英語では「Wed, Dec 9, 2026 at 6:30 PM」のように、端末の地域の形で出す
    static func date(_ date: Date, timeZone: TimeZone, weekday: Bool = false, time: Bool = false,
                     language: AppLanguage = .current, locale: Locale? = nil) -> String {
        string(date, timeZone: timeZone, language: language, locale: locale,
               japanese: "yyyy/MM/dd" + (weekday ? "(EEE)" : "") + (time ? " HH:mm" : ""),
               english: "yMMMd" + (weekday ? "EEE" : "") + (time ? "jmm" : ""))
    }

    /// 言語や地域によらず「2026/12/09 18:30」の形。CSV と AI に渡す文章に使う
    static func numericDateTime(_ date: Date, timeZone: TimeZone) -> String {
        Self.date(date, timeZone: timeZone, time: true, language: .japanese)
    }

    /// ホームのカードに添える月と日。日本語では「12/09」
    static func monthDay(_ day: LocalDay, language: AppLanguage = .current, locale: Locale? = nil) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let date = calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day))!
        return string(date, timeZone: .gmt, language: language, locale: locale, japanese: "MM/dd", english: "Md")
    }

    /// 日本語では決まった形で、英語では template の項目を locale の地域の並びで出す
    private static func string(_ date: Date, timeZone: TimeZone, language: AppLanguage, locale: Locale?,
                               japanese format: String, english template: String) -> String {
        let formatter = DateFormatter()
        // 端末の暦が和暦や仏暦でも、西暦で出す
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = locale ?? language.locale
        formatter.timeZone = timeZone
        switch language {
        case .japanese: formatter.dateFormat = format
        case .english: formatter.setLocalizedDateFormatFromTemplate(template)
        }
        return formatter.string(from: date)
    }

    /// 一覧で目に入りやすい短い日付。今年なら年を省いて「12/9(水)」、今年でなければ「2025/12/20(土)」（#144）。
    /// 今年かどうかは、記録した場所のタイムゾーンで比べる。英語では「Wed, 12/9」のように、端末の地域の形で出す
    static func shortDate(_ date: Date, timeZone: TimeZone, now: Date, time: Bool = false,
                          language: AppLanguage = .current, locale: Locale? = nil) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let isThisYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        return string(date, timeZone: timeZone, language: language, locale: locale,
                      japanese: (isThisYear ? "" : "yyyy/") + "M/d(EEE)" + (time ? " HH:mm" : ""),
                      english: (isThisYear ? "" : "y") + "MdEEE" + (time ? "jmm" : ""))
    }
}
