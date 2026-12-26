import Foundation

/// アプリの画面を出している言語。端末の設定（アプリごとの言語も含む）で決まり、アプリの中では変えない。
/// 日本語でなければ英語で出す。画面の文字は Localizable.xcstrings に、日本語をキーにして持つ
enum AppLanguage: CaseIterable, Sendable {
    case japanese, english

    static let current: AppLanguage = Bundle.main.preferredLocalizations.first?.hasPrefix("ja") == true ? .japanese : .english

    /// 日付などを出すときのロケール。英語では、日と月の順や 12・24 時間制を端末の地域に合わせる
    var locale: Locale {
        switch self {
        case .japanese: Locale(identifier: "ja_JP")
        case .english: .current
        }
    }
}
