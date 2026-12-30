import Foundation

/// 重さの単位（#183）。保存する重さはいつも kg で、画面に出すときと、打った値を受け取るときに換算する。
/// 単位を変えても、保存した記録は書き換えない
enum WeightUnit: String, CaseIterable, Sendable {
    case kg, lb

    /// 1 ポンドは、定義で 0.45359237 kg ちょうど
    private static let kilogramsPerPound = 0.45359237

    /// 初めて開いたときの単位。端末がアメリカ式の単位ならポンド、それ以外は kg。
    /// イギリスは、体重などにポンドも使うが、ジムの重さは kg なので kg にする
    static func initial(for locale: Locale) -> WeightUnit {
        locale.measurementSystem == .us ? .lb : .kg
    }

    /// 設定に単位が無ければ、初めて開いたときの単位を保存する。
    /// 保存しておくのは、後で端末の地域を変えたときに、選んでいない単位に変わらないようにするため
    static func saveInitial(in defaults: UserDefaults, locale: Locale = .current) {
        guard defaults.string(forKey: SettingsKey.weightUnit).flatMap(WeightUnit.init) == nil else { return }
        defaults.set(initial(for: locale).rawValue, forKey: SettingsKey.weightUnit)
    }

    /// 画面に出す単位。どの言語でも同じ
    var label: String { rawValue }

    /// 保存した重さ（kg）を、この単位の値にする。ボリュームと推定 1RM も重さに比例するので、同じように換算できる
    func fromKilograms(_ kilograms: Double) -> Double {
        self == .kg ? kilograms : kilograms / Self.kilogramsPerPound
    }

    /// この単位で打った値を、保存する重さ（kg）にする。
    /// 小数 9 桁に丸めるのは、100kg をポンドで書き出した CSV を読み込み直したときに、ちょうど 100kg に戻すため
    func toKilograms(_ value: Double) -> Double {
        self == .kg ? value : (value * Self.kilogramsPerPound * 1e9).rounded() / 1e9
    }

    /// 読み込み直すと同じ重さに戻る、いちばん短い数字。CSV に使う。
    /// 135 lb と打ったセットは「135」、kg で打った 100kg をポンドで書くと「220.4622622」のように長くなる
    func exactText(_ kilograms: Double) -> String {
        let value = fromKilograms(kilograms)
        for digits in 0..<12 {
            let text = String(format: "%.\(digits)f", value)
            if let parsed = Double(text), toKilograms(parsed) == kilograms { return text }
        }
        return String(format: "%.12f", value)
    }
}
