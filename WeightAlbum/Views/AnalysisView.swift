import Charts
import GRDB
import SwiftUI

/// 分析。1 種目の推移を折れ線グラフで出す
struct AnalysisView: View {
    enum Metric: String, CaseIterable {
        case estimated1RM, maxWeight, volume

        var label: String {
            switch self {
            case .estimated1RM: HistoryColumn.estimated1RM.label
            case .maxWeight: HistoryColumn.maxWeight.label
            case .volume: HistoryColumn.volume.label
            }
        }

        func value(_ summary: RecordSummary, unit: WeightUnit) -> Double? {
            let kilograms: Double? = switch self {
            case .estimated1RM: summary.estimated1RM
            case .maxWeight: summary.maxWeight
            case .volume: summary.volume
            }
            return kilograms.map(unit.fromKilograms)
        }
    }

    enum Range: Int, CaseIterable {
        case month1 = 1, month3 = 3, month6 = 6, year1 = 12, all = 0

        static let proOnly: Set<Self> = [.month6, .year1, .all]

        /// 実際に出す期間。前に Pro の期間を選んでいても、Pro でなければ初期値の 3 か月にする
        func available(isPro: Bool) -> Self { isPro || !Self.proOnly.contains(self) ? self : .month3 }

        var label: String {
            switch self {
            case .month1: String(localized: "1 か月")
            case .month3: String(localized: "3 か月")
            case .month6: String(localized: "6 か月")
            case .year1: String(localized: "1 年")
            case .all: String(localized: "全期間")
            }
        }
    }

    enum Display: String, CaseIterable {
        case raw, movingAverage, trend

        static let proOnly: Set<Self> = [.movingAverage, .trend]

        /// 実際に出す表示。前に Pro の表示を選んでいても、Pro でなければ「記録ごと」にする
        func available(isPro: Bool) -> Self { isPro || !Self.proOnly.contains(self) ? self : .raw }

        var label: String {
            switch self {
            case .raw: String(localized: "記録ごと")
            case .movingAverage: String(localized: "移動平均")
            case .trend: String(localized: "代表線")
            }
        }
    }

    struct Point: Identifiable {
        var summary: RecordSummary
        /// 線の上の値
        var value: Double
        /// その 1 回の記録の値。「記録ごと」では value と同じ
        var recorded: Double

        var id: Int64? { summary.id }
        var date: Date { summary.record.performedAt }
    }

    let exerciseId: Int64

    @Environment(\.appDatabase) private var database
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(ProModel.self) private var pro
    @Environment(OpenedFile.self) private var openedFile: OpenedFile?
    @State private var exercise: Exercise?
    /// 古い順
    @State private var summaries: [RecordSummary] = []
    // 前回グラフで選んだものを覚えておき、次に開いたときもそのまま出す（全種目で共通）
    @AppStorage(SettingsKey.analysisMetric) private var metric = Metric.estimated1RM
    @AppStorage(SettingsKey.analysisRange) private var savedRange = Range.month3
    @AppStorage(SettingsKey.analysisDisplay) private var savedDisplay = Display.raw
    @AppStorage(SettingsKey.weightUnit) private var unit = WeightUnit.kg
    @State private var selectedDate: Date?
    /// 説明を出している、Pro の機能
    @State private var offered: ProFeature?

    // Pro でなくなっても、選んだものは消さずに残す。また Pro になれば、前に選んだとおりに出す
    private var range: Range { savedRange.available(isPro: pro.isPro) }
    private var display: Display { savedDisplay.available(isPro: pro.isPro) }

    /// 無料の人が Pro の期間や表示を押したら、切り替えずに説明を出す
    private var rangeChoice: Binding<Range> {
        Binding { range } set: { new in
            if new.available(isPro: pro.isPro) == new { savedRange = new } else { offered = .longRange }
        }
    }

    private var displayChoice: Binding<Display> {
        Binding { display } set: { new in
            if new.available(isPro: pro.isPro) == new { savedDisplay = new } else { offered = .smoothing }
        }
    }

    var body: some View {
        List {
            Section {
                // 切り替えたら、グラフの線をいきなり描き直さずに、今の形から新しい形へ動かす
                VStack(spacing: 8) {
                    SegmentedChoice(title: "指標", selection: $metric.animation(motion), options: Metric.allCases.map { ($0, $0.label) })
                    SegmentedChoice(title: "期間", selection: rangeChoice.animation(motion), options: Range.allCases.map { ($0, $0.label) },
                                    locked: pro.isPro ? [] : Range.proOnly)
                    SegmentedChoice(title: "表示", selection: displayChoice.animation(motion), options: Display.allCases.map { ($0, $0.label) },
                                    locked: pro.isPro ? [] : Display.proOnly)
                }
                chart
                    .frame(height: 220)
            }
            .themedListRow()
            Section("直近の記録") {
                ForEach(summaries.suffix(5).reversed()) { summary in
                    HStack {
                        Text(Format.date(summary.record.performedAt, timeZone: summary.record.timeZone))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(Format.sets(summary.sets, unit: unit))
                    }
                    .font(.footnote)
                    .monospacedDigit()
                }
            }
            .themedListRow()
        }
        .listStyle(.plain)
        .themedList()
        .themedBackButton()
        .navigationTitle(exercise?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .proOffer($offered)
        // ほかのアプリから CSV を渡されたら、ホームが読み込みのシートを出せるように閉じる
        .onChange(of: openedFile?.url) { _, url in
            if url != nil { offered = nil }
        }
        .task {
            let exerciseId = exerciseId
            let observation = ValueObservation.tracking { db in
                (try Exercise.fetchOne(db, id: exerciseId), try RecordSummary.fetchAll(db, exerciseId: exerciseId))
            }
            do {
                for try await (exercise, summaries) in observation.values(in: database.reader) {
                    self.exercise = exercise
                    // メモだけでセットの無い記録は、数値が無いのでグラフにも直近の記録にも出さない
                    self.summaries = summaries.filter { !$0.sets.isEmpty }.reversed()
                }
            } catch {
                print("分析の記録を読めない: \(error)")
            }
        }
    }

    @ViewBuilder
    private var chart: some View {
        let points = self.points
        if points.isEmpty {
            ContentUnavailableView("この期間の記録はありません", systemImage: "chart.xyaxis.line")
        } else {
            Chart {
                // 代表線では、1 回ごとの記録を薄い灰色の点で残す。線が隠れないよう、線より先に描いて後ろに置く
                ForEach(points) { point in
                    PointMark(x: .value("日付", point.date), y: .value(metric.label, display == .trend ? point.recorded : point.value))
                        .symbolSize(Self.symbolSize(count: points.count))
                        .foregroundStyle(display == .trend ? Color.gray.opacity(0.55) : theme.accent)
                }
                ForEach(points) { point in
                    LineMark(x: .value("日付", point.date), y: .value(metric.label, point.value))
                        .interpolationMethod(display == .trend ? .monotone : .linear)
                        .lineStyle(StrokeStyle(lineWidth: display == .trend ? 2 : 1.5, lineCap: .round, lineJoin: .round))
                }
                if let selected = nearest(points) {
                    RuleMark(x: .value("日付", selected.date))
                        .foregroundStyle(.secondary)
                        .annotation(position: .top, overflowResolution: .init(x: .fit, y: .disabled)) {
                            VStack(spacing: 2) {
                                Text(Format.date(selected.date, timeZone: selected.summary.record.timeZone))
                                Text(Format.decimal(selected.value)).bold()
                            }
                            .font(.caption)
                            .padding(6)
                            .background(.background, in: .rect(cornerRadius: 6))
                        }
                }
            }
            .chartYScale(domain: .automatic(includesZero: false))
            // 指を離しても値を出したままにするため、chartXSelection ではなくタップで選ぶ
            .chartGesture { proxy in
                SpatialTapGesture().onEnded { tap in
                    // 選んだ縦線は、前に選んだ位置からすべらせて移す
                    withAnimation(motion) { selectedDate = proxy.value(atX: tap.location.x, as: Date.self) }
                }
            }
        }
    }

    private var motion: Animation { Motion.animation(reduceMotion: reduceMotion) }

    private var points: [Point] {
        Self.points(summaries, metric: metric, range: range, display: display, today: .today(), unit: unit)
    }

    /// 点の面積（pt²）。点が多いと隣と重なって線が隠れるので、小さくする
    nonisolated static func symbolSize(count: Int) -> CGFloat {
        count > 60 ? 6 : 18
    }

    /// 期間の中の点。値は unit の単位で、グラフの目盛りもその単位で切りのよい値になる。summaries は古い順。移動平均と代表線は、期間より前の記録も含めて求める
    nonisolated static func points(_ summaries: [RecordSummary], metric: Metric, range: Range, display: Display, today: LocalDay, unit: WeightUnit) -> [Point] {
        let since = range == .all ? nil : today.start(ofLastMonths: range.rawValue)
        let visible = summaries.indices.filter { i in since.map { summaries[i].record.day >= $0 } ?? true }
        let raw = summaries.map { metric.value($0, unit: unit) ?? 0 }
        let values = switch display {
        case .raw: raw
        case .movingAverage: raw.indices.map { average(raw[max(0, $0 - 4)...$0]) }
        case .trend: trend(raw, dates: summaries.map(\.record.performedAt), visibleCount: visible.count)
        }
        return visible.map { Point(summary: summaries[$0], value: values[$0], recorded: raw[$0]) }
    }

    /// 代表線の値。前後の記録の中央値を取って外れ値の影響を除き、その段差を前後の平均でならす
    nonisolated private static func trend(_ values: [Double], dates: [Date], visibleCount: Int) -> [Double] {
        // 前後に何件ずつ見るか。表示する記録が多いほど広げ、長い期間でも線が細かく波打たないようにする
        let reach = max(2, visibleCount / 40)
        // 90 日を超えて空いたら、その前後の記録は混ぜない。休む前の値が、再開した直後の線に入り込むため
        let maxGap: TimeInterval = 90 * 24 * 60 * 60
        var result: [Double] = []
        var start = 0
        for end in values.indices.map({ $0 + 1 }) where end == values.count || dates[end].timeIntervalSince(dates[end - 1]) > maxGap {
            let medians = smooth(Array(values[start..<end]), reach: reach, by: median)
            result += smooth(medians, reach: reach, by: average)
            start = end
        }
        return result
    }

    /// 各値を、前後 reach 件ずつを含む範囲の代表値に置き換える。端では、ある分だけで求める
    nonisolated private static func smooth(_ values: [Double], reach: Int, by representative: (ArraySlice<Double>) -> Double) -> [Double] {
        values.indices.map { representative(values[max(0, $0 - reach)...min(values.count - 1, $0 + reach)]) }
    }

    nonisolated private static func average(_ values: ArraySlice<Double>) -> Double {
        values.reduce(0, +) / Double(values.count)
    }

    nonisolated private static func median(_ values: ArraySlice<Double>) -> Double {
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }

    private func nearest(_ points: [Point]) -> Point? {
        guard let selectedDate else { return nil }
        return points.min { abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate)) }
    }
}
