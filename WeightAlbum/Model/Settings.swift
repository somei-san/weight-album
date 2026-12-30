import Foundation

/// UserDefaults のキー
enum SettingsKey {
    static let intensity = "intensity"
    static let historyColumns = "history.columns"
    static let appearance = "appearance"
    static let partOrder = "partOrder"
    static let showsElapsed = "showsElapsed"
    /// 重さの単位（WeightUnit）。アプリの全体に効く
    static let weightUnit = "weightUnit"
    /// ホームの種目のカードの大きさ（CardSize）。全種目に効く
    static let cardSize = "home.cardSize"
    /// ホームの上に検索欄を出すか
    static let showsSearch = "home.showsSearch"
    /// 記録の画面のセットの行の右に出す値（SetTrailing）。全種目に効く
    static let setTrailing = "record.setTrailing"
    /// グラフで最後に選んだ指標・期間・表示。全種目に効き、次にグラフを開くとこれで出す
    static let analysisMetric = "analysis.metric"
    static let analysisRange = "analysis.range"
    static let analysisDisplay = "analysis.display"
}

/// ホームの検索欄を出すかの初期値
enum ShowsSearch {
    static let initial = true
}

/// 記録の画面に最後のセットからの経過時間を出すかの初期値
enum ShowsElapsed {
    static let initial = true
}

/// 部位の並び。ホームの部位の見方の区切りと、種目の追加・設定の部位のボタンが、この順を使う
enum PartOrder {
    /// UserDefaults に保存する形("leg,chest,...")から読む。
    /// 保存した中に無い部位（部位を足したときなど）は、Part の順で後ろに付ける
    static func decode(_ raw: String) -> [Part] {
        var order: [Part] = []
        for part in raw.split(separator: ",").compactMap({ Part(rawValue: String($0)) }) where !order.contains(part) {
            order.append(part)
        }
        return order + Part.allCases.filter { !order.contains($0) }
    }

    static func encode(_ order: [Part]) -> String {
        order.map(\.rawValue).joined(separator: ",")
    }

    /// order のうち visible に入っている部位を、visible の順に並べ直した並び。
    /// 画面に出ていない部位（種目の無い部位）は、同じ位置に残す
    static func applying(_ visible: [Part], to order: [Part]) -> [Part] {
        var rest = visible[...]
        return order.map { part in
            guard visible.contains(part), let next = rest.popFirst() else { return part }
            return next
        }
    }
}

/// アプリの外観
enum Appearance: String, CaseIterable, Sendable {
    case system, light, dark
    /// 白一色のレコードのジャケットのような外観（#175）
    case whiteAlbum
    /// 白い画面に、線だけの小さな氷の粒が散る外観（#175）
    case gentlyWeeps

    static let initial = Appearance.dark

    var label: String {
        switch self {
        case .system: String(localized: "端末に合わせる")
        case .light: String(localized: "ライト")
        case .dark: String(localized: "ダーク")
        case .whiteAlbum: String(localized: "ホワイトアルバム")
        case .gentlyWeeps: String(localized: "ジェントリー・ウィープス")
        }
    }

    /// この外観のときの、ホーム画面のアイコンの名前。nil なら標準のアイコン
    var appIconName: String? {
        switch self {
        case .system, .light, .dark: nil
        case .whiteAlbum: "AppIconWhiteAlbum"
        case .gentlyWeeps: "AppIconGentlyWeeps"
        }
    }
}

/// 記録の入力欄に出す強度の種類
enum IntensityKind: String, CaseIterable, Sendable {
    case none, rpe, rir

    static let initial = IntensityKind.rpe

    var label: String {
        switch self {
        case .none: String(localized: "setting.hidden", defaultValue: "非表示")
        case .rpe: "RPE"
        case .rir: "RIR"
        }
    }
}

/// 記録の画面のセットの行の右に出す値
enum SetTrailing: String, CaseIterable, Sendable {
    case estimated1RM, volume, none

    static let initial = SetTrailing.estimated1RM

    var label: String {
        switch self {
        case .estimated1RM: String(localized: "推定 1RM")
        case .volume: String(localized: "ボリューム")
        case .none: String(localized: "setting.hidden", defaultValue: "非表示")
        }
    }

    /// 重さ（kg）と回数から、unit の単位で出す文字列（「1RM 112.5kg」「500kg」）。重さか回数が無いときは値の代わりに「–」を出す。非表示なら nil
    func text(weight: Double?, reps: Int?, unit: WeightUnit) -> String? {
        let value: Double? = weight.flatMap { weight in
            reps.map { reps in
                switch self {
                case .estimated1RM: WorkoutSet(recordId: 0, position: 0, weight: weight, reps: reps).estimated1RM
                case .volume, .none: weight * Double(reps)
                }
            }
        }
        let number = value.map { Format.volume(unit.fromKilograms($0)) + unit.label } ?? "–"
        switch self {
        case .estimated1RM: return "1RM " + number
        case .volume: return number
        case .none: return nil
        }
    }
}

/// 種目の履歴の各行に出す項目。並び順は、行と見出しに出す順
enum HistoryColumn: String, CaseIterable, Sendable {
    case volume, estimated1RM, maxWeight, topSet, setCount

    var label: String {
        switch self {
        case .volume: String(localized: "ボリューム")
        case .estimated1RM: String(localized: "推定 1RM")
        case .maxWeight: String(localized: "最大重量")
        case .topSet: String(localized: "トップセット")
        case .setCount: String(localized: "セット数")
        }
    }

    /// 一覧の見出しに出す名前。単位は、見出しの最後にまとめず、重さの項目ごとに付ける。まとめると、最後の「セット数」の単位に見えるため
    func heading(_ unit: WeightUnit) -> String {
        switch self {
        case .volume, .estimated1RM, .maxWeight, .topSet: String(localized: "\(label)(\(unit.label))")
        case .setCount: label
        }
    }

    /// トップセットは最大重量と回数の両方が分かる。最大重量だけだと、前回何回やったかを見るのに記録を開くことになる
    static let defaults: Set<HistoryColumn> = [.volume, .estimated1RM, .topSet]
    static let initialRaw = encode(defaults)

    /// UserDefaults に保存する形("volume,maxWeight")との変換
    static func decode(_ raw: String) -> Set<HistoryColumn> {
        let columns = Set(raw.split(separator: ",").compactMap { HistoryColumn(rawValue: String($0)) })
        return columns.isEmpty ? defaults : columns
    }

    /// column の表示と非表示を切り替えた後の表示項目。最後の 1 つは非表示にできないので、すべて非表示になるなら nil
    static func toggled(_ columns: Set<HistoryColumn>, _ column: HistoryColumn, isOn: Bool) -> Set<HistoryColumn>? {
        var columns = columns
        if isOn { columns.insert(column) } else { columns.remove(column) }
        return columns.isEmpty ? nil : columns
    }

    static func encode(_ columns: Set<HistoryColumn>) -> String {
        allCases.filter(columns.contains).map(\.rawValue).joined(separator: ",")
    }

    func value(_ summary: RecordSummary, unit: WeightUnit) -> String {
        switch self {
        case .volume: Format.volume(unit.fromKilograms(summary.volume))
        case .estimated1RM: Format.decimal(summary.estimated1RM.map(unit.fromKilograms))
        case .maxWeight: Format.decimal(summary.maxWeight.map(unit.fromKilograms))
        case .topSet: summary.topSet.map { "\(Format.weight($0.weight, unit: unit))×\($0.reps)" } ?? "–"
        case .setCount: "\(summary.sets.count)"
        }
    }
}

/// ホームの並べ方
enum SortRule: String, CaseIterable, Sendable {
    case elapsedDesc, elapsedAsc, frequency4wDesc, frequency4wAsc, frequency3mDesc, frequency3mAsc

    var label: String {
        switch self {
        case .elapsedDesc: String(localized: "経過日数：降順")
        case .elapsedAsc: String(localized: "経過日数：昇順")
        case .frequency4wDesc: String(localized: "頻度(4 週間)：降順")
        case .frequency4wAsc: String(localized: "頻度(4 週間)：昇順")
        case .frequency3mDesc: String(localized: "頻度(3 か月)：降順")
        case .frequency3mAsc: String(localized: "頻度(3 か月)：昇順")
        }
    }

    var isDescending: Bool {
        switch self {
        case .elapsedDesc, .frequency4wDesc, .frequency3mDesc: true
        case .elapsedAsc, .frequency4wAsc, .frequency3mAsc: false
        }
    }

    var isElapsed: Bool {
        self == .elapsedDesc || self == .elapsedAsc
    }
}
