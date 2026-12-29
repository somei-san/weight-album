import Foundation
import Testing
@testable import WeightAlbum

@MainActor
struct ProModelTests {
    /// 偽の App Store。買ってあるかと、購入・復元の結果をテストで決める
    private final class FakeStore: ProStore {
        struct Offline: LocalizedError {
            var errorDescription: String? { "通信できません" }
        }

        var owned = false
        var priceText: Result<String?, any Error> = .success("¥980")
        var purchaseResult: Result<ProPurchaseResult, any Error> = .success(.purchased)
        /// 復元で購入の履歴を取り直したときに起きること
        var onSync: @MainActor () throws -> Void = {}
        private(set) var syncCount = 0
        private let stream = AsyncStream<Void>.makeStream()

        func price() async throws -> String? { try priceText.get() }
        func isOwned() async -> Bool { owned }
        func purchase() async throws -> ProPurchaseResult { try purchaseResult.get() }
        func sync() async throws {
            syncCount += 1
            try onSync()
        }
        func changes() -> AsyncStream<Void> { stream.stream }

        /// アプリの外で購入が変わったことを知らせる
        func change(owned: Bool) {
            self.owned = owned
            stream.continuation.yield()
        }

        func finish() { stream.continuation.finish() }
    }

    private let store = FakeStore()
    private let model: ProModel

    init() {
        model = ProModel(store: store)
    }

    @Test func お店を渡さなければ_買わなくてもProを使える() {
        #expect(ProModel(store: nil).isPro)
        #expect(!model.isPro)
    }

    @Test func 買ってあれば_起動したときにProになる() async {
        store.owned = true
        store.finish()
        await model.observe()
        #expect(model.isPro)
    }

    @Test func 返金されるとProでなくなる() async {
        await model.purchase()
        #expect(model.isPro)

        store.change(owned: false)
        store.finish()
        await model.observe()
        #expect(!model.isPro)
    }

    @Test func 購入するとProになる() async {
        await model.loadPrice()
        #expect(model.price == "¥980")
        await model.purchase()
        #expect(model.isPro)
        #expect(model.notice == nil)
        #expect(!model.isBusy)
    }

    @Test func 購入をやめたときは何も伝えない() async {
        store.purchaseResult = .success(.cancelled)
        await model.purchase()
        #expect(!model.isPro)
        #expect(model.notice == nil)
    }

    @Test func 承認待ちの購入は_承認されるとProになり_知らせが消える() async {
        store.purchaseResult = .success(.pending)
        await model.purchase()
        #expect(!model.isPro)
        #expect(model.notice == .pending)

        store.change(owned: true)
        store.finish()
        await model.observe()
        #expect(model.isPro)
        #expect(model.notice == nil)
    }

    @Test func 購入に失敗したら理由を伝え_もう一度買える() async {
        store.purchaseResult = .failure(FakeStore.Offline())
        await model.purchase()
        #expect(!model.isPro)
        #expect(model.notice == .failed("通信できません"))

        store.purchaseResult = .success(.purchased)
        await model.purchase()
        #expect(model.isPro)
        #expect(model.notice == nil)
    }

    @Test func 復元すると_取り直した履歴の購入でProになる() async {
        store.onSync = { [store] in store.owned = true }
        await model.restore()
        #expect(model.isPro)
        #expect(model.notice == nil)
    }

    @Test func 端末の履歴に購入があれば_取り直さずに復元する() async {
        store.owned = true
        await model.restore()
        #expect(model.isPro)
        #expect(store.syncCount == 0)
    }

    @Test func 復元する購入が無ければ伝える() async {
        await model.restore()
        #expect(!model.isPro)
        #expect(model.notice == .nothingToRestore)
    }

    @Test func 復元のサインインをやめたときは何も伝えない() async {
        store.onSync = { throw CancellationError() }
        await model.restore()
        #expect(model.notice == nil)
        #expect(!model.isBusy)
    }

    @Test func 値段を読めなければ_読み込み直せる() async {
        store.priceText = .failure(FakeStore.Offline())
        await model.loadPrice()
        #expect(model.isPriceUnavailable)

        store.priceText = .success("¥980")
        await model.loadPrice()
        #expect(!model.isPriceUnavailable)
        #expect(model.price == "¥980")
    }

    @Test func お店に商品が無ければ_値段を読めなかったことにする() async {
        store.priceText = .success(nil)
        await model.loadPrice()
        #expect(model.isPriceUnavailable)
    }

    @Test func 無料で足せる種目は10まで_Proなら制限しない() {
        #expect(ProFeature.canAddExercise(count: 9, isPro: false))
        #expect(!ProFeature.canAddExercise(count: 10, isPro: false))
        // CSV の読み込みで超えていることもある
        #expect(!ProFeature.canAddExercise(count: 30, isPro: false))
        #expect(ProFeature.canAddExercise(count: 30, isPro: true))
    }
}
