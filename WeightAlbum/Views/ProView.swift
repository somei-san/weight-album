import SwiftUI

/// Pro でできることと、購入・復元のボタン。買ってあれば、ボタンの代わりに使えることを出す
struct ProView: View {
    @Environment(ProModel.self) private var pro

    /// 説明を出しているもの
    @State private var explained: ProFeature?

    var body: some View {
        Form {
            Group {
                Section("Pro でできること") {
                    ForEach(ProFeature.allCases) { feature in
                        Button { explained = feature } label: { row(feature) }
                            .accessibilityHint("説明を開く")
                    }
                }
                if pro.isPro {
                    Section {
                        Label("Pro を使えます", systemImage: "checkmark")
                    }
                } else {
                    purchase
                }
            }
            .themedFormRow()
        }
        .themedForm()
        .themedBackButton()
        .navigationTitle("WeightAlbum Pro")
        .navigationBarTitleDisplayMode(.inline)
        .task { await pro.loadPrice() }
        // 閉じてすぐ別の行を開くと、前の絵の「動き終わった」状態が残って動かないので、行ごとに作り直す
        .sheet(item: $explained) { ProFeatureView(feature: $0).id($0) }
    }

    private func row(_ feature: ProFeature) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(feature.name)
                    .foregroundStyle(Color.primary)
                Text(feature.benefit)
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color(.tertiaryLabel))
                .accessibilityHidden(true)
        }
        .contentShape(.rect)
    }

    @ViewBuilder private var purchase: some View {
        Section {
            if let price = pro.price {
                Button("\(price) で購入") {
                    Task { await pro.purchase() }
                }
                .disabled(pro.isBusy)
            } else if pro.isPriceUnavailable {
                Button("値段を読み込み直す") {
                    Task { await pro.loadPrice() }
                }
            } else {
                Text("値段を読み込んでいます")
                    .foregroundStyle(.secondary)
            }
            Button("購入を復元") {
                Task { await pro.restore() }
            }
            .disabled(pro.isBusy)
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                if let message {
                    Text(message)
                        // .primary だと、説明文と同じ灰色（footer の色）になる
                        .foregroundStyle(Color.primary)
                }
                Text("買い切りです。一度買えば、ずっと使えます。機種を変えたときは、同じ Apple Account で「購入を復元」を押すと、また使えます。")
            }
        }
    }

    private var message: String? {
        switch pro.notice {
        case .pending: String(localized: "承認を待っています。承認されると、Pro を使えるようになります。")
        case .nothingToRestore: String(localized: "この Apple Account では、Pro の購入が見つかりませんでした。")
        case .failed(let reason): String(localized: "できませんでした: \(reason)")
        case nil: pro.isPriceUnavailable ? String(localized: "App Store から値段を読み込めませんでした。") : nil
        }
    }
}
