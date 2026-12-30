import SwiftUI
import UniformTypeIdentifiers

/// CSV の読み込み。ファイルを選ぶ前に列の書き方を見せ、読み込む前に足す内容を確かめさせる。
/// ほかのアプリから「このアプリで開く」で渡された CSV は、開いたらすぐに読む（#138）
struct CSVImportView: View {
    @Environment(\.appDatabase) private var database
    @AppStorage(SettingsKey.weightUnit) private var unit = WeightUnit.kg
    /// ほかのアプリから渡された CSV。設定から開いたときは nil
    var openedURL: URL?
    @State private var isImporting = false
    @State private var hasLoadedOpened = false
    @State private var problems: [CSVImport.Problem] = []
    @State private var pending: Pending?
    @State private var message: String?

    struct Pending: Identifiable {
        let id = UUID()
        var records: [CSVImport.ImportRecord]
        var plan: CSVImport.Plan
    }

    private var columns: [(name: String, rule: String)] { zip(CSVExport.header(in: .current, unit: unit), [
        String(localized: "種目の名前。名前と部位が同じ種目があればその種目に足し、無ければ種目を作る"),
        String(localized: "\(Part.allCases.map(\.label).joined(separator: String(localized: "・")))のどれか"),
        String(localized: "2026/11/07 の形"),
        String(localized: "19:30 の形(24 時間)。種目・部位・日付・時刻が同じ行は、1 回の記録にまとめる"),
        String(localized: "1 回の記録の中の順番。1 以上の整数"),
        String(localized: "0 以上の数。小数も書ける。見出しの単位（kg か lb）で読む"),
        String(localized: "1 以上の整数"),
        String(localized: "空か、1〜10 の数"),
        String(localized: "空か、0 以上の整数"),
        String(localized: "空でもよい。同じ記録の行には、同じメモを書くか、1 行だけに書く"),
    ]).map { (name: $0, rule: $1) } }

    var body: some View {
        Form {
            Group {
                // ほかのアプリから開いたときは、読めなかった理由を画面の下まで送らずに見せるため、結果を上に出す
                if openedURL != nil {
                    result
                }
                Section {
                    Text("書き出す CSV と同じ列の CSV を読み込み、今ある記録に足します。同じ種目に同じ日付と時刻の記録が既にあれば、その記録は読み込みません。日付と時刻は、この端末のタイムゾーンの時刻として読みます。")
                        .font(.callout)
                }
                Section("列") {
                    ForEach(columns, id: \.name) { column in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(column.name)
                            Text(column.rule)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Section("例") {
                    ScrollView(.horizontal) {
                        Text(CSVImport.sample(unit: unit).replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .newlines))
                            .font(.footnote.monospaced())
                            .fixedSize()
                            .padding(.vertical, 4)
                    }
                    // 見本は、ほかのアプリの記録と一緒に AI のアプリへ渡して、この形に整えてもらうのにも使う
                    let sample = CSVFile.sample(unit: unit)
                    ShareLink(item: sample, preview: SharePreview("\(sample.name).csv")) {
                        Text("見本の CSV を書き出す")
                    }
                }
                Section {
                    Button("ファイルを選んで読み込む") { isImporting = true }
                        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
                            do {
                                load(try result.get())
                            } catch {
                                problems = []
                                message = String(localized: "ファイルを読めません: \(error.localizedDescription)")
                            }
                        }
                } footer: {
                    if openedURL == nil, let message {
                        Text(message)
                    }
                }
                if openedURL == nil {
                    result
                }
            }
            .themedFormRow()
        }
        .themedForm()
        .themedBackButton(hidden: openedURL != nil)
        // CI のシミュレーターでだけ、画面に移った後も右端のスクロールのつまみが消えずに写り、見た目の回帰テストが
        // 毎回落ちた（#154 の PR 160）。説明を読むだけの画面で、つまみが無くても困らないので出さない
        .scrollIndicators(.hidden)
        .navigationTitle("CSV の読み込み")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $pending) { pending in
            CSVImportConfirmView(plan: pending.plan) {
                save(pending.records)
            }
        }
        .task {
            // 読んだら受け取り用のファイルを消すので、もう一度出たときに読み直さない
            guard let openedURL, !hasLoadedOpened else { return }
            hasLoadedOpened = true
            load(openedURL)
        }
    }

    /// 読めなかった行と、読み込んだ結果
    @ViewBuilder private var result: some View {
        if openedURL != nil, let message {
            Section {
                Text(message)
            }
        }
        if !problems.isEmpty {
            Section {
                ForEach(problems, id: \.self) { problem in
                    Text(problem.text)
                        .font(.footnote)
                }
            } header: {
                Text("読み込めない行があります(\(problems.count))")
                    .foregroundStyle(.red)
            } footer: {
                Text("どの行も読み込んでいません。直してから、もう一度読み込みます。")
            }
        }
    }

    private func load(_ url: URL) {
        problems = []
        message = nil
        do {
            let accessing = url.startAccessingSecurityScopedResource()
            defer {
                if accessing { url.stopAccessingSecurityScopedResource() }
            }
            let data = try Data(contentsOf: url)
            // ほかのアプリから渡されたファイルは、このアプリの受け取り用のフォルダに写したものなので、読んだら消す
            if url.deletingLastPathComponent().lastPathComponent.hasSuffix("Inbox") {
                try? FileManager.default.removeItem(at: url)
            }
            switch CSVImport.records(data, guideUnit: unit) {
            case .failure(let failure):
                problems = failure.problems
            case .success(let records):
                let plan = try database.reader.read { try CSVImport.plan($0, records, timeZone: .current) }
                pending = Pending(records: records, plan: plan)
            }
        } catch {
            message = String(localized: "ファイルを読めません: \(error.localizedDescription)")
        }
    }

    private func save(_ records: [CSVImport.ImportRecord]) {
        do {
            let plan = try database.writer.write { try CSVImport.save($0, records, timeZone: .current) }
            message = String(localized: "記録 \(plan.records.count) 件・セット \(plan.setCount) 件を読み込みました。")
        } catch {
            message = String(localized: "記録を保存できません: \(error.localizedDescription)")
        }
        pending = nil
    }
}

/// 読み込む前に、足す記録の数と新しく作る種目を確かめる
private struct CSVImportConfirmView: View {
    @Environment(\.dismiss) private var dismiss
    let plan: CSVImport.Plan
    let onImport: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        LabeledContent("足す記録", value: String(localized: "\(plan.records.count) 件"))
                        LabeledContent("足すセット", value: String(localized: "\(plan.setCount) 件"))
                        if plan.skipped > 0 {
                            LabeledContent("重なっていて読み込まない記録", value: String(localized: "\(plan.skipped) 件"))
                        }
                    } footer: {
                        if plan.records.isEmpty {
                            Text("足す記録がありません。どの記録も、今ある記録と重なっています。")
                        }
                    }
                    if !plan.newExercises.isEmpty {
                        Section("新しく作る種目(\(plan.newExercises.count))") {
                            ForEach(plan.newExercises, id: \.self) { Text($0) }
                        }
                    }
                    if !plan.hiddenExercises.isEmpty {
                        Section {
                            ForEach(plan.hiddenExercises, id: \.self) { Text($0) }
                        } header: {
                            Text("記録を足す非表示の種目(\(plan.hiddenExercises.count))")
                        } footer: {
                            Text("ホームの「非表示の種目」の中にあります。")
                        }
                    }
                }
                .themedFormRow()
            }
            .themedForm()
            .navigationTitle("読み込む内容")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ThemedToolbarItems(placement: .cancellationAction) {
                    Button("キャンセル", systemImage: "xmark") { dismiss() }
                }
                ConfirmToolbarItem("読み込む", isDisabled: plan.records.isEmpty, action: onImport)
            }
        }
        .presentationDetents([.medium, .large])
    }
}
