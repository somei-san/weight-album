import SwiftUI

@main
struct WorkoutLogApp: App {
    @State private var openedFile = OpenedFile()

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environment(openedFile)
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
        guard ProcessInfo.processInfo.arguments.contains("-uiTesting") else { return .standard }
        let suiteName = "uiTesting"
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
        return UserDefaults(suiteName: suiteName)!
    }()
}

/// 設定の外観を、ウィンドウに当てる
private struct AppearanceModifier: ViewModifier {
    @AppStorage(SettingsKey.appearance) private var appearance = Appearance.initial

    func body(content: Content) -> some View {
        content
            .environment(\.theme, appearance.theme)
            // nil なら、アクセントの色のまま
            .tint(appearance.theme.isJacket ? appearance.theme.accent : nil)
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
        if appearance == .whiteAlbum { return .light }
        if Self.isUITesting { return Self.isUITestingDark ? .dark : .light }
        switch appearance {
        case .system: return .unspecified
        case .light, .whiteAlbum: return .light
        case .dark: return .dark
        }
    }

    private static let isUITesting = ProcessInfo.processInfo.arguments.contains("-uiTesting")
    private static let isUITestingDark = UserDefaults.standard.bool(forKey: "uiTestingDark")
}
