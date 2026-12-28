import UIKit

/// 作り終えたファイルを、共有シートで渡す。
/// ShareLink の Transferable で共有先を選んでからファイルを作ると、Claude のアプリが
/// 「共有された内容を読み込めませんでした」になった（#131）。ファイルアプリから共有するときと同じく、
/// 先にファイルを書いてから、その URL を UIActivityViewController に渡す
@MainActor
enum FileShare {
    static func present(_ url: URL) {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }),
            var top = scene.keyWindow?.rootViewController
        else { return }
        // 設定のシートの上からも開けるように、いちばん上の画面から出す
        while let presented = top.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.popoverPresentationController?.sourceView = top.view
        top.present(controller, animated: true)
    }
}
