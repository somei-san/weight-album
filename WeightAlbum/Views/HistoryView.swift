import GRDB
import SwiftUI

/// 種目の履歴
struct HistoryView: View {
    let exerciseId: Int64
    @Binding var path: [Route]

    @Environment(\.appDatabase) private var database
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var exercise: Exercise?
    @State private var summaries: [RecordSummary] = []
    /// 記録を一度でも読み終えたか。読み終える前は、記録が無いのか、まだ読んでいないのかが分からない
    @State private var isLoaded = false
    @State private var isShowingSettings = false
    @Environment(OpenedFile.self) private var openedFile: OpenedFile?
    @AppStorage(SettingsKey.historyColumns) private var columnsRaw = HistoryColumn.initialRaw
    @AppStorage(SettingsKey.weightUnit) private var unit = WeightUnit.kg
    /// 削除の確認を出している 1 回の記録
    @State private var deleting: RecordSummary?

    private var columns: [HistoryColumn] {
        let selected = HistoryColumn.decode(columnsRaw)
        return HistoryColumn.allCases.filter(selected.contains)
    }

    private var isConfirmingDelete: Binding<Bool> {
        Binding { deleting != nil } set: { if !$0 { deleting = nil } }
    }

    private var deleteTitle: String {
        guard let record = deleting?.record else { return "" }
        return String(localized: "\(Format.date(record.performedAt, timeZone: record.timeZone, weekday: true)) の記録を削除")
    }

    private func delete(_ record: WorkoutRecord) {
        do {
            _ = try database.writer.write { db in try record.delete(db) }
        } catch {
            print("記録を消せない: \(error)")
        }
    }

    var body: some View {
        List {
            Section {
                ForEach(summaries) { summary in
                    NavigationLink(value: Route.record(recordId: summary.record.id!)) {
                        HistoryRow(summary: summary, columns: columns, unit: unit, showsTime: summary.record.sharesDay(with: summaries.map(\.record)))
                    }
                    .themedListRow()
                    .swipeActions {
                        // destructive にすると、確認の前に行を消すアニメーションが走る
                        Button("削除") { deleting = summary }
                            .tint(.red)
                    }
                    .contextMenu {
                        Section("\(Format.date(summary.record.performedAt, timeZone: summary.record.timeZone, weekday: true)) の記録") {
                            Button("削除", systemImage: "trash", role: .destructive) { deleting = summary }
                        }
                    }
                }
            } header: {
                Text(columns.map { $0.heading(unit) }.joined(separator: " / "))
            }
        }
        .listStyle(.plain)
        .themedList()
        .themedBackButton()
        .overlay {
            // 開いた直後に、記録が消えたように見えないよう、読み終えるまでは出さない
            if isLoaded && summaries.isEmpty {
                ContentUnavailableView("記録がありません", systemImage: "list.bullet", description: Text("右上の「＋」で記録を始めます"))
            }
        }
        .navigationTitle(exercise?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ThemedToolbarItems(placement: .topBarTrailing) {
                NavigationLink(value: Route.analysis(exerciseId: exerciseId)) {
                    Label("この種目の分析", systemImage: "chart.xyaxis.line")
                }
                Button("新しい記録", systemImage: "plus") {
                    path.append(.newRecord(exerciseId: exerciseId, token: UUID()))
                }
                Button("設定", systemImage: "gearshape") { isShowingSettings = true }
            }
        }
        .sheet(isPresented: $isShowingSettings) {
            SettingsSheet(exercise: exercise)
        }
        // ほかのアプリから CSV を渡されたら、ホームが読み込みのシートを出せるように閉じる
        .onChange(of: openedFile?.url) { _, url in
            if url != nil { isShowingSettings = false }
        }
        .confirmationDialog(deleteTitle, isPresented: isConfirmingDelete, titleVisibility: .visible, presenting: deleting) { summary in
            Button("記録を削除", role: .destructive) { delete(summary.record) }
        } message: { summary in
            Text(summary.record.memo.isEmpty
                ? "セット \(summary.sets.count) 個が消えます。元に戻せません。"
                : "セット \(summary.sets.count) 個とメモが消えます。元に戻せません。")
        }
        .task {
            let exerciseId = exerciseId
            let observation = ValueObservation.tracking { db in
                (try Exercise.fetchOne(db, id: exerciseId), try RecordSummary.fetchAll(db, exerciseId: exerciseId))
            }
            // 記録を消したときは、行をいきなり消さずに、薄く消して下の行をすべらせて詰める
            var isFirst = true
            do {
                for try await (exercise, summaries) in observation.values(in: database.reader) {
                    self.exercise = exercise
                    Motion.update(animated: !isFirst, reduceMotion: reduceMotion) {
                        self.summaries = summaries
                        isLoaded = true
                    }
                    isFirst = false
                }
            } catch {
                print("種目の履歴を読めない: \(error)")
            }
        }
    }
}

private struct HistoryRow: View {
    let summary: RecordSummary
    let columns: [HistoryColumn]
    let unit: WeightUnit
    let showsTime: Bool

    var body: some View {
        HStack {
            Text(columns.map { $0.value(summary, unit: unit) }.joined(separator: " / "))
                .monospacedDigit()
            Spacer()
            if !summary.record.memo.isEmpty {
                Image(systemName: "square.and.pencil")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("メモあり")
            }
            // 前回いつやったかをぱっと見られるよう、短い形にして少し大きく出す（#144）
            Text(Format.shortDate(summary.record.performedAt, timeZone: summary.record.timeZone, now: Clock.now(), time: showsTime))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .frame(minHeight: 44)
    }
}
