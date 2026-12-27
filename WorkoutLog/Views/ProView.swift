import SwiftUI

/// Pro でできることと、購入・復元のボタン。買ってあれば、ボタンの代わりに使えることを出す
struct ProView: View {
    @Environment(ProModel.self) private var pro

    private static let features: [(name: String, detail: String)] = [
        (String(localized: "種目の数を無制限に"), String(localized: "無料では 10 種目まで")),
        (String(localized: "6 か月・1 年・全期間のグラフ"), String(localized: "長い目で見た伸びがわかる")),
        (String(localized: "移動平均と代表線"), String(localized: "調子の波をならして、伸びているかを見る")),
        (String(localized: "記録の共有"), String(localized: "AI に相談するときに便利")),
    ]

    var body: some View {
        Form {
            Group {
                Section("Pro でできること") {
                    ForEach(Self.features, id: \.name) { feature in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(feature.name)
                            Text(feature.detail)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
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
