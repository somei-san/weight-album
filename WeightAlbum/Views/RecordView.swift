import GRDB
import SwiftUI

/// 種目の記録。今日の記録と新しい記録は編集モード、前日以前の記録は閲覧モードで開く
struct RecordView: View {
    enum Target: Hashable {
        case existing(recordId: Int64)
        case new(exerciseId: Int64)
    }

    /// 画面の行。重さと回数が入るとセットとして保存する。空の行は保存しない
    struct SetRow: Identifiable {
        let id = UUID()
        /// 保存したセット。重さか回数を消して行を離れたときに、この値に戻す
        var saved: WorkoutSet?
        var weight = ""
        var reps = ""
        var rpe = ""
        var rir = ""
        /// 保存してある重さ（kg）から weight の欄に書いた文字と、その重さ。kg の記録をポンドで開くと、欄には丸めた値が入る。
        /// 打ち直していなければ元の重さで保存し、回数だけを直したときや、写したときに、重さがずれないようにする
        private(set) var writtenWeight: (text: String, kilograms: Double)?
        /// 重さが、打ったものではなく、1 つ上の行から写したものか
        var isWeightCopied = false

        /// 重さの欄に、保存してある重さ（kg）を unit の単位で入れる
        mutating func write(kilograms: Double, unit: WeightUnit) {
            weight = Format.weight(kilograms, unit: unit)
            writtenWeight = (weight, kilograms)
        }

        /// 保存する重さ（kg）。欄の値は unit の単位で読む
        func kilograms(_ unit: WeightUnit) -> Double? {
            guard let weightValue else { return nil }
            if let writtenWeight, Double(writtenWeight.text) == weightValue { return writtenWeight.kilograms }
            return unit.toKilograms(weightValue)
        }

        /// 欄の重さ。単位は設定の単位。規定の桁数で打つと「095.」のように末尾に「.」が残ることがあるので、外して読む
        var weightValue: Double? {
            Double(weight.hasSuffix(".") ? String(weight.dropLast()) : weight).flatMap { $0 >= 0 ? $0 : nil }
        }
        var repsValue: Int? { Int(reps).flatMap { $0 > 0 ? $0 : nil } }
        var isFilled: Bool { weightValue != nil && repsValue != nil }
        /// 1〜10 の外は未入力として扱う
        var rpeValue: Double? { Double(rpe).flatMap { (1...10).contains($0) ? $0 : nil } }
        /// 0 より小さい値は未入力として扱う
        var rirValue: Int? { Int(rir).flatMap { $0 >= 0 ? $0 : nil } }

        /// i 行目を消すと 1 回の記録ごと消えるか。保存したセットが、その行だけのとき
        static func deletesRecord(_ rows: [SetRow], at i: Int) -> Bool {
            rows[i].saved != nil && rows.filter { $0.saved != nil }.count == 1
        }

        /// 行を消した後の、残りのセット。順番を画面の行の順に詰め直す。後で足すセットと順番が重ならないようにするため
        static func renumbered(_ remaining: [SetRow]) -> [WorkoutSet] {
            remaining.enumerated().compactMap { index, row in
                row.saved.map { set -> WorkoutSet in
                    var set = set
                    set.position = index
                    return set
                }
            }
        }
    }

    /// 一覧のセットの欄に並べるもの。セットの行と、いちばん下のセットの下に挟む境目
    private enum ListItem: Identifiable {
        case row(Int, SetRow)
        case boundary(String)

        var id: String {
            switch self {
            case .row(_, let row): row.id.uuidString
            case .boundary(let id): id
            }
        }
    }

    private enum Field: Hashable {
        case weight(UUID), reps(UUID), intensity(UUID)

        var rowId: UUID {
            switch self {
            case .weight(let id), .reps(let id), .intensity(let id): id
            }
        }

        /// UI テストで欄を探す名前。重さと回数は、画面の並び順で 1 行に 2 つずつ並ぶものとして探す
        var accessibilityIdentifier: String {
            switch self {
            case .weight, .reps: "重さと回数"
            case .intensity: "強度"
            }
        }
    }

    /// 編集を終える道。片方だけのセットがあれば、どちらでも先に知らせる
    private enum Exit {
        /// 種目の履歴に戻る
        case close
        /// 過去の記録の編集を終えて、閲覧モードに戻る
        case finishEditing
    }

    let target: Target

    /// この画面の文字の大きさの上限。これより大きいと、「102.5 kg × 10 回」が 1 行に収まらず、数字が「…」に省かれる。
    /// 欄の幅（ScaledMetric）にも効くよう、この画面を作る側で付ける
    static let maxTextSize = DynamicTypeSize.accessibility2

    @Environment(\.appDatabase) private var database
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SettingsKey.intensity) private var intensity = IntensityKind.initial
    @AppStorage(SettingsKey.weightUnit) private var weightUnit = WeightUnit.kg
    @AppStorage(SettingsKey.showsElapsed) private var showsElapsed = ShowsElapsed.initial
    @AppStorage(SettingsKey.setTrailing) private var setTrailing = SetTrailing.initial
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var model = RecordModel()
    @State private var isChoosingDate = false
    @Environment(OpenedFile.self) private var openedFile: OpenedFile?
    @State private var isConfirmingRecordDelete = false
    /// 片方だけのセットを知らせている間の、終え方と中身。閉じるアニメーションの間も文が変わらないよう、出したときの値を持つ
    @State private var exitWarning: (exit: Exit, sets: RecordModel.UnsavedSets)?
    @State private var isWarningExit = false
    @FocusState private var focus: Field?
    @FocusState private var isMemoFocused: Bool
    @State private var isKeyboardShown = false
    /// 最後に入っていた数字の欄。メモではボタンを出さないので、メモに入ったら nil にする
    @State private var lastFocus: Field?
    private let memoId = "memo"
    /// 欄の最小の幅。重さは「102.5」、回数は 1 桁が収まる幅。RPE は押しやすいよう 44pt 取る。文字の大きさの設定に合わせて広げる。
    /// 重さは行ごとに数字の右端がそろうよう広めに取り、回数は「×」と数字が離れないよう狭く取る
    @ScaledMetric(relativeTo: .title2) private var weightWidth: CGFloat = 66
    @ScaledMetric(relativeTo: .title2) private var repsWidth: CGFloat = 16
    @ScaledMetric(relativeTo: .subheadline) private var intensityWidth: CGFloat = 44
    /// 前日以前の行で、「回」と RPE のあいだの空き。RPE が回数にも右端の 1RM にも寄って見えない幅にする
    @ScaledMetric(relativeTo: .subheadline) private var intensityGap: CGFloat = 34
    /// セットの番号の幅。2 桁の番号が収まる幅
    @ScaledMetric(relativeTo: .body) private var setNumberWidth: CGFloat = 24
    /// 行の中身の左右の余白。List の行と同じ 16pt。境目は行の余白を 0 にして自分で線を引くので、この値でそろえる
    private let rowInset: CGFloat = 16
    /// 境目の高さ。複製のボタンを押しやすいよう、ボタンの高さに合わせて取る
    @ScaledMetric(relativeTo: .body) private var boundaryHeight: CGFloat = 32
    /// キーボードのツールバーの、キーボードの上端からボタンの上端までの高さ。iOS 26 のシミュレーターの画面で測った 50pt に、少し余白を足した
    @ScaledMetric(relativeTo: .body) private var keyboardToolbarHeight: CGFloat = 56

    var body: some View {
        ScrollViewReader { proxy in
            list
                // メモの欄は、欄に入ってもリストが送らず、キーボードに隠れる。キーボードが出たら、下に空けた余白の上まで自分で送る。
                // 数字の欄からメモへ移るときはキーボードが出たままで、出たときの通知が来ないことがあるので、大きさが変わったときと欄に入ったときにも送る
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidChangeFrameNotification)) { _ in
                    scrollToMemo(proxy)
                }
                .onChange(of: isMemoFocused) { scrollToMemo(proxy) }
                .onChange(of: model.memo) { scrollToMemo(proxy) }
        }
    }

    private func scrollToMemo(_ proxy: ScrollViewProxy) {
        guard isMemoFocused else { return }
        withAnimation { proxy.scrollTo(memoId, anchor: .bottom) }
    }

    private var list: some View {
        List {
            Section {
                Text("前回  \(model.previousText)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .themedListRow()
            }
            Section {
                ForEach(listItems) { item in
                    switch item {
                    case .row(let i, let row):
                        setRow(i, row)
                    case .boundary:
                        boundary
                    }
                }
                if model.isEditing {
                    addButtons
                        .themedListRow()
                        .listRowSeparator(.hidden)
                }
            }
            Section("メモ") {
                Group {
                    if model.isEditing {
                        TextField("メモ", text: $model.memo, axis: .vertical)
                            .cursorHiddenInUITests()
                            .focused($isMemoFocused)
                            .id(memoId)
                            .onChange(of: model.memo) { model.saveMemo() }
                    } else {
                        Text(model.memo)
                    }
                }
                .themedListRow()
            }
        }
        .listStyle(.plain)
        .themedList(showsDecoration: true)
        // 境目の行は、ふつうの行の最小の高さ（44pt）より低くする
        .environment(\.defaultMinListRowHeight, 0)
        // 境目は、いちばん下のセットが変わったときと、次の行に打ち始めたときに動く。
        // 同じ行を動かすので、消えて出直さずにすべって移る。視差効果を減らす設定では、すべらせずに薄く消して出し直す
        .animation(motion, value: boundaryState)
        // キーボードが閉じ始めるのは、なぞる指がキーボードの上端に触れてから。キーボードより上でなぞる間は閉じないので、打ちながら上のセットを見返せる
        .scrollDismissesKeyboard(.interactively)
        .navigationBarTitleDisplayMode(.inline)
        // 入れたセットとメモはその場で保存しているが、「‹」では残るのか不安になるので、今日の記録の左上は「保存して戻る」の「✓」にする（#137）。
        // シートの「保存して閉じる」と同じ見た目（「‹」と同じガラスの丸に緑の✓）。左端から右へなぞって戻るのは今までどおり（ButtonShapes.swift）。
        // ただし、まだセットもメモも保存していない（戻ると何も残らない）間は「‹」のままにし、最初に保存した時点で「✓」に変える。
        // 「✓」が出ていれば記録が残っている、と見て分かるようにするため。
        // 過去の記録は、見るだけのときは何も変えないので「‹」のまま。編集中は右上の「✓」（完了）で編集を終えさせ、
        // 左上は出さない。「✓」と「完了」が並ぶと、どちらを押せばよいか迷うため
        // 重さか回数の片方だけを打ったセットがあるときは、OS の「‹」では戻る前に止められないので、同じ形の自前の「‹」に替える
        .themedBackButton(hidden: model.isPast ? model.isEditing : hasSavedRecord || warnsBeforeExit)
        .toolbar {
            if !model.isPast {
                if hasSavedRecord {
                    ConfirmToolbarItem("保存して戻る", placement: .topBarLeading, identifier: "BackButton") { leave(.close) }
                } else if warnsBeforeExit {
                    ThemedToolbarItems(placement: .topBarLeading) {
                        Button("戻る", systemImage: "chevron.backward") { leave(.close) }
                            .accessibilityIdentifier("BackButton")
                    }
                }
            }
        }
        // 左端からなぞって戻るときも、同じように止めて知らせる
        .onChange(of: warnsBeforeExit, initial: true) { _, warns in
            BackSwipe.intercept = warns ? { leave(.close) } : nil
        }
        .onDisappear { BackSwipe.intercept = nil }
        .alert(exitWarning?.sets.title ?? "", isPresented: $isWarningExit, presenting: exitWarning) { warning in
            Button("保存せずに閉じる", role: .destructive) {
                model.discardUnsavedSets()
                finish(warning.exit)
            }
            Button("入力に戻る", role: .cancel) {}
        } message: { warning in
            Text(warning.sets.message)
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 2) {
                    Text(model.exercise?.name ?? "").font(.headline)
                    if model.isEditing {
                        Button { isChoosingDate = true } label: {
                            Text(dateText + " ▾")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .frame(minHeight: 44)
                        .accessibilityHint("日付と時刻を変える")
                    } else {
                        Text(dateText).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if model.isPast {
                // 空の行・境目・「＋」がまとめて出入りするので、いきなり変えずに動かす
                if model.isEditing {
                    ConfirmToolbarItem("完了", placement: .topBarTrailing) { leave(.finishEditing) }
                } else {
                    ThemedToolbarItems(placement: .topBarTrailing) {
                        // 「‹」や「✓」と同じ丸にそろうよう、文字ではなく鉛筆だけを出す（#164）。
                        // 四角に鉛筆の square.and.pencil は、種目の履歴で「メモあり」の印に使っているので避ける
                        Button("編集", systemImage: "pencil") {
                            focus = nil
                            withAnimation(motion) { model.isEditing = true }
                        }
                    }
                }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                if let barFocus, model.isEditing {
                    switch barFocus {
                    case .weight:
                        copyAboveButton(rowAbove?.weightValue.map(Format.number), unit: model.unit.label, action: copyWeightAbove)
                    case .reps:
                        copyAboveButton(rowAbove?.repsValue.map(String.init), unit: String(localized: "回"), action: copyRepsAbove)
                    case .intensity:
                        EmptyView()
                    }
                    Spacer()
                    // 1 セットごとに何度も押すボタンなので、塗らずに文字を大きくし、押せる範囲を広げる
                    Button(action: moveToNextField) {
                        Text(closesKeyboard ? "閉じる" : "次へ")
                            .font(.title3)
                            .padding(.horizontal, 8)
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                    }
                    // `.tint(.accentColor)` は、画面全体ではなくツールバーのボタンそれぞれに付ける。画面全体に付けると、過去の記録の「編集」のボタンまで `.accentColor` になるため
                    .tint(theme.accent)
                    .noButtonShapeUnderline(tinted: true)
                }
            }
        }
        // キーボードのツールバーはキーボードの上に浮き、OS は打っている欄をツールバーの裏までしか送らないので、欄が隠れる。
        // ツールバーの高さの分だけ下を空け、打っている欄がツールバーより上に来るようにする。
        // ツールバーを出さないメモでも少し空ける。欄がキーボードにくっついて見えないようにするため
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if isKeyboardShown && model.isEditing {
                Color.clear.frame(height: barFocus != nil ? keyboardToolbarHeight : 20)
            }
        }
        // 下の余白は、キーボードと同じ時間をかけて出し入れする。すぐに出し入れすると、キーボードがまだ動いている間に一覧だけが跳ねる
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { note in
            withAnimation(Self.keyboardAnimation(note)) { isKeyboardShown = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { note in
            withAnimation(Self.keyboardAnimation(note)) { isKeyboardShown = false }
        }
        .dismissesKeyboardOnTapOutside()
        .sheet(isPresented: $isChoosingDate) {
            DateTimeSheet(date: model.performedAt, timeZone: model.record?.timeZone ?? .current) { date in
                model.changeDate(date)
                Task { await model.loadContext() }
            }
        }
        // ほかのアプリから CSV を渡されたら、ホームが読み込みのシートを出せるように閉じる
        .onChange(of: openedFile?.url) { _, url in
            if url != nil {
                isChoosingDate = false
                isWarningExit = false
            }
        }
        .confirmationDialog("記録を削除", isPresented: $isConfirmingRecordDelete, titleVisibility: .visible) {
            Button("記録を削除", role: .destructive) {
                if model.deleteRecord() { dismiss() }
            }
        } message: {
            Text("最後のセットを消すと、この記録ごと消えます。元に戻せません。")
        }
        .task {
            do {
                try await model.load(target, database: database, unit: weightUnit)
            } catch {
                print("種目の記録を読めない: \(error)")
                dismiss()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { note in
            // 数字の欄に入ったら、カーソルを数字の一番右に置く。⌫ で右から消せるようにするため。
            // 右寄せの欄の、数字より左の空いたところを押すと、カーソルが一番左に来てしまう。
            // 押した位置にカーソルを置くのは欄に入った後なので、次の描画まで待ってから動かす
            guard let textField = note.object as? UITextField,
                  [.decimalPad, .numberPad].contains(textField.keyboardType) else { return }
            Task { @MainActor in
                let end = textField.endOfDocument
                textField.selectedTextRange = textField.textRange(from: end, to: end)
            }
        }
        .onChange(of: focus) { old, new in
            if let old, old.rowId != new?.rowId {
                model.restoreIfCleared(old.rowId)
            }
            // 規定の桁数で打った「095.」は、欄を離れたら「95」と出す
            if let old, old != new { model.tidy(old.rowId) }
            if let new { lastFocus = new }
        }
        .onChange(of: isMemoFocused) { _, isFocused in
            if isFocused { lastFocus = nil }
        }
    }

    /// セットかメモを 1 つでも保存して、1 回の記録ができているか。戻っても記録が残るかどうか
    private var hasSavedRecord: Bool { model.record != nil }

    /// 重さか回数の片方だけを打ったセットがあり、終える前に知らせるか
    private var warnsBeforeExit: Bool { model.isEditing && !model.unsavedSets.isEmpty }

    /// 編集を終える。片方だけのセットがあれば、終えずに知らせる
    private func leave(_ exit: Exit) {
        focus = nil
        guard warnsBeforeExit else { return finish(exit) }
        exitWarning = (exit, model.unsavedSets)
        isWarningExit = true
    }

    private func finish(_ exit: Exit) {
        switch exit {
        case .close: dismiss()
        case .finishEditing: withAnimation(motion) { model.isEditing = false }
        }
    }

    /// 表示が変わるときの動き。アプリ全体でそろえる
    private var motion: Animation { Motion.animation(reduceMotion: reduceMotion) }

    /// 一覧に並べるもの。編集モードでは、いちばん下のセットのすぐ下に境目を挟む。
    /// 境目の ID は変えずに挟む位置だけを変え、List が同じ行をすべらせて動かすようにする。
    /// 視差効果を減らす設定では、位置ごとに ID を変え、動かさずに消して出し直させる
    private var listItems: [ListItem] {
        var items = model.rows.enumerated().map { ListItem.row($0.offset, $0.element) }
        if model.isEditing, let last = model.lastSetIndex {
            items.insert(.boundary(reduceMotion ? "boundary-\(last)" : "boundary"), at: last + 1)
        }
        return items
    }

    /// 境目の動きを決める状態。変わったときに一覧をアニメーションさせる
    private var boundaryState: [Int] {
        [model.lastSetIndex ?? -1, model.isTypingNextRow ? 1 : 0]
    }

    @ViewBuilder private func setRow(_ i: Int, _ row: SetRow) -> some View {
        if model.isEditing {
            Group {
                if model.isPlanned(i) {
                    plannedRow(i)
                } else {
                    editRow(i, row)
                }
            }
            .inked()
            // 行の下の線は、OS の区切り線ではなく、行の背景に自分で引く。
            // OS の区切り線は、行を消して下の行が詰まり終わった後に、出し入れがまとめて反映され、線が一瞬出て消えるため。
            // 背景に引けば、線は行と一緒に動き、出し入れも行の動きと同じ時間で薄く変わる。
            // いちばん下のセットの下の線は、境目が自分で引く。一番下の行の下には「＋」が来るので、線を引かない
            .listRowSeparator(.hidden, edges: .bottom)
            .listRowBackground(rowBackground(showsLine: i != model.lastSetIndex && i != model.rows.count - 1))
            .swipeActions {
                // destructive にすると、最後のセットで確認を出す前に行を消すアニメーションが走る
                Button("削除") { deleteRow(row.id) }
                    .tint(.red)
            }
            .contextMenu {
                Section("\(i + 1) セット目") {
                    Button("削除", systemImage: "trash", role: .destructive) { deleteRow(row.id) }
                }
            }
        } else if let set = row.saved {
            // 閲覧モードは空の行を出さないので、番号はセットだけで数える
            viewRow(model.rows[..<i].filter { $0.saved != nil }.count + 1, set)
                .themedListRow()
        }
    }

    /// 編集モードの行の背景。下の端に、OS の区切り線と同じ太さ（1pt）、色、左右の余白で線を引く
    private func rowBackground(showsLine: Bool) -> some View {
        theme.background
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(theme.line)
                    .frame(height: 1)
                    .padding(.horizontal, rowInset)
                    .opacity(showsLine ? 1 : 0)
            }
    }

    /// 予定の行。次に打つ行より下の空の行で、薄く出して打てなくする。押すと次に打つ行に入る
    private func plannedRow(_ i: Int) -> some View {
        rowLayout {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(i + 1)")
                    .font(.body.weight(.light))
                    .frame(width: setNumberWidth, alignment: .leading)
                ZStack(alignment: .trailing) {
                    widestFixedWeight
                    Text("–")
                }
                .font(.title2)
                .frame(minWidth: weightWidth, alignment: .trailing)
                Text(model.unit.label).font(.caption)
                Text("×").font(.footnote).padding(.horizontal, 4)
                Text("–").font(.title2).frame(minWidth: repsWidth, alignment: .trailing)
                Text("回").font(.caption)
            }
            .fixedSize()
            if !isStacked { Spacer() }
            trailingLayout {
                if intensity != .none {
                    HStack(spacing: 2) {
                        Text(intensity.label).font(.caption)
                        Text("–").font(.subheadline).frame(width: intensityWidth)
                    }
                }
                if isStacked { Spacer() }
                if let text = setTrailing.text(weight: nil, reps: nil, unit: model.unit) {
                    Text(text).font(.caption2)
                }
            }
        }
        .monospacedDigit()
        .foregroundStyle(.quaternary)
        .frame(minHeight: 60)
        .contentShape(.rect)
        .onTapGesture {
            if let next = model.nextRowIndex { focus = .weight(model.rows[next].id) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(i + 1) セット目（予定）")
    }

    /// いちばん下のセットと次の行の境目。線の上に、いちばん下のセットからの経過時間と、同じセットを足す複製のボタンを重ねる。
    /// 次の行に打ち始めたら、複製のボタンを消し、経過時間を小さく薄くして左に寄せる。打っている行の邪魔にならないようにするため
    private var boundary: some View {
        let typing = model.isTypingNextRow
        return ZStack {
            Rectangle()
                .fill(theme.line)
                .frame(height: 1 / displayScale)
                // ほかの区切り線と同じく、左右とも行の中身の端（16pt 内側）でそろえる
                .padding(.horizontal, rowInset)
            HStack(spacing: 4) {
                if showsElapsed {
                    elapsed(compact: typing)
                }
                if !typing, model.lastSet != nil {
                    Button(action: duplicateLastSet) {
                        Image(systemName: "plus.square.on.square")
                            .font(.body)
                            .foregroundStyle(theme.accent)
                            .frame(minWidth: 44, minHeight: boundaryHeight)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("同じセットを追加")
                    .transition(.opacity.combined(with: .scale(scale: 0.6)))
                }
            }
            .padding(.horizontal, typing ? 6 : 10)
            // 線を切って、線の上に置いたように見せる
            .background(theme.background)
            .frame(maxWidth: .infinity, alignment: typing ? .leading : .center)
            .padding(.leading, typing ? rowInset + setNumberWidth + 4 : 0)
        }
        .frame(height: boundaryHeight)
        .themedListRow()
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
    }

    /// 重さ × 回数の下に、添えるものを回すか。アクセシビリティの文字の大きさでは、横に並べると 1 行に収まらない
    private var isStacked: Bool { textSize.isAccessibilitySize }

    /// セットの行の並べ方。並べ方を変えても打っている欄を保つよう、HStack と VStack を if で分けずに AnyLayout で切り替える
    private var rowLayout: AnyLayout {
        isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout())
    }

    /// 添えるもの（強度と、設定で選んだ値）の並べ方。下に回したときは、1 行を左右に使う
    private var trailingLayout: AnyLayout {
        isStacked ? AnyLayout(HStackLayout(alignment: .firstTextBaseline)) : AnyLayout(VStackLayout(alignment: .trailing, spacing: 0))
    }

    /// 左に打つもの（重さ × 回数）、右に添えるもの（RPE か RIR と、設定で選んだ値（推定 1RM かボリューム））を置く
    private func editRow(_ i: Int, _ row: SetRow) -> some View {
        rowLayout {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                setNumber(i + 1)
                numberField(.weight(row.id), binding(row.id, \.weight), keyboard: .decimalPad, width: weightWidth,
                            digits: fixedWeightDigits)
                    .font(.title2)
                    .onChange(of: row.weight) { old, new in
                        let filter = weightFilter(.weight(row.id), old: old)
                        model.removeDisallowed(row.id, \.weight, filter: filter)
                        typeFixedDigits(.weight(row.id), \.weight, old: NumberInput.weight(old, unit: model.unit), new: filter(new))
                    }
                unit(model.unit.label)
                times
                numberField(.reps(row.id), binding(row.id, \.reps), keyboard: .numberPad, width: repsWidth,
                            digits: fixedRepsDigits)
                    .font(.title2)
                    .onChange(of: row.reps) { old, new in
                        model.removeDisallowed(row.id, \.reps, filter: NumberInput.reps)
                        typeFixedDigits(.reps(row.id), \.reps, old: NumberInput.reps(old), new: NumberInput.reps(new))
                    }
                unit(String(localized: "回"))
            }
            // 縮められるままだと、大きい文字で、回数が「…」に省かれ、「kg」が 2 行に割れた
            .fixedSize()
            if !isStacked { Spacer() }
            trailingLayout {
                if intensity != .none {
                    let (keyPath, filter) = intensity == .rpe
                        ? (\SetRow.rpe, NumberInput.rpe) : (\SetRow.rir, NumberInput.rir)
                    HStack(spacing: 2) {
                        unit(intensity.label)
                        numberField(.intensity(row.id), binding(row.id, keyPath),
                                    keyboard: intensity == .rpe ? .decimalPad : .numberPad, width: intensityWidth, alignment: .center)
                            .font(.subheadline)
                            .onChange(of: row[keyPath: keyPath]) { model.removeDisallowed(row.id, keyPath, filter: filter) }
                    }
                }
                if isStacked { Spacer() }
                if let text = setTrailing.text(weight: row.kilograms(model.unit), reps: row.repsValue, unit: model.unit) {
                    Text(text)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        }
        .frame(minHeight: 60)
    }

    /// 重さ × 回数の後ろに RPE か RIR を続け、設定で選んだ値（推定 1RM かボリューム）を右端に添える
    private func viewRow(_ number: Int, _ set: WorkoutSet) -> some View {
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 0))
        return layout {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                setNumber(number)
                Text(Format.weight(set.weight, unit: model.unit))
                    .font(.title2)
                    .monospacedDigit()
                    .frame(minWidth: weightWidth, alignment: .trailing)
                unit(model.unit.label)
                times
                // 回数が 1 桁でも 2 桁分の幅を取り、後ろの RPE を行ごとに縦にそろえる。
                // 「回」は数字に付けたまま、余った幅は「回」の後ろに空ける
                ZStack(alignment: .leading) {
                    // どちらも縮めない。縮められるままだと、2 桁の回数が「…」に省かれ、1 桁の行に 2 桁分の幅も取れなかった
                    reps("88").fixedSize().hidden()
                    reps("\(set.reps)").fixedSize()
                }
            }
            // 重さ × 回数は、かたまりごと縮めない。縮められるままだと、右に空きがあっても 2 桁の回数が折り返す。
            // 回数の数字だけを縮めないと、数字が最小の幅からはみ出して「×」と重なる
            .fixedSize()
            let intensityValue = intensity == .rpe ? set.rpe.map(Format.number) : intensity == .rir ? set.rir.map(String.init) : nil
            let trailing = setTrailing.text(weight: set.weight, reps: set.reps, unit: model.unit).map {
                Text($0)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
            // 1 行に収まらない文字の大きさでは、RPE と 1RM を右端に上下に並べる。
            // 縮められるままだと、「RPE」と 1RM が 1 文字ずつ折り返した
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    if let intensityValue {
                        intensityLabel(intensityValue).padding(.leading, isStacked ? 0 : intensityGap)
                    }
                    Spacer(minLength: 8)
                    trailing
                }
                HStack(spacing: 0) {
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 2) {
                        if let intensityValue { intensityLabel(intensityValue) }
                        trailing
                    }
                }
            }
        }
        .frame(minHeight: 60)
    }

    private func intensityLabel(_ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            unit(intensity.label)
            Text(value).font(.subheadline).monospacedDigit()
        }
        .fixedSize()
    }

    private func reps(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(text)
                .font(.title2)
                .monospacedDigit()
                .frame(minWidth: repsWidth, alignment: .trailing)
            unit(String(localized: "回"))
        }
    }

    /// 数字の欄。欄の幅を数字の桁に合わせ、重さ × 回数が 1 つの塊に見えるようにする。
    /// 見た目は数字だけだが、押せる高さは 44pt 取る。打っている欄は数字の色で分かるようにする。
    /// digits は、規定の桁数で次の欄へ移る欄の桁数（#104）。打っている間だけ、桁ごとに短い下線を引き、あと何桁で移るかを見せる（#159）
    private func numberField(_ field: Field, _ text: Binding<String>, keyboard: UIKeyboardType, width: CGFloat,
                             alignment: TextAlignment = .trailing, digits: (integer: Int, fraction: Int)? = nil) -> some View {
        let typed = text.wrappedValue
        let showsSlots = digits != nil && focus == field
        // 打っている数字の左右に空けておく、残りの桁
        let rest: (before: String, after: String) = digits.flatMap { showsSlots ? NumberInput.remainingDigits(typed, integer: $0.integer, fraction: $0.fraction) : nil } ?? ("", "")
        let slots = rest.before + typed + rest.after
        // 欄の幅は、見えない Text で打った数字の幅を測って決め、width より狭くはしない。
        // TextField に fixedSize を付けて縮めると、空の欄が「–」の幅になり、
        // カーソルが見えず、押してもキーボードが出ないことがある
        return ZStack(alignment: .trailing) {
            if case .weight = field { widestFixedWeight }
            Text(slots.isEmpty ? "–" : slots)
                .monospacedDigit()
                .hidden()
        }
        .frame(minWidth: width, alignment: .trailing)
        .background(alignment: .trailing) {
            ZStack {
                if showsSlots {
                    DigitUnderlines(before: rest.before, typed: typed, after: rest.after)
                        .transition(DigitUnderlines.transition(reduceMotion: reduceMotion))
                }
            }
            .animation(motion, value: showsSlots)
        }
        .overlay(alignment: .trailing) {
            HStack(spacing: 0) {
                // 入力中の欄では、空でもカーソルだけを出す。中央寄せの空の欄で「–」を出すと、
                // カーソルが「–」の左に離れて出た。幅は上の Text が「–」で測るので変わらない
                TextField(focus == field ? "" : "–", text: text)
                    .keyboardType(keyboard)
                    .focused($focus, equals: field)
                    .multilineTextAlignment(alignment)
                    .monospacedDigit()
                    .foregroundStyle(focus == field ? theme.accent : .primary)
                    .cursorHiddenInUITests()
                    .accessibilityIdentifier(field.accessibilityIdentifier)
                // 打った数字を一の位の線の上に置くため、小数部の残りの分だけ右を空ける。整数部の残りの線は、欄の中の左に来る
                Text(rest.after)
                    .monospacedDigit()
                    .fixedSize()
                    .hidden()
                    .overlay {
                        // 残りの桁は欄の外なので、押すとキーボードが閉じる。欄の中を押したときと同じく、閉じないようにする
                        if !rest.after.isEmpty { KeepsKeyboard().frame(height: 44) }
                    }
            }
        }
        .frame(minHeight: 44)
        // 欄の上下の余白を押しても、その欄に入るようにする
        .background { Color.clear.contentShape(.rect).onTapGesture { focus = field } }
    }

    /// 規定の桁数の重さがいちばん広いとき（「000.00」）の幅を取る、見えない文字。
    /// 欄に出入りするたびに「kg」より右が左右に動かないよう、打っていない間も同じ幅を空けておく
    @ViewBuilder private var widestFixedWeight: some View {
        if let digits = fixedWeightDigits {
            let widest = NumberInput.remainingDigits("", integer: digits.integer, fraction: digits.fraction)
            Text(widest.before + widest.after)
                .monospacedDigit()
                .hidden()
        }
    }

    /// 重さを規定の桁数で打つ種目の、整数部と小数部の桁数。そうでない種目は nil
    private var fixedWeightDigits: (integer: Int, fraction: Int)? {
        guard let exercise = model.exercise, exercise.fixesWeightDigits else { return nil }
        return (exercise.weightIntegerDigits, exercise.weightFractionDigits)
    }

    /// 回数を規定の桁数で打つ種目の桁数。そうでない種目は nil
    private var fixedRepsDigits: (integer: Int, fraction: Int)? {
        guard let exercise = model.exercise, exercise.fixesRepsDigits else { return nil }
        return (min(exercise.repsDigits, NumberInput.Limit.reps), 0)
    }

    /// 1 つ上の行の値を写すボタン。アイコンの横に写す値と単位を出し、写す値が無ければ押せなくする。押す前に、何が入るか分かるようにするため。
    /// 数字と単位は、アクセントの色にせず灰色にする。数字が大きく見えすぎず、控えめにするため。アイコンはアクセントの色のままにし、押せるボタンだと分かるようにする。
    /// 単位は、行の単位と同じ小ささにする。
    /// アイコンは、いちばん下のセットを写す複製のボタンからプラスを外した形にする
    private func copyAboveButton(_ value: String?, unit: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            // アイコンと値は Label ではなく横に並べる。キーボードのツールバーは、Label を渡すとアイコンしか出さない
            HStack(spacing: 6) {
                Image(systemName: "square.on.square")
                    .accessibilityLabel("前回と同じ")
                if let value {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(value).monospacedDigit()
                        Text(unit).font(.caption)
                    }
                    // `.secondary` だとボタンの中ではアクセントの色を薄くした色になるので、灰色を直接指定する
                    .foregroundStyle(Color(uiColor: .secondaryLabel))
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .tint(theme.accent)
        .noButtonShapeUnderline(tinted: true)
        .disabled(value == nil)
    }

    /// セットの番号。数えやすいよう本文と同じ大きさにし、重さ × 回数より前に出ないよう細く薄くする
    private func setNumber(_ number: Int) -> some View {
        Text("\(number)")
            .font(theme.hasCrystals ? .footnote : .body.weight(.light))
            .monospacedDigit()
            .foregroundStyle(.tertiary)
            .frame(width: setNumberWidth, alignment: theme.hasCrystals ? .center : .leading)
            .background {
                if theme.hasCrystals {
                    CrystalHexagon()
                        .stroke(theme.cardBorder ?? theme.line, lineWidth: 1)
                        .frame(width: setNumberWidth, height: setNumberWidth * 1.12)
                }
            }
    }

    private func unit(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
    }

    private var times: some View {
        Text("×").font(.footnote).foregroundStyle(.tertiary).padding(.horizontal, 4)
    }

    /// 行を足す「＋」。一覧の一番下に、いつも出しておく
    private var addButtons: some View {
        // List の中のボタンは、buttonStyle を指定しないと行の全体が押せる範囲になり、右の空いたところを押しても足される
        Button(action: addRow) { addButtonLabel("plus") }
            .buttonStyle(.plain)
            .accessibilityLabel("セットを追加")
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
    }

    /// いちばん下のセットからの経過時間。入れ忘れたセットに、画面を開き直したときに気づけるようにする。
    /// compact では、次の行を打っている間の控えめな出し方にする
    @ViewBuilder private func elapsed(compact: Bool) -> some View {
        // 入力時刻から 1 秒ごとに描き直す。開いた時刻から数えると、表示の秒が最大 1 秒遅れるため
        if let start = model.elapsedStart(now: Clock.now()) {
            TimelineView(.periodic(from: start, by: 1)) { _ in
                // TimelineView が渡す日時ではなく Clock から取る。UI テストで時刻を固定したときに、撮る画像の経過時間が毎回同じになるように
                let now = Clock.now()
                if model.elapsedStart(now: now) != nil {
                    let seconds = max(0, Int(now.timeIntervalSince(start)))
                    Label(Format.elapsed(seconds), systemImage: "clock")
                        .font((compact ? Font.caption2 : .subheadline).monospacedDigit())
                        .foregroundStyle(compact ? HierarchicalShapeStyle.tertiary : .secondary)
                        .accessibilityLabel("最後のセットから \(seconds / 60) 分 \(seconds % 60) 秒")
                }
            }
        }
    }

    private func addButtonLabel(_ systemImage: String) -> some View {
        Image(systemName: systemImage)
            .font(.title2)
            .foregroundStyle(.primary)
            .frame(width: 52, height: 52)
            .contentShape(.rect)
    }

    private var dateText: String {
        Format.date(model.performedAt, timeZone: model.record?.timeZone ?? .current, weekday: true, time: model.sharesDay)
    }

    private func binding(_ rowId: UUID, _ keyPath: WritableKeyPath<SetRow, String>) -> Binding<String> {
        Binding {
            model.value(rowId, keyPath)
        } set: { value in
            model.setValue(rowId, keyPath, value)
        }
    }

    // MARK: - 編集

    /// 予定の行を 1 行足す。足した行が次に打つ行なら、その行の重さの欄に入る。
    /// 行はいきなり出さずに、下の行を押し下げながら出す
    private func addRow() {
        let row = withAnimation(motion) { model.addRow() }
        if model.nextRowIndex.map({ model.rows[$0].id }) == row {
            focus = .weight(row)
        }
    }

    /// 写したセットは打つものが無いので、キーボードを閉じる
    private func duplicateLastSet() {
        focus = nil
        model.duplicateLastSet()
    }

    /// 写したら次の欄へ移る。前回と同じ値なら、その欄で打つものは無いため
    private func copyWeightAbove() {
        guard let focus, model.copyWeightAbove(focus.rowId) else { return }
        moveToNextField()
    }

    private func copyRepsAbove() {
        guard let focus, model.copyRepsAbove(focus.rowId) else { return }
        moveToNextField()
    }

    /// 重さ → 回数 → 強度（出しているときだけ）の順に次の欄へ移る。
    /// 行の最後の欄では、重さと回数がそろっていれば次の行の重さの欄へ移り、一番下の行なら行を足す。
    /// そろっていなければキーボードを閉じる。決めたセット数を、キーボードを出したまま打ち続けられるようにするため
    private func moveToNextField() {
        guard let focus else { return }
        switch focus {
        case .weight(let id):
            self.focus = .reps(id)
        case .reps(let id) where intensity != .none:
            self.focus = .intensity(id)
        case .reps(let id), .intensity(let id):
            // 一番下の行なら行を足すので、「＋」と同じく動かして足す
            if rowIsFilled(id), let next = withAnimation(motion, { model.rowAfter(id) }) {
                self.focus = .weight(next)
            } else {
                self.focus = nil
            }
        }
    }

    /// 重さの欄に入れる文字を決める処理。「.」が自動で入る欄では、「.」が入る前に届いた数字を小数部に回す。
    /// 打っている欄だけにするのは、「前回と同じ」で写した「100」を、整数 2 桁の種目で「10.0」に分けないようにするため
    private func weightFilter(_ field: Field, old: String) -> (String) -> String {
        let unit = model.unit
        guard focus == field, let digits = fixedWeightDigits, digits.fraction > 0 else { return { NumberInput.weight($0, unit: unit) } }
        return { NumberInput.weightInsertingDot(old: NumberInput.weight(old, unit: unit), new: $0, integer: digits.integer, unit: unit) }
    }

    /// 種目で規定の桁数で打つことにしている欄で、桁を打ち切ったら「.」を足すか、「次へ」と同じく次の欄へ移る（#104）。
    /// 打っている欄だけにするのは、「前回と同じ」で写した値などで動かないようにするため
    private func typeFixedDigits(_ field: Field, _ keyPath: WritableKeyPath<SetRow, String>, old: String, new: String) {
        let digits: (integer: Int, fraction: Int)? = switch field {
        case .weight: fixedWeightDigits
        case .reps: fixedRepsDigits
        case .intensity: nil
        }
        guard focus == field, let digits else { return }
        let result = NumberInput.fixedDigits(old: old, new: new, integer: digits.integer, fraction: digits.fraction)
        if result.text != new { model.setValue(field.rowId, keyPath, result.text) }
        if result.advances { moveToNextField() }
    }

    private func rowIsFilled(_ rowId: UUID) -> Bool {
        model.index(of: rowId).map { model.rows[$0].isFilled } ?? false
    }

    /// 行の最後の欄で、行を打ち終えていないときは「閉じる」を出す
    private var closesKeyboard: Bool {
        guard isLastFieldOfRow, let field = barFocus else { return false }
        return !rowIsFilled(field.rowId)
    }

    /// キーボードのツールバーに出すボタンを決める欄。キーボードが閉じ始めると focus は nil になるが、ツールバーはキーボードと一緒に下がり終えるまで、閉じる前の欄のボタンを出しておく
    private var barFocus: Field? {
        focus ?? lastFocus
    }

    private var isLastFieldOfRow: Bool {
        switch barFocus {
        case .intensity: true
        case .reps: intensity == .none
        case .weight, nil: false
        }
    }

    /// キーボードのツールバーに出している欄の、1 つ上の行
    private var rowAbove: SetRow? {
        barFocus.flatMap { model.rowAbove($0.rowId) }
    }

    /// キーボードの通知に入っている、キーボードが動く時間で進むアニメーション
    private static func keyboardAnimation(_ note: Notification) -> Animation {
        // 通知に時間が入っていないときは、iOS のキーボードがふだん動く時間にする
        let duration = note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.25
        return .easeInOut(duration: duration)
    }

    /// 行を消す。最後のセットでメモも無いときは記録ごと消えるので、消さずに確認を出す
    private func deleteRow(_ rowId: UUID) {
        guard model.index(of: rowId) != nil else { return }
        focus = nil
        // 消した行の下の行は、いきなり詰めずにすべらせて詰める
        if withAnimation(motion, { model.deleteRow(rowId) }) == .needsConfirmation {
            isConfirmingRecordDelete = true
        }
    }
}

/// 規定の桁数で打つ欄の、桁ごとの短い下線。線が数字で埋まると次の欄へ移ることを、形で伝える（#159）。
/// 電卓のように、整数部は一の位から入り、打つたびに左へずれる。打っている途中の数が、そのまま正しい位に見えるようにするため。
/// 数字より目立たないよう、細い灰色の線だけにする。打った数字は入力欄が出すので、ここでは幅だけを取る
private struct DigitUnderlines: View {
    /// 打った数字の左に残っている桁、打った文字、右に残っている桁
    let before: String
    let typed: String
    let after: String

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array((before + typed + after).enumerated()), id: \.offset) { index, character in
                Text(String(character))
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
                    // まだ打っていない小数点だけを薄く出す
                    .opacity(character == "." && index >= before.count + typed.count ? 1 : 0)
                    .overlay(alignment: .bottom) {
                        if character != "." {
                            Capsule()
                                .fill(Color(uiColor: .tertiaryLabel))
                                .frame(height: 1.5)
                                .padding(.horizontal, 1.5)
                                .offset(y: 2)
                        }
                    }
            }
        }
        .fixedSize()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// 欄を移るときの動き。前の欄の線は右へ縮んで消え、次の欄の線は左から伸びて出る。右の欄へ流れて移ったように見せるため。
    /// 視差効果を減らす設定では、伸び縮みさせずに薄く変える
    static func transition(reduceMotion: Bool) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        let stretch = { (anchor: UnitPoint) in
            AnyTransition.modifier(active: HorizontalScale(x: 0.01, anchor: anchor), identity: HorizontalScale(x: 1, anchor: anchor))
                .combined(with: .opacity)
        }
        return .asymmetric(insertion: stretch(.leading), removal: stretch(.trailing))
    }

    private struct HorizontalScale: ViewModifier {
        let x: CGFloat
        let anchor: UnitPoint

        func body(content: Content) -> some View {
            content.scaleEffect(x: x, y: 1, anchor: anchor)
        }
    }
}

/// 日付と時刻を選ぶシート。記録した場所のタイムゾーンで選ぶ。今日より後の日は選べない
private struct DateTimeSheet: View {
    @State var date: Date
    let timeZone: TimeZone
    let onDone: (Date) -> Void
    @Environment(\.dismiss) private var dismiss

    /// 今日の終わり。今日のうちなら、今より後の時刻も選べる
    private var endOfToday: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Clock.now()))!
        return tomorrow.addingTimeInterval(-1)
    }

    var body: some View {
        NavigationStack {
            VStack {
                DatePicker("日付", selection: $date, in: ...endOfToday, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                DatePicker("時刻", selection: $date, in: ...endOfToday, displayedComponents: .hourAndMinute)
                Spacer()
            }
            .padding()
            .environment(\.locale, AppLanguage.current.locale)
            .environment(\.timeZone, timeZone)
            .toolbar {
                ThemedToolbarItems(placement: .cancellationAction) {
                    Button("キャンセル", systemImage: "xmark") { dismiss() }
                }
                ConfirmToolbarItem("完了") {
                    onDone(date)
                    dismiss()
                }
            }
        }
        .presentationDetents([.large])
    }
}
