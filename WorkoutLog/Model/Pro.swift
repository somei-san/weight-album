import Foundation
import Observation

/// Pro を買えるお店。アプリでは App Store（AppStoreProStore）、テストでは偽のお店を使う
@MainActor
protocol ProStore {
    /// 画面に出す値段（「¥980」）。お店に商品が無ければ nil
    func price() async throws -> String?
    /// Pro を買ってあるか。返金された購入は数えない
    func isOwned() async -> Bool
    func purchase() async throws -> ProPurchaseResult
    /// 購入の履歴を App Store から取り直す。サインインを求める画面が出ることがある
    func sync() async throws
    /// 購入が変わるたびに届く知らせ。ほかの端末での購入、保護者の承認、返金など、アプリの外で起きたことも届く
    func changes() -> AsyncStream<Void>
}

enum ProPurchaseResult: Sendable {
    case purchased
    /// 保護者の承認などを待っている。承認されると changes に届く
    case pending
    case cancelled
}

/// Pro（買い切り）を使えるかと、購入・復元の状態。アプリに 1 つだけ作り、環境値で画面に渡す
@MainActor @Observable
final class ProModel {
    enum Notice: Equatable {
        case pending
        case nothingToRestore
        case failed(String)
    }

    /// Pro の機能を使えるか
    private(set) var isPro: Bool
    /// 値段。読めるまでと、読めなかったときは nil
    private(set) var price: String?
    /// 値段を読めなかったか
    private(set) var isPriceUnavailable = false
    /// 購入か復元の途中か。途中は、どちらのボタンも押せなくする
    private(set) var isBusy = false
    /// 購入か復元の結果のうち、画面で伝えること
    private(set) var notice: Notice?

    /// nil なら、買わなくても Pro を使える
    private let store: (any ProStore)?

    init(store: (any ProStore)?) {
        self.store = store
        isPro = store == nil
    }

    /// 買ってあるかを確かめ、その後も購入が変わるたびに確かめ直す。アプリが動いている間、回し続ける
    func observe() async {
        guard let store else { return }
        // 確かめている間に届いた変化を逃さないよう、先に受け取り始める
        let changes = store.changes()
        await refresh()
        for await _ in changes {
            await refresh()
        }
    }

    func loadPrice() async {
        guard let store, !isPro, price == nil else { return }
        isPriceUnavailable = false
        do {
            price = try await store.price()
        } catch {
            // 画面を閉じて読み込みが取り消されたときは、読めなかったことにしない
            if Task.isCancelled { return }
            print("Pro の値段を読めない: \(error)")
        }
        isPriceUnavailable = price == nil
    }

    func purchase() async {
        await run { store in
            switch try await store.purchase() {
            case .purchased: self.isPro = true
            case .pending: self.notice = .pending
            case .cancelled: break
            }
        }
    }

    func restore() async {
        await run { store in
            // 買ってあることが端末の中の履歴で分かれば、サインインを求めずに済ませる
            await self.refresh()
            if self.isPro { return }
            try await store.sync()
            await self.refresh()
            if !self.isPro { self.notice = .nothingToRestore }
        }
    }

    private func refresh() async {
        guard let store else { return }
        isPro = await store.isOwned()
        // 承認を待っている間に買えたら、待っているという知らせを消す
        if isPro { notice = nil }
    }

    private func run(_ action: @MainActor (any ProStore) async throws -> Void) async {
        guard let store, !isBusy else { return }
        isBusy = true
        notice = nil
        defer { isBusy = false }
        do {
            try await action(store)
        } catch is CancellationError {
            // サインインの画面を閉じたときなど。自分でやめたので、何も伝えない
        } catch {
            notice = .failed(error.localizedDescription)
        }
    }
}
