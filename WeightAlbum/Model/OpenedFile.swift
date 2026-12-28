import Foundation
import Observation

/// ほかのアプリから「このアプリで開く」で渡されたファイル（#138）。
/// ホームが読み込みのシートを出す。ほかのシートが出ていると重ねて出せないので、
/// 渡されたら、シートを持つ画面がそれぞれ自分のシートを閉じる
@MainActor @Observable
final class OpenedFile {
    /// 渡されたファイル。ホームが読み込みのシートを出したら nil に戻す。同じファイルをもう一度開いたときも気づけるように
    var url: URL?
}
