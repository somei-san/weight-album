import GRDB
import SwiftUI

/// 種目の削除。記録もすべて消えて元に戻せないので、「削除」と入力させてから消す
struct ExerciseDeleteView: View {
    let exercise: Exercise

    @Environment(\.appDatabase) private var database
    @Environment(\.dismiss) private var dismiss
    @State private var recordCount: Int?
    @State private var confirmation = ""

    /// 英語では「Delete」。キーボードによって先頭が大文字にも小文字にもなるので、区別しない
    private var isConfirmed: Bool {
        confirmation.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(String(localized: "削除")) == .orderedSame
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(exercise.name)
                        .font(.title2.bold())
                    Text(warning)
                        .font(.subheadline)
                        .foregroundStyle(.red)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.red.opacity(0.08), in: .rect(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.red.opacity(0.4)))
                    Text("記録を残したまま一覧から外したいときは、削除ではなく「非表示」を使ってください。")
                        .font(.subheadline)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("確認のため「削除」と入力してください")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        TextField("", text: $confirmation)
                            .textFieldStyle(.roundedBorder)
                            .autocorrectionDisabled()
                            .cursorHiddenInUITests()
                    }
                    Button(role: .destructive, action: delete) {
                        Text("この種目を削除する")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .disabled(!isConfirmed)
                }
                .padding()
            }
            .themedList()
            .navigationTitle("種目を削除")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ThemedToolbarItems(placement: .cancellationAction) {
                    Button("キャンセル", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .task {
            guard let id = exercise.id else { return }
            recordCount = (try? await database.reader.read { db in
                try WorkoutRecord.filter(Column("exerciseId") == id).fetchCount(db)
            }) ?? 0
        }
    }

    /// 赤い枠の警告。記録がまだ無い種目に「0 回分が消えます」と出さないよう出し分ける
    private var warning: String {
        switch recordCount {
        case 0:
            String(localized: "この種目にはまだ記録がありません。\n削除した種目は元に戻せません。")
        case let count?:
            String(localized: "この種目の記録 \(count) 回分と、そのメモがすべて消えます。\n消した記録は元に戻せません。")
        case nil:
            String(localized: "この種目の記録と、そのメモがすべて消えます。\n消した記録は元に戻せません。")
        }
    }

    private func delete() {
        do {
            _ = try database.writer.write { db in try exercise.delete(db) }
            dismiss()
        } catch {
            print("種目を消せない: \(error)")
        }
    }
}
