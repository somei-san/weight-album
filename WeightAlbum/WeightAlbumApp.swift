import SwiftUI

@main
struct WeightAlbumApp: App {
    @State private var openedFile = OpenedFile()
    @State private var pro = ProModel(store: WeightAlbumApp.proStore)

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environment(openedFile)
                .environment(pro)
                .task { await pro.observe() }
                // ファイルアプリ・Dropbox・メールなどで CSV を「このアプリで開く」と、ここに渡される
                .onOpenURL { url in
                    if url.isFileURL { openedFile.url = url }
                }
                // App に置いた @AppStorage では、ダークの後に別の外観を選んでも画面がダークのまま変わらなかったので、ビューの中で読む
                .modifier(AppearanceModifier())
                .defaultAppStorage(Self.appStorage)
        }
    }

    // UI テストは、起動のたびに空の設定から始める。UI テストの各回を同じ条件で始めるためと、
    // 実際の設定が入ったシミュレーターで回しても設定を書き換えないため
    private static let appStorage: UserDefaults = {
        var defaults = UserDefaults.standard
        if ProcessInfo.processInfo.arguments.contains("-uiTesting") {
            let suiteName = "uiTesting"
            defaults.removePersistentDomain(forName: suiteName)
            defaults = UserDefaults(suiteName: suiteName)!
        }
        WeightUnit.saveInitial(in: defaults)
        return defaults
    }()

    /// Pro を買うお店。nil なら、買わなくても Pro を使える。
    /// App Store に出すのは Release のビルドで、Mac から自分の iPhone に入れるのは Debug のビルドなので、
    /// 実機の Debug では Pro をいつも使えるようにする（#155）。
    /// シミュレーターの Debug では、購入と復元を試せるように、買うまで Pro にしない
    private static var proStore: (any ProStore)? {
        #if DEBUG && !targetEnvironment(simulator)
        return nil
        #elseif DEBUG
        if ProcessInfo.processInfo.arguments.contains("-uiTesting") { return UITestingProStore() }
        return AppStoreProStore()
        #else
        return AppStoreProStore()
        #endif
    }
}

#if DEBUG
/// UI テスト用の偽のお店。App Store につながず、購入はいつも成功する。買ったことは、アプリを終えると消える
private final class UITestingProStore: ProStore {
    private var owned = false

    func price() async throws -> String? { "¥980" }
    func isOwned() async -> Bool { owned }
    func purchase() async throws -> ProPurchaseResult {
        owned = true
        return .purchased
    }
    func sync() async throws {}
    func changes() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
}
#endif

/// 設定の外観を、ウィンドウに当てる
private struct AppearanceModifier: ViewModifier {
    @AppStorage(SettingsKey.appearance) private var appearance = Appearance.initial

    func body(content: Content) -> some View {
        content
            .environment(\.theme, appearance.theme)
            // nil なら、アクセントの色のまま
            .tint(appearance.theme.tint)
            // preferredColorScheme は、nil に戻しても前の外観のまま残るので、ウィンドウの外観を直接変える
            .onChange(of: style, initial: true) { _, style in
                for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                    for window in scene.windows {
                        window.overrideUserInterfaceStyle = style
                    }
                }
            }
            .onChange(of: appearance, initial: true) { _, appearance in changeAppIcon(to: appearance.appIconName) }
    }

    /// ホーム画面のアイコンを、外観に合わせて変える。変えるたびに OS が知らせを出すので、今と同じなら何もしない
    private func changeAppIcon(to name: String?) {
        let app = UIApplication.shared
        guard !Self.isUITesting, app.supportsAlternateIcons, app.alternateIconName != name else { return }
        Task {
            do {
                try await app.setAlternateIconName(name)
            } catch {
                print("アプリのアイコンを変えられない: \(error)")
            }
        }
    }

    private var style: UIUserInterfaceStyle {
        // UI テストは、起動引数「-uiTestingDark YES」でダーク、無ければライトの外観にする。
        // シミュレーターの外観の設定は、変えてもアプリに届かないことがあるため。
        // ライトも決めておくのは、撮る画面を外観の初期値に左右させないため
        if appearance.theme.isCustom { return .light }
        if Self.isUITesting { return Self.isUITestingDark ? .dark : .light }
        switch appearance {
        case .system: return .unspecified
        case .light, .gentlyWeeps, .whiteAlbum: return .light
        case .dark: return .dark
        }
    }

    private static let isUITesting = ProcessInfo.processInfo.arguments.contains("-uiTesting")
    private static let isUITestingDark = UserDefaults.standard.bool(forKey: "uiTestingDark")
}
