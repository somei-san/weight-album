import SnapshotTesting
import XCTest

/// 各画面の見た目を、基準の画像（WeightAlbumUITests/__Snapshots__）と比べる。このクラスはライト・標準の文字サイズで撮り、
/// ダークと大きい文字サイズは、このクラスを継承したクラスで撮る。撮るシミュレーターは scripts/vrt-simulator.sh で用意する
@MainActor
class SnapshotTests: XCTestCase {
    class var isDark: Bool { false }
    class var isLargeText: Bool { false }
    /// 全部の画面を撮るか。UI テストの時間を減らすため、全部の画面を撮るのはライト・標準とダーク・XXXL にとどめる。
    /// ダーク・XXXL は、ダークの色と XXXL の文字の大きさの両方を写す。ダーク・標準とライト・XXXL では、
    /// 部品が多くて崩れやすいホームと記録の画面だけを撮る
    // setUpWithError は main actor の外で呼ばれるので、そこから読めるよう nonisolated にする
    nonisolated class var coversAllScreens: Bool { true }

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
        // name は「-[WeightAlbumUITests.DarkSnapshotTests testHome]」の形
        let screensForAllConditions = ["testHome", "testRecord"]
        if !Self.coversAllScreens, !screensForAllConditions.contains(where: { name.hasSuffix(" \($0)]") }) {
            throw XCTSkip("この条件では、ホームと記録の画面だけを撮る")
        }
    }

    /// 空のデータベースと空の設定で、撮る条件をそろえて起動する。arguments は、設定の値を起動引数で渡すときに使う。
    /// exercises の種目は、起動したときから入れておく
    private func launch(_ arguments: [String] = [], exercises: [(name: String, part: String)] = [], isEnglish: Bool = false,
                        textSize: String? = nil) {
        let textSize = textSize ?? (Self.isLargeText ? "UICTContentSizeCategoryXXXL" : nil)
        app.launchArguments = arguments + XCUIApplication.exerciseArguments(exercises) + [
            "-uiTesting",
            // 日付のシートのカレンダーは本当の今日に印を付けるので、テストを回す月と重ならない月の日にする
            "-uiTestingNow", "2026-01-15T01:00:00Z",
            "-AppleLanguages", isEnglish ? "(en)" : "(ja)",
            "-AppleLocale", isEnglish ? "en_US" : "ja_JP",
            "-uiTestingDark", Self.isDark ? "YES" : "NO",
        ] + (textSize.map { ["-UIPreferredContentSizeCategoryName", $0] } ?? [])
        // 手元と CI でタイムゾーンが違っても、同じ日付と時刻を出す
        app.launchEnvironment["TZ"] = "Asia/Tokyo"
        app.launchQuietly()
    }

    /// 今の画面を撮って、基準の画像と比べる。画像の名前の先頭に、撮った条件を付ける
    private func snapshot(_ name: String, file: StaticString = #filePath, testName: String = #function, line: UInt = #line) {
        // 画面の切り替えやキーパッドが出るアニメーションの途中で撮らないよう、画面が変わらなくなるまで待つ。
        // 変わり続ける画面でも先へ進めるよう、待つ回数に上限を置く
        var screen = XCUIScreen.main.screenshot().pngRepresentation
        for _ in 0..<10 {
            usleep(500_000)
            let next = XCUIScreen.main.screenshot().pngRepresentation
            if next == screen { break }
            screen = next
        }
        let condition = "\(Self.isDark ? "dark" : "light")-\(Self.isLargeText ? "large" : "standard")"
        // 打った数字の色のような小さな部品の色の変化も落とす。キーパッドのガラス越しにぼかして見える部分は、
        // 起動によって 100 画素あまりの色がわずかに変わるので、違う画素が 0.01% 未満なら通す
        let strategy = Snapshotting<UIImage, UIImage>.image(precision: 0.9999, perceptualPrecision: 0.98)
        // キーパッドの部分が一時的に違って写ることがある。一致しなければ 10 回まで撮り直し、どれも一致しないときだけ落とす
        for _ in 0..<10 {
            let failure = verifySnapshot(
                of: hidingStatusBar(screen), as: strategy, named: "\(condition)-\(name)", record: .never,
                file: file, testName: testName, line: line
            )
            if failure == nil { return }
            usleep(500_000)
            screen = XCUIScreen.main.screenshot().pngRepresentation
        }
        assertSnapshot(
            of: hidingStatusBar(screen), as: strategy, named: "\(condition)-\(name)",
            file: file, testName: testName, line: line
        )
    }

    /// 画面の画像のステータスバーの部分を塗りつぶして返す。
    /// ステータスバーの時刻は、表示を固定しても、手元と CI で画素が違うため
    private func hidingStatusBar(_ png: Data) -> UIImage {
        let image = UIImage(data: png)!
        let pointsToPixels = image.size.width / UIScreen.main.bounds.width
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        return UIGraphicsImageRenderer(size: image.size, format: format).image { context in
            image.draw(at: .zero)
            UIColor.gray.setFill()
            // 時刻と電池の下の端までにとどめる。これより下には、記録の画面のタイトルがかかる
            context.fill(CGRect(x: 0, y: 0, width: image.size.width, height: 44 * pointsToPixels))
        }
    }

    private func button(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
    }

    /// 設定の下のほうの行を押す。画面の下の外にあると押せないことがあるので、行の全体が画面に入るまで送る。
    /// 上の端だけが入った行も isHittable は true になるが、押す位置の中央は画面の外なので、枠も見る。
    /// 送る回数に上限を置くのは、送っても押せる位置に来ないときに、送り続けずに押して落とすため。
    /// Mac の負荷が高いと 1 回の送りで少ししか動かないことがあるので、上限は多めにする
    private func scrollAndTap(_ row: XCUIElement) {
        for _ in 0..<12 {
            if row.isHittable && app.frame.contains(row.frame) { break }
            app.swipeUp()
        }
        // CI では、移った先の画面の行が押された色のまま写ることがあった。送った勢いで一覧が動いている間に
        // 押したためとみて、行の位置が止まるまで待ってから押す
        var frame = row.frame
        for _ in 0..<10 {
            usleep(300_000)
            if row.frame == frame { break }
            frame = row.frame
        }
        row.tap()
    }

    private func back() {
        app.buttons["BackButton"].firstMatch.tap()
    }

    /// 1 つずつ打ち、キーパッドが出た状態で終える。キーパッドが出なければ false を返す。
    /// 数字以外の文字を打つと、欄からフォーカスが外れてキーパッドが閉じることがあるため、閉じていれば欄を押し直す
    private func typeEach(_ texts: [String], into field: XCUIElement) -> Bool {
        for (i, text) in texts.enumerated() {
            // 2 つ目からは、キーパッドが出ていれば押し直さずに打つ
            if i > 0, app.keyboards.firstMatch.exists {
                field.typeText(text)
                continue
            }
            tapEnd(of: field)
            guard app.keyboards.firstMatch.waitToAppear(timeout: 5) else { return false }
            field.typeText(text)
        }
        // waitToAppear にせず、waitForExistence が最初に確かめるまでの 1 秒をおく。閉じる途中のキーパッドを、出ているものとして扱わないため
        if app.keyboards.firstMatch.waitForExistence(timeout: 2) { return true }
        tapEnd(of: field)
        return app.keyboards.firstMatch.waitToAppear(timeout: 5)
    }

    /// 欄の右端を押す。数字の欄は右に寄せて出すので、真ん中を押すと、打った数字の前にカーソルが置かれる
    private func tapEnd(of field: XCUIElement) {
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
    }

    func testHome() throws {
        launch()
        snapshot("1-empty")

        app.addExercise("ベンチプレス", part: "胸")
        app.addExercise("スクワット", part: "足")
        snapshot("2-exercises")

        app.card("ベンチプレス").tap()
        app.buttons["新しい記録"].tap()
        try app.addSet(weight: "100", reps: "5")
        // 戻る途中でもう一度戻ると、ホームの上のボタンがぼやけたままになることがある。種目の履歴が出てから戻る。
        // 「新しい記録」は戻る途中にも画面にあるので、waitToAppear にせず、waitForExistence が最初に確かめるまでの 1 秒をおく
        back()
        guard app.buttons["新しい記録"].waitForExistence(timeout: 5) else { return XCTFail("種目の履歴に戻らない") }
        back()
        guard app.buttons["部位"].waitToAppear(timeout: 5) else { return XCTFail("ホームに戻らない") }
        snapshot("3-recorded")
    }

    func testHomeByPart() {
        // 「部位」を押して切り替えると、切り替えの文字と枠の描き方が起動のたびに少し変わり、
        // 基準の画像と一致しないことがある。押さずに、部位の見方を保存した設定として渡して起動する
        launch(["-home.mode", "part"], exercises: [("ベンチプレス", "chest"), ("スクワット", "leg")])
        XCTAssertTrue(app.staticTexts["胸"].waitToAppear(timeout: 5), "部位ごとの見方で開かない")
        snapshot("1-by-part")
        app.terminate()

        // 種目が無いときの文が、細く折り返さずに出る
        launch(["-home.mode", "part"])
        XCTAssertTrue(app.staticTexts["種目がありません"].waitToAppear(timeout: 5), "種目が無いときの文が出ない")
        snapshot("2-empty")
    }

    /// 種目一覧の表示のうち、カードの大と小とリスト。表示は保存した設定として起動引数で渡す（カードの中は testHome で撮る）
    func testHomeCardSizes() {
        let exercises = [("ブルガリアンスクワット", "leg"), ("ベンチプレス", "chest"), ("懸垂", "back"),
                         ("サイドレイズ", "shoulder"), ("アームカール", "arm")]
        // 起動の引数には、設定に保存する値（CardSize の rawValue）を渡す。「カード 小」は初期値なので testHome で撮っている
        let sizes = [("extraLarge", "1-large"), ("large", "2-medium"), ("small", "3-extra-small"), ("list", "4-list")]
        for (size, name) in sizes {
            launch(["-home.cardSize", size], exercises: exercises)
            XCTAssertTrue(app.card("ベンチプレス").waitToAppear(timeout: 5), "種目のカードが出ない: \(size)")
            snapshot(name)
            app.terminate()
        }
    }

    /// 種目を足す画面と設定の画面を、1 回の起動で続けて撮る。種目を足す画面はキャンセルで閉じ、データベースを空のまま設定に移る。
    /// 画面を順に進めるので、途中で XCTFail で返るか throw すると、後の画面は撮らない
    func testExerciseFormAndSettings() {
        launch()
        app.buttons["種目を追加"].tap()
        XCTAssertTrue(app.buttons["追加"].waitToAppear(timeout: 5))
        snapshot("1-exercise-form-empty")

        let name = app.textFields["例: ベンチプレス"]
        app.type("ベンチプレス", into: name)
        // 打った直後は、欄の値に一部の文字しか入っていないことがある。
        // CI では値を 1 回確かめるのに数秒かかることがあるので、何回か確かめ直せる上限にする
        let filled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "ベンチプレス"), object: name)
        // XCTWaiter は最初に確かめるまでに 1 秒かかるので、先に一度確かめる
        guard name.value as? String == "ベンチプレス" || XCTWaiter.wait(for: [filled], timeout: 15) == .completed else {
            return XCTFail("名前の欄に入力できない: \(String(describing: name.value))")
        }
        button("胸").tap()
        snapshot("2-exercise-form-filled")

        button("キャンセル").tap()
        guard app.buttons["追加"].waitToDisappear(timeout: 5) else { return XCTFail("キャンセルで種目を足す画面が閉じない") }
        button("設定").tap()
        XCTAssertTrue(app.buttons["閉じる"].waitToAppear(timeout: 5), "設定のシートが出ない")
        snapshot("3-settings")

        scrollAndTap(button("データを読み込む"))
        XCTAssertTrue(app.navigationBars["CSV の読み込み"].waitToAppear(timeout: 5), "CSV の読み込みの画面に移らない")
        snapshot("4-csv-import")

        // 一番下まで送る。文字が大きいと画面が長いので、下に着いた後も余分に送る
        for _ in 0..<6 { app.swipeUp() }
        XCTAssertTrue(app.buttons["ファイルを選んで読み込む"].isHittable, "CSV の読み込みの画面の下まで送れない")
        snapshot("5-csv-import-bottom")
    }

    func testRecord() throws {
        // 種目は画面の操作で足す。起動引数で入れると、文字のキーボードを一度も出さずにキーパッドを開くことになり、
        // キーパッドの数字の書体が基準の画像と違って写った
        launch()
        app.addExercise("ベンチプレス", part: "胸")
        app.card("ベンチプレス").tap()
        app.buttons["新しい記録"].tap()
        XCTAssertTrue(app.buttons["セットを追加"].waitToAppear(timeout: 5))
        snapshot("1-new")

        // 新しい記録は、予定の行を 1 行並べて開く。その行の重さの欄を押す
        let fields = app.textFields.matching(identifier: "重さと回数")
        XCTAssertTrue(fields.element(boundBy: 1).waitToAppear(timeout: 5))
        let weight = fields.element(boundBy: 0), reps = fields.element(boundBy: 1)
        weight.tap()
        // 押した行の重さの欄に、カーソルが移ってキーパッドが出る
        guard app.keyboards.firstMatch.waitToAppear(timeout: 10) else { return XCTFail("キーパッドが出ない") }
        snapshot("2-keypad")

        // 数字以外の文字も打つ
        guard typeEach(["1", "a", "02.5"], into: weight) else { return XCTFail("キーパッドが出ない") }
        guard weight.value as? String == "102.5" else { return XCTFail("重さの欄が 102.5 にならない: \(String(describing: weight.value))") }
        snapshot("3-typing-weight")

        guard typeEach(["5", "x"], into: reps) else { return XCTFail("キーパッドが出ない") }
        guard reps.value as? String == "5" else { return XCTFail("回数の欄が 5 にならない: \(String(describing: reps.value))") }
        snapshot("4-typing-reps")

        try app.closeKeyboard()
        snapshot("6-one-set")

        // 2 行目の重さの欄では、写すボタンに 1 行目の重さが出る
        app.buttons["セットを追加"].tap()
        let copy = button("前回と同じ")
        guard copy.waitToAppear(timeout: 10), copy.label.contains("102.5") else { return XCTFail("2 行目で写すボタンに「102.5」が出ない") }
        snapshot("7-copy-above")

        try app.closeKeyboard()
        app.buttons["同じセットを追加"].tap()
        // 「セットを追加」で 2 行目の空の行はもうあるので、行の数ではなく、2 行目に 1 行目の値が入ったかで確かめる
        let copied = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "102.5"), object: fields.element(boundBy: 2))
        guard XCTWaiter().wait(for: [copied], timeout: 5) == .completed else { return XCTFail("「同じセットを追加」で 2 行目に 1 行目の値が入らない") }
        snapshot("8-two-sets")
    }

    /// アクセシビリティの文字の大きさで、重さと回数が省かれずに出るか。中くらいの「L」と、いちばん大きい「XXXL」で撮る。
    /// 文字の大きさはこのテストで決めるので、ライト・標準でだけ撮る
    func testRecordAccessibilityText() throws {
        guard !Self.isLargeText else { throw XCTSkip("ライト・標準でだけ撮る") }
        for (size, name) in [("AccessibilityL", "1-large"), ("AccessibilityXXXL", "2-largest")] {
            launch(exercises: [("ベンチプレス", "chest")], textSize: "UICTContentSizeCategory\(size)")
            app.card("ベンチプレス").tap()
            app.buttons["新しい記録"].tap()
            XCTAssertTrue(app.buttons["セットを追加"].waitToAppear(timeout: 5))
            // 欄が出る前に addSet を呼ぶと、空の行があるのに気付かず、もう 1 行足してしまう
            XCTAssertTrue(app.textFields["重さと回数"].firstMatch.waitToAppear(timeout: 5))
            try app.addSet(weight: "102.5", reps: "10")
            snapshot(name)
            app.terminate()
        }
    }

    /// 重さか回数の片方だけを打って閉じようとしたときの知らせ
    func testUnsavedSet() throws {
        launch(exercises: [("懸垂", "back")])
        app.card("懸垂").tap()
        app.buttons["新しい記録"].tap()
        let fields = app.textFields.matching(identifier: "重さと回数")
        guard fields.element(boundBy: 1).waitToAppear(timeout: 5) else { return XCTFail("新しい記録が開かない") }
        app.type("8", into: fields.element(boundBy: 1))
        try app.closeKeyboard()
        back()
        let noWeight = app.alerts["重さが空のセットがあります"]
        guard noWeight.waitToAppear(timeout: 5) else { return XCTFail("重さが空でも知らせない") }
        snapshot("1-no-weight")

        noWeight.buttons["保存せずに閉じる"].tap()
        guard app.buttons["新しい記録"].waitForExistence(timeout: 5) else { return XCTFail("種目の履歴に戻らない") }
        app.buttons["新しい記録"].tap()
        guard fields.element(boundBy: 1).waitToAppear(timeout: 5) else { return XCTFail("新しい記録が開かない") }
        app.type("20", into: fields.element(boundBy: 0))
        try app.closeKeyboard()
        back()
        guard app.alerts["回数が空のセットがあります"].waitToAppear(timeout: 5) else { return XCTFail("回数が空でも知らせない") }
        snapshot("2-no-reps")
    }

    /// 規定の桁数で次の欄へ移る種目の、打っている途中の桁ごとの下線（#159）
    func testRecordFixedDigits() {
        launch(exercises: [("ベンチプレス", "chest:fixedDigits")])
        // testRecord と同じく、キーパッドを開く前に文字のキーボードを一度出して、キーパッドの数字の書体をそろえる
        app.addExercise("懸垂", part: "背中")
        app.card("ベンチプレス").tap()
        app.buttons["新しい記録"].tap()
        let fields = app.textFields.matching(identifier: "重さと回数")
        XCTAssertTrue(fields.element(boundBy: 1).waitToAppear(timeout: 5))
        let weight = fields.element(boundBy: 0), reps = fields.element(boundBy: 1)
        app.type("09", into: weight)
        guard weight.value as? String == "09" else { return XCTFail("重さの欄が 09 にならない: \(String(describing: weight.value))") }
        snapshot("1-typing-weight")

        // 重さを打ち切ると、欄を押し直さなくても回数の欄に入る。欄へ移る前に「0」が届くと重さの欄に入るので、移るまで待つ。
        // 空の欄の値は、入力欄の外では「–」、入力中は空文字になる
        app.typeText("75")
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", ""), object: reps)
        guard XCTWaiter().wait(for: [moved], timeout: 5) == .completed else {
            return XCTFail("回数の欄へ移らない: \(String(describing: reps.value))")
        }
        app.typeText("0")
        guard reps.value as? String == "0" else { return XCTFail("回数の欄が 0 にならない: \(String(describing: reps.value))") }
        snapshot("2-typing-reps")
    }

    /// 種目の履歴・記録の日付のシート・分析の画面・種目の履歴から開いた設定を、1 回の起動で続けて撮る。
    /// 画面を順に進めるので、途中で XCTFail で返るか throw すると、後の画面は撮らない
    func testHistoryAndAnalysis() throws {
        // 履歴の表示項目は、重さの項目と「セット数」を混ぜる。見出しの単位が重さの項目にだけ付くことを撮るため
        launch(["-history.columns", "volume,topSet,setCount"], exercises: [("ベンチプレス", "chest")])
        app.card("ベンチプレス").tap()
        XCTAssertTrue(app.buttons["新しい記録"].waitToAppear(timeout: 5))
        snapshot("1-history-empty")

        app.buttons["新しい記録"].tap()
        // 日付を押しても日付のシートが出ないことがあるので、出るまで押し直す
        let datePicker = app.datePickers.firstMatch
        for _ in 0..<3 {
            app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", "▾")).firstMatch.tap()
            if datePicker.waitToAppear(timeout: 5) { break }
        }
        guard datePicker.exists else { return XCTFail("日付のシートが出ない") }
        snapshot("2-date-sheet")

        button("キャンセル").tap()
        guard datePicker.waitToDisappear(timeout: 5) else { return XCTFail("キャンセルで日付のシートが閉じない") }
        try app.addSet(weight: "102.5", reps: "5")
        try app.addSet(weight: "102.5", reps: "5")
        back()
        // ボリューム / トップセット / セット数。ボリュームは整数で出す
        XCTAssertTrue(app.staticTexts["1025 / 102.5×5 / 2"].waitToAppear(timeout: 5), "履歴のボリュームが整数で出ていない")
        snapshot("3-history")

        button("この種目の分析").tap()
        snapshot("4-analysis")

        // 種目の履歴の歯車は、設定を「この種目」を選んで開く
        back()
        button("設定").tap()
        guard app.buttons["閉じる"].waitToAppear(timeout: 5) else { return XCTFail("設定のシートが出ない") }
        snapshot("5-settings-exercise")

        app.buttons["アプリ全体"].tap()
        guard app.staticTexts["外観"].waitToAppear(timeout: 5) else { return XCTFail("「アプリ全体」に切り替わらない") }
        snapshot("6-settings-app")
    }

    /// Pro の画面を、買う前・できることの説明・復元する購入が無いとき・買った後の順に、1 回の起動で続けて撮る。
    /// UI テストでは、App Store の代わりに偽のお店を使う（WeightAlbumApp の UITestingProStore）
    func testPro() {
        launch()
        button("設定").tap()
        guard app.buttons["閉じる"].waitToAppear(timeout: 5) else { return XCTFail("設定のシートが出ない") }
        scrollAndTap(button("WeightAlbum Pro"))
        let buy = app.buttons["¥980 で購入"]
        guard buy.waitToAppear(timeout: 5) else { return XCTFail("値段の付いた購入のボタンが出ない") }
        snapshot("1-offer")

        let features = [("種目の数が無制限", "4-exercises"), ("6 か月", "5-long-range"), ("移動平均と代表線", "6-smoothing"), ("記録の共有", "7-sharing")]
        for (row, name) in features {
            button(row).tap()
            guard app.buttons["説明を閉じる"].waitToAppear(timeout: 5) else { return XCTFail("説明が出ない: \(row)") }
            snapshot(name)
            app.buttons["説明を閉じる"].tap()
            guard app.buttons["説明を閉じる"].waitToDisappear(timeout: 5) else { return XCTFail("説明が閉じない: \(row)") }
        }

        button("購入を復元").tap()
        XCTAssertTrue(app.staticTexts["この Apple Account では、Pro の購入が見つかりませんでした。"].waitToAppear(timeout: 5))
        snapshot("2-nothing-to-restore")

        buy.tap()
        XCTAssertTrue(app.staticTexts["Pro を使えます"].waitToAppear(timeout: 5), "買っても Pro にならない")
        XCTAssertFalse(buy.exists, "買った後も購入のボタンが残る")
        snapshot("3-owned")
    }

    /// 無料のときに Pro の機能を押すと説明が出て、買うと使えるようになることを、1 回の起動で続けて確かめる
    func testFreeLimits() {
        launch(exercises: (1...10).map { ("種目\($0)", "chest") })
        guard app.card("種目10").waitToAppear(timeout: 5) else { return XCTFail("種目のカードが出ない") }
        app.buttons["種目を追加"].tap()
        guard closeOffer(snapshotAs: "1-exercise-limit") else { return }

        app.card("種目10").press(forDuration: 1.5)
        guard button("記録を共有").waitToAppear(timeout: 5) else { return XCTFail("長押しのメニューが出ない") }
        button("記録を共有").tap()
        guard closeOffer(snapshotAs: "4-sharing") else { return }

        app.card("種目10").tap()
        guard button("この種目の分析").waitToAppear(timeout: 5) else { return XCTFail("種目の履歴が開かない") }
        button("この種目の分析").tap()
        guard app.buttons["1 年"].waitToAppear(timeout: 5) else { return XCTFail("分析が開かない") }
        app.buttons["1 年"].tap()
        guard closeOffer(snapshotAs: "5-long-range") else { return }
        XCTAssertTrue(app.buttons["3 か月"].isSelected, "無料なのに期間が切り替わる")

        app.buttons["代表線"].tap()
        let more = app.buttons["WeightAlbum Pro を見る"]
        guard more.waitToAppear(timeout: 5) else { return XCTFail("説明が出ない") }
        snapshot("6-smoothing")
        more.tap()
        let buy = app.buttons["¥980 で購入"]
        guard buy.waitToAppear(timeout: 5) else { return XCTFail("Pro の画面へ進まない") }
        snapshot("2-pro-from-offer")
        buy.tap()
        XCTAssertTrue(app.staticTexts["Pro を使えます"].waitToAppear(timeout: 5), "買っても Pro にならない")
        app.buttons["閉じる"].tap()
        guard app.buttons["閉じる"].waitToDisappear(timeout: 5) else { return XCTFail("Pro の画面が閉じない") }
        XCTAssertTrue(app.buttons["記録ごと"].isSelected, "説明を閉じた後の表示が「記録ごと」でない")
        app.buttons["代表線"].tap()
        XCTAssertTrue(app.buttons["代表線"].waitToBeSelected(timeout: 5), "買った後も代表線を選べない")
        XCTAssertFalse(more.exists, "買った後も説明が出る")
        snapshot("3-analysis-owned")
    }

    /// Pro の説明が出たことを確かめて閉じる
    private func closeOffer(snapshotAs name: String? = nil, line: UInt = #line) -> Bool {
        guard app.buttons["WeightAlbum Pro を見る"].waitToAppear(timeout: 5) else {
            XCTFail("Pro の説明が出ない", line: line)
            return false
        }
        if let name { snapshot(name, testName: "testFreeLimits()", line: line) }
        let close = app.buttons["説明を閉じる"]
        close.tap()
        guard close.waitToDisappear(timeout: 5) else {
            XCTFail("Pro の説明が閉じない", line: line)
            return false
        }
        return true
    }

    /// 外観「ホワイトアルバム」（#175）のホーム・記録・種目の履歴・設定を、1 回の起動で続けて撮る。
    /// 端末がダークでも明るい画面のままなので、ライト・標準でだけ撮る
    func testWhiteAlbum() throws {
        if Self.isDark || Self.isLargeText { throw XCTSkip("ライト・標準でだけ撮る") }
        launch(["-appearance", "whiteAlbum"],
               exercises: [("ベンチプレス", "chest"), ("スクワット", "leg"), ("デッドリフト", "back"), ("アームカール", "arm")])
        app.card("ベンチプレス").tap()
        app.buttons["新しい記録"].tap()
        XCTAssertTrue(app.buttons["セットを追加"].waitToAppear(timeout: 5))
        try app.addSet(weight: "100", reps: "5")
        try app.addSet(weight: "102.5", reps: "5")
        try app.closeKeyboard()
        snapshot("1-record")

        back()
        guard app.buttons["新しい記録"].waitForExistence(timeout: 5) else { return XCTFail("種目の履歴に戻らない") }
        snapshot("2-history")

        back()
        guard app.buttons["部位"].waitToAppear(timeout: 5) else { return XCTFail("ホームに戻らない") }
        snapshot("3-home")

        button("設定").tap()
        guard app.buttons["閉じる"].waitToAppear(timeout: 5) else { return XCTFail("設定のシートが出ない") }
        snapshot("4-settings")
    }

    /// 外観「ジェントリー・ウィープス」（#175）の記録・ホーム・設定を、1 回の起動で続けて撮る。
    /// 端末がダークでも明るい画面のままなので、ライト・標準でだけ撮る
    func testGentlyWeeps() throws {
        if Self.isDark || Self.isLargeText { throw XCTSkip("ライト・標準でだけ撮る") }
        launch(["-appearance", "gentlyWeeps"],
               exercises: [("ベンチプレス", "chest"), ("スクワット", "leg"), ("デッドリフト", "back"), ("アームカール", "arm")])
        app.card("ベンチプレス").tap()
        app.buttons["新しい記録"].tap()
        XCTAssertTrue(app.buttons["セットを追加"].waitToAppear(timeout: 5))
        try app.addSet(weight: "100", reps: "5")
        try app.addSet(weight: "102.5", reps: "5")
        try app.closeKeyboard()
        snapshot("1-record")

        // 前の月の 15 日にして 31 日あけ、カードに粒を出す
        app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", "▾")).firstMatch.tap()
        let picker = app.datePickers.firstMatch
        guard picker.waitToAppear(timeout: 5) else { return XCTFail("日付のシートが出ない") }
        guard app.selectFifteenthOfPreviousMonth(in: picker) else { return XCTFail("前の月の 15 日を選べない") }
        button("完了").tap()
        guard picker.waitToDisappear(timeout: 5) else { return XCTFail("完了で日付のシートが閉じない") }
        back()
        guard app.buttons["新しい記録"].waitForExistence(timeout: 5) else { return XCTFail("種目の履歴に戻らない") }
        back()
        guard app.buttons["部位"].waitToAppear(timeout: 5) else { return XCTFail("ホームに戻らない") }
        snapshot("2-home")

        button("設定").tap()
        guard app.buttons["閉じる"].waitToAppear(timeout: 5) else { return XCTFail("設定のシートが出ない") }
        snapshot("3-settings")
    }

    /// 英語の画面を、1 回の起動で続けて撮る。英語は日本語より長いので、はみ出しや省略が無いことを確かめる。
    /// 画面を順に進めるので、途中で XCTFail で返るか throw すると、後の画面は撮らない
    func testEnglish() throws {
        launch(exercises: [("Bench Press", "chest"), ("Bulgarian Split Squat", "leg"), ("Pull-Up", "back")], isEnglish: true)
        XCTAssertTrue(app.card("Bench Press").waitToAppear(timeout: 5))
        app.buttons["Add Exercise"].tap()
        XCTAssertTrue(app.buttons["Add"].waitToAppear(timeout: 5))
        snapshotEnglish("1-exercise-form")
        button("Cancel").tap()
        guard app.buttons["Add"].waitToDisappear(timeout: 5) else { return XCTFail("種目を足す画面が閉じない") }

        app.card("Bench Press").tap()
        app.buttons["New Session"].tap()
        XCTAssertTrue(app.buttons["Add Set"].waitToAppear(timeout: 5))
        // 最初からある空の行の欄が出る前に addSet を呼ぶと、行をもう 1 つ足してしまう
        XCTAssertTrue(app.textFields.matching(identifier: "重さと回数").element(boundBy: 1).waitToAppear(timeout: 5))
        try app.addSet(weight: "102.5", reps: "10")
        app.buttons["Repeat Last Set"].tap()
        XCTAssertTrue(app.textFields.matching(identifier: "重さと回数").element(boundBy: 3).waitToAppear(timeout: 5))
        snapshotEnglish("2-record")

        back()
        guard app.buttons["New Session"].waitForExistence(timeout: 5) else { return XCTFail("種目の履歴に戻らない") }
        snapshotEnglish("3-history")

        button("Analyze This Exercise").tap()
        XCTAssertTrue(app.staticTexts["Recent Sessions"].waitToAppear(timeout: 5))
        snapshotEnglish("4-analysis")

        back()
        guard app.buttons["New Session"].waitForExistence(timeout: 5) else { return XCTFail("種目の履歴に戻らない") }
        back()
        guard app.buttons["Sort"].waitToAppear(timeout: 5) else { return XCTFail("ホームに戻らない") }
        snapshotEnglish("5-home")

        button("Settings").tap()
        guard app.buttons["Close"].waitToAppear(timeout: 5) else { return XCTFail("設定のシートが出ない") }
        snapshotEnglish("6-settings")
        for _ in 0..<4 { app.swipeUp() }
        snapshotEnglish("7-settings-bottom")

        button("Import Data (CSV)").tap()
        XCTAssertTrue(app.navigationBars["Import CSV"].waitToAppear(timeout: 5))
        snapshotEnglish("8-csv-import")

        back()
        guard app.navigationBars["Settings"].waitToAppear(timeout: 5) else { return XCTFail("設定に戻らない") }
        scrollAndTap(button("WeightAlbum Pro"))
        XCTAssertTrue(app.buttons["Restore Purchase"].waitToAppear(timeout: 5))
        snapshotEnglish("9-pro")

        // 絵の中の文字が英語で一番長いもの
        button("Share Your Log").tap()
        guard app.buttons["Close Details"].waitToAppear(timeout: 5) else { return XCTFail("説明が出ない") }
        snapshotEnglish("10-pro-sharing")
    }

    /// 英語の画面を撮り、訳し忘れた日本語が残っていないことも確かめる
    private func snapshotEnglish(_ name: String, testName: String = "testEnglish()", line: UInt = #line) {
        let japanese = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label MATCHES %@", "(?s).*[ぁ-んァ-ヶ一-龠].*"))
        XCTAssertEqual(japanese.allElementsBoundByIndex.map(\.label), [], "英語の画面に日本語が出ている: \(name)", line: line)
        snapshot(name, testName: testName, line: line)
    }

    /// ホームの並べ替えのメニュー・種目の長押しのメニュー・種目の削除の画面を、1 回の起動で続けて撮る。
    /// 画面を順に進めるので、途中で XCTFail で返ると、後の画面は撮らない
    func testHomeMenusAndExerciseDelete() {
        launch(exercises: [("ベンチプレス", "chest"), ("スクワット", "leg")])
        button("並べ替え").tap()
        guard button("経過日数：降順").waitToAppear(timeout: 5) else { return XCTFail("並べ替えのメニューが出ない") }
        snapshot("1-sort-menu")

        // 今の並べ方を選び直して閉じる。文字が大きいと、メニューが画面の下の方まで覆う
        button("経過日数：降順").tap()
        guard button("経過日数：降順").waitToDisappear(timeout: 5) else { return XCTFail("並べ替えのメニューが閉じない") }
        app.card("ベンチプレス").press(forDuration: 1.5)
        // 「種目の設定」は種目の履歴の画面にもあるので、長押しのメニューにだけある「非表示」で確かめる
        guard button("非表示").waitToAppear(timeout: 5) else { return XCTFail("長押しのメニューが出ない") }
        snapshot("2-context-menu")

        button("削除").tap()
        guard app.navigationBars["種目を削除"].waitToAppear(timeout: 5) else { return XCTFail("種目の削除の画面が出ない") }
        snapshot("3-exercise-delete")
    }

    /// 前日以前の記録の閲覧モードと編集モード・種目の履歴で 1 回の記録を消す確認を、1 回の起動で続けて撮る。
    /// 画面を順に進めるので、途中で XCTFail で返るか throw すると、後の画面は撮らない
    func testPastRecordAndRecordDelete() throws {
        launch(exercises: [("ベンチプレス", "chest")])
        app.card("ベンチプレス").tap()
        app.buttons["新しい記録"].tap()
        XCTAssertTrue(app.buttons["セットを追加"].waitToAppear(timeout: 5))
        try app.addSet(weight: "100", reps: "5")
        // 回数は 2 桁にする。閲覧モードで折り返さずに 1 行で出ることを撮るため
        try app.addSet(weight: "100", reps: "10")
        // RPE を入れる。閲覧モードで、回数の桁によらず RPE が縦にそろうことを撮るため
        let intensities = app.textFields.matching(identifier: "強度")
        for (i, rpe) in ["8", "9.5"].enumerated() {
            app.type(rpe, into: intensities.element(boundBy: i))
        }
        try app.closeKeyboard()

        // 日付を前の月の 15 日にする。起動引数で今日を決めているので、撮る記録の日付は毎回同じになる
        app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", "▾")).firstMatch.tap()
        let picker = app.datePickers.firstMatch
        guard picker.waitToAppear(timeout: 5) else { return XCTFail("日付のシートが出ない") }
        guard app.selectFifteenthOfPreviousMonth(in: picker) else { return XCTFail("前の月の 15 日を選べない") }
        button("完了").tap()
        guard picker.waitToDisappear(timeout: 5) else { return XCTFail("完了で日付のシートが閉じない") }

        back()
        // ボリューム・推定 1RM・トップセットの行
        let summary = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "1500 ")).firstMatch
        guard summary.waitToAppear(timeout: 5) else { return XCTFail("種目の履歴に記録が出ない") }
        summary.tap()
        guard app.buttons["編集"].waitToAppear(timeout: 5) else { return XCTFail("前日以前の記録が閲覧モードで開かない") }
        snapshot("1-view-mode")

        app.buttons["編集"].tap()
        guard app.buttons["セットを追加"].waitToAppear(timeout: 5) else { return XCTFail("編集モードに切り替わらない") }
        snapshot("2-edit-mode")

        app.buttons["完了"].tap()
        guard app.buttons["編集"].waitToAppear(timeout: 5) else { return XCTFail("閲覧モードに戻らない") }
        back()
        guard summary.waitToAppear(timeout: 5) else { return XCTFail("種目の履歴に戻らない") }
        app.swipeToDelete(summary)
        guard app.buttons["記録を削除"].waitToAppear(timeout: 5) else { return XCTFail("記録を消す確認が出ない") }
        snapshot("3-record-delete")
    }
}

final class DarkSnapshotTests: SnapshotTests {
    override class var isDark: Bool { true }
    nonisolated override class var coversAllScreens: Bool { false }
}

/// 大きい文字サイズは、アクセシビリティの設定を使わずに選べる中で一番大きいもの（XXXL）にする
final class LargeTextSnapshotTests: SnapshotTests {
    override class var isLargeText: Bool { true }
    nonisolated override class var coversAllScreens: Bool { false }
}

final class DarkLargeTextSnapshotTests: SnapshotTests {
    override class var isDark: Bool { true }
    override class var isLargeText: Bool { true }
}
