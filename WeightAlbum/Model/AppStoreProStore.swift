import Foundation
import StoreKit
import UIKit

/// App Store で Pro を買う。Xcode からシミュレーターで動かすと、App Store の代わりに
/// StoreKit/WeightAlbum.storekit の商品が出て、お金を払わずに購入を試せる
@MainActor
final class AppStoreProStore: ProStore {
    /// App Store Connect に登録する商品の ID。登録した後は変えられない
    private static let productID = "weightalbum.pro"

    enum Failure: LocalizedError {
        case productUnavailable

        var errorDescription: String? { String(localized: "App Store に商品が見つかりません") }
    }

    private var product: Product?

    func price() async throws -> String? {
        try await loadProduct()?.displayPrice
    }

    func isOwned() async -> Bool {
        // currentEntitlements には、返金された購入は入らない。通信できないときも、端末に残っている履歴から出る
        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let transaction) = result, transaction.productID == Self.productID { return true }
        }
        return false
    }

    func purchase() async throws -> ProPurchaseResult {
        guard let product = try await loadProduct() else { throw Failure.productUnavailable }
        // iOS 27 では、確認の画面を出す場所を渡さないと、購入がいつまでも終わらない（flutter/flutter#194373）
        let scenes = UIApplication.shared.connectedScenes
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        let purchased = if let scene { try await product.purchase(confirmIn: scene) } else { try await product.purchase() }
        switch purchased {
        case .success(let result):
            // 署名を確かめられない購入は、買ったことにしない
            let transaction = try result.payloadValue
            await transaction.finish()
            return .purchased
        case .pending:
            return .pending
        case .userCancelled:
            return .cancelled
        @unknown default:
            return .cancelled
        }
    }

    func sync() async throws {
        do {
            try await AppStore.sync()
        } catch StoreKitError.userCancelled {
            throw CancellationError()
        }
    }

    func changes() -> AsyncStream<Void> {
        AsyncStream { continuation in
            let task = Task {
                for await result in StoreKit.Transaction.updates {
                    // 終わらせないと、起動するたびに同じ購入が届く
                    if case .verified(let transaction) = result { await transaction.finish() }
                    continuation.yield()
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func loadProduct() async throws -> Product? {
        if product == nil {
            product = try await Product.products(for: [Self.productID]).first
        }
        return product
    }
}
