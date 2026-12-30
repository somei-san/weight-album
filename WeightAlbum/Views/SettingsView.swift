import SwiftUI

/// 設定のシート。ホームと種目の履歴の右上の歯車で開く。
/// 種目の履歴から開いたときは、上の切り替えで「この種目」と「アプリ全体」を分け、「この種目」を選んで開く。
/// 種目の設定とアプリ全体の設定を一度に片方だけ見せて、どちらを変えているかで迷わないようにするため。
/// どちらも変えたらすぐに効き、保存のボタンは持たない
struct SettingsSheet: View {
    enum Tab: Hashable {
        case exercise, app
    }

    @Environment(\.appDatabase) private var database
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 変えている種目。ホームの歯車から開いたときは nil で、切り替えを出さずにアプリ全体だけを出す
    @State private var exercise: Exercise?
    @State private var tab: Tab

    init(exercise: Exercise? = nil) {
        _exercise = State(initialValue: exercise)
        _tab = State(initialValue: exercise == nil ? .app : .exercise)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if exercise != nil {
                    SegmentedChoice(title: "設定の範囲", selection: $tab.animation(Motion.animation(reduceMotion: reduceMotion)),
                                    options: [(.exercise, String(localized: "この種目")), (.app, String(localized: "アプリ全体"))])
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                }
                // 種目の欄は切り替えても打ちかけの値を残すよう、種目をこのシートで持ち、欄には Binding で渡す
                if let binding = Binding($exercise), tab == .exercise {
                    Form {
                        ExerciseFields(exercise: binding)
                    }
                    .themedForm()
                    .transition(.opacity)
                } else {
                    AppSettingsForm()
                        .transition(.opacity)
                }
            }
            .background(theme.formBackground ?? Color(.systemGroupedBackground))
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // 設定は変えたときにすぐ保存するので、閉じるのは「保存して閉じる」の✓
                ConfirmToolbarItem("閉じる") { dismiss() }
            }
        }
        // 閉じるのは右上の✓だけにする。下へ払って閉じると、閉じたのか保存したのかが分かりにくいため
        .interactiveDismissDisabled()
        .onChange(of: exercise) { _, exercise in
            if let exercise { save(exercise) }
        }
    }

    /// 種目を保存する。名前が空の間は保存せず、前の名前のままにする
    private func save(_ exercise: Exercise) {
        var exercise = exercise
        exercise.name = exercise.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !exercise.name.isEmpty else { return }
        do {
            try database.writer.write { db in try exercise.save(db) }
        } catch {
            print("種目を保存できない: \(error)")
        }
    }
}

/// 設定の「アプリ全体」。全種目に効く設定
struct AppSettingsForm: View {
    @Environment(\.appDatabase) private var database
    @Environment(ProModel.self) private var pro
    @AppStorage(SettingsKey.intensity) private var intensity = IntensityKind.initial
    @AppStorage(SettingsKey.historyColumns) private var columnsRaw = HistoryColumn.initialRaw
    @AppStorage(SettingsKey.appearance) private var appearance = Appearance.initial
    @AppStorage(SettingsKey.weightUnit) private var unit = WeightUnit.kg
    @AppStorage(SettingsKey.showsElapsed) private var showsElapsed = ShowsElapsed.initial
    @AppStorage(SettingsKey.cardSize) private var cardSize = CardSize.initial
    @AppStorage(SettingsKey.showsSearch) private var showsSearch = ShowsSearch.initial
    @AppStorage(SettingsKey.setTrailing) private var setTrailing = SetTrailing.initial

    /// 説明を出している、Pro の機能
    @State private var offered: ProFeature?

    private var columns: Set<HistoryColumn> { HistoryColumn.decode(columnsRaw) }

    var body: some View {
        Form {
            Group {
                // アプリの全体に効くので、記録の入力欄や種目の履歴の表示項目より先に置く
                Section("外観") {
                    ForEach(Appearance.allCases, id: \.self) { item in
                        Button {
                            appearance = item
                        } label: {
                            HStack(spacing: 12) {
                                AppearanceDot(appearance: item)
                                Text(item.label)
                                    .foregroundStyle(Color.primary)
                                Spacer(minLength: 0)
                                if appearance == item {
                                    Image(systemName: "checkmark")
                                        .fontWeight(.semibold)
                                        .accessibilityHidden(true)
                                }
                            }
                        }
                        .accessibilityAddTraits(appearance == item ? .isSelected : [])
                    }
                }
                // 記録・履歴・分析のどれにも効くので、画面ごとの設定より先に置く
                Section {
                    Picker("重さの単位", selection: $unit) {
                        ForEach(WeightUnit.allCases, id: \.self) { unit in
                            Text(unit.label).tag(unit)
                        }
                    }
                }
                Section("種目一覧") {
                    Picker("表示", selection: $cardSize) {
                        ForEach(CardSize.cards, id: \.self) { size in
                            Text(size.label).tag(size)
                        }
                        // カードとは並べ方が違うので、区切って下に置く
                        Divider()
                        Text(CardSize.list.label).tag(CardSize.list)
                    }
                    Toggle("検索欄", isOn: $showsSearch)
                }
                Section("記録の入力欄") {
                    Picker("強度", selection: $intensity) {
                        ForEach(IntensityKind.allCases, id: \.self) { kind in
                            Text(kind.label).tag(kind)
                        }
                    }
                    Picker("セットの右", selection: $setTrailing) {
                        ForEach(SetTrailing.allCases, id: \.self) { item in
                            Text(item.label).tag(item)
                        }
                    }
                    Toggle("最後のセットからの経過時間", isOn: $showsElapsed)
                }
                Section {
                    ForEach(HistoryColumn.allCases, id: \.self) { column in
                        Toggle(column.label, isOn: binding(column))
                            // 最後の 1 つは非表示にできない
                            .disabled(columns == [column])
                    }
                } header: {
                    Text("種目の履歴の表示項目")
                }
                Section("データ") {
                    // AI のアプリに渡す文章。CSV の書き出しとは別に置く（#131）
                    Button {
                        guard pro.isPro else {
                            offered = .sharing
                            return
                        }
                        let share = RecordShare.all(database, unit: unit)
                        Task {
                            do {
                                FileShare.present(try await share.makeFile())
                            } catch {
                                print("記録を共有できない: \(error)")
                            }
                        }
                    } label: {
                        HStack {
                            Text("記録を共有")
                            if !pro.isPro {
                                Spacer(minLength: 0)
                                ProLock().font(.footnote)
                            }
                        }
                    }
                    let csv = CSVFile.records(database, unit: unit)
                    ShareLink(item: csv, preview: SharePreview("\(csv.name).csv")) {
                        Text("データを書き出す (CSV)")
                    }
                    NavigationLink("データを読み込む (CSV)") { CSVImportView() }
                }
                Section {
                    NavigationLink { ProView() } label: {
                        LabeledContent("WeightAlbum Pro") {
                            if pro.isPro { Text("有効") }
                        }
                    }
                    // LabeledContent をラベルにすると、ボタンの読み上げ名が空になる
                    .accessibilityLabel("WeightAlbum Pro")
                    .accessibilityValue(pro.isPro ? Text("有効") : Text(verbatim: ""))
                }
            }
            .themedFormRow()
        }
        .themedForm()
        .proOffer($offered)
    }

    private func binding(_ column: HistoryColumn) -> Binding<Bool> {
        Binding {
            columns.contains(column)
        } set: { isOn in
            if let columns = HistoryColumn.toggled(columns, column, isOn: isOn) {
                columnsRaw = HistoryColumn.encode(columns)
            }
        }
    }

    private struct AppearanceDot: View {
        let appearance: Appearance

        var body: some View {
            ZStack {
                Circle().fill(fill)
                if appearance == .system {
                    LowerRightHalf().fill(Color.black)
                } else if appearance == .gentlyWeeps {
                    LowerRightHalf().fill(Color(red: 0.84, green: 0.894, blue: 0.922))
                }
            }
            .clipShape(Circle())
            .overlay { Circle().stroke(appearance == .whiteAlbum ? Color(white: 0.83) : Color(.systemGray3), lineWidth: 1) }
            // 白い紙が少し浮いて見えるようにして、「ライト」の白い丸と見分ける
            .shadow(color: .black.opacity(appearance == .whiteAlbum ? 0.25 : 0), radius: 1, x: 0.5, y: 1)
            .frame(width: 22, height: 22)
            .accessibilityHidden(true)
        }

        private var fill: Color {
            switch appearance {
            case .system, .light, .gentlyWeeps: .white
            case .dark: .black
            case .whiteAlbum: Appearance.whiteAlbum.theme.background
            }
        }
    }

    private struct LowerRightHalf: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
                path.closeSubpath()
            }
        }
    }
}
