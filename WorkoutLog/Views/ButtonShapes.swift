import SwiftUI

/// iPhone の「ボタンの形」（アクセシビリティ）がオンのとき、OS は文字だけのボタンに下線を引く。
/// このアプリの文字のボタンは、どれもツールバーの丸いガラスの枠の中にあり、枠で押せる範囲が分かる。
/// 下線は見た目がうるさいだけなので、自前のスタイルで描いて引かせない
struct QuietTextButtonStyle: ButtonStyle {
    /// アクセントの色で出すか。出さないときは本文と同じ色にする（ツールバーの文字のボタンの普段の色）
    var tinted: Bool
    /// 太くするか。ツールバーの確定のボタン（「完了」「閉じる」など）は、OS が普段から太くしているのでそろえる
    var emphasized: Bool
    @Environment(\.isEnabled) private var isEnabled

    /// 押せないときは、普段のボタンと同じく、アクセントの色ではなく薄い灰色にする
    private var foreground: AnyShapeStyle {
        if !isEnabled { return AnyShapeStyle(.tertiary) }
        return tinted ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary)
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            // 自前のスタイルにすると、ツールバーが文字の幅をつかめずに丸い枠に押し込み、
            // 実機で「キャンセル」が「キ…」と切れた。文字の幅のまま出させる
            .fixedSize()
            .fontWeight(emphasized ? .semibold : nil)
            .foregroundStyle(foreground)
            // 押している間は、普段のボタンと同じく薄くする
            .opacity(configuration.isPressed ? 0.4 : 1)
            .contentShape(.rect)
    }
}

private struct NoButtonShapeUnderline: ViewModifier {
    var tinted: Bool
    var emphasized: Bool
    @Environment(\.accessibilityShowButtonShapes) private var showsButtonShapes

    func body(content: Content) -> some View {
        // 「ボタンの形」がオフのときは、今までどおり OS のスタイルのまま出す
        if showsButtonShapes {
            content.buttonStyle(QuietTextButtonStyle(tinted: tinted, emphasized: emphasized))
        } else {
            content
        }
    }
}

extension View {
    /// 「ボタンの形」がオンでも、文字のボタンに下線を引かせない
    func noButtonShapeUnderline(tinted: Bool = false, emphasized: Bool = false) -> some View {
        modifier(NoButtonShapeUnderline(tinted: tinted, emphasized: emphasized))
    }
}

/// シートの右上の「保存して閉じる」ボタン。左上の×（保存せずに閉じる）と見た目で分けるため、✓をアクセントの色で描く。
/// 丸は×や「‹」と同じツールバーのガラスの丸のまま。以前は丸い縁もアクセントの色で描いていたが、
/// 太い✓と緑の縁が圧迫感を与えたので、色は✓だけにした（#154）
/// 名前（読み上げと UI テストで使う）は「追加」「完了」など、今までの文字のまま渡す。
/// 記録の画面では、左上の「‹」の代わりに置く（入れたセットはその場で保存しているので、戻るのも「保存して戻る」になる）
struct ConfirmToolbarItem: ToolbarContent {
    let title: LocalizedStringKey
    var isDisabled = false
    var placement: ToolbarItemPlacement = .confirmationAction
    /// UI テストで探す名前。記録の画面では、ほかの画面の「‹」と同じ「BackButton」にして、戻る手順をそろえる
    var identifier = ""
    let action: () -> Void

    init(_ title: LocalizedStringKey, isDisabled: Bool = false, placement: ToolbarItemPlacement = .confirmationAction,
         identifier: String = "", action: @escaping () -> Void) {
        self.title = title
        self.isDisabled = isDisabled
        self.placement = placement
        self.identifier = identifier
        self.action = action
    }

    var body: some ToolbarContent {
        if #available(iOS 26.0, *) {
            // ツールバーに任せると、確定の位置の✓は緑のベタ塗りになり、ほかの位置では✓の色が付かない。
            // そこで枠は消して、自前のガラスの丸に緑の✓を置く
            ToolbarItem(placement: placement) {
                Button(title, systemImage: "checkmark", action: action)
                    .buttonStyle(ConfirmCircleButtonStyle())
                    .disabled(isDisabled)
                    .accessibilityIdentifier(identifier)
            }
            .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: placement) {
                Button(title, action: action)
                    .noButtonShapeUnderline(emphasized: true)
                    .disabled(isDisabled)
                    .accessibilityIdentifier(identifier)
            }
        }
    }
}

/// ガラスの丸に、アクセントの色の✓。縁は付けず、✓の太さも「‹」「×」に近づける（#154）。押せないときは✓を薄い灰色にする
@available(iOS 26.0, *)
private struct ConfirmCircleButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.theme) private var theme

    @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        if theme.isJacket {
            JacketConfirmLabel(configuration: configuration)
        } else {
            circle(configuration)
        }
    }

    private func circle(_ configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(isEnabled ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
            .frame(width: 44, height: 44)
            .glassEffect(.regular.interactive(), in: .circle)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(.circle)
    }
}

/// 左端からなぞって戻る前に、確かめることがあるときの処理。入れてある間は、なぞっても戻らずにこれを呼ぶ
@MainActor
enum BackSwipe {
    static var intercept: (() -> Void)?
}

/// 「‹」を消して自前のボタンを左上に置くと、OS は画面の左端から右へなぞって戻る動きを止める。
/// 記録の画面の左上を「✓」にしても、なぞって戻れるように、戻れる画面があるときはいつでも動かす
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer == interactivePopGestureRecognizer else { return true }
        guard viewControllers.count > 1 else { return false }
        if let intercept = BackSwipe.intercept {
            intercept()
            return false
        }
        return true
    }
}
