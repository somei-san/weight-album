import SwiftUI

/// 「Pro でできること」の 1 つずつ。行を押すと、動く絵を付けた説明を出す
enum ProFeature: String, CaseIterable, Identifiable {
    case exercises, longRange, smoothing, sharing

    var id: Self { self }

    var name: String {
        switch self {
        case .exercises: String(localized: "種目の数が無制限")
        case .longRange: String(localized: "6 か月・1 年・全期間のグラフ")
        case .smoothing: String(localized: "移動平均と代表線")
        case .sharing: String(localized: "記録の共有")
        }
    }

    /// 名前の下に添える文。体裁がそろうよう、どれも「〜できる」「〜わかる」で終える
    var benefit: String {
        switch self {
        case .exercises: String(localized: "10 種目を超えて追加できる")
        case .longRange: String(localized: "長い期間の伸びがわかる")
        case .smoothing: String(localized: "伸びているかが、ひと目でわかる")
        case .sharing: String(localized: "AI にトレーニングを相談できる")
        }
    }

    var explanation: String {
        switch self {
        case .exercises: String(localized: "無料では 10 種目まで。Pro なら、数を気にせず追加できます。")
        case .longRange: String(localized: "3 か月では横ばいに見えても、1 年で見ると伸びがわかります。")
        case .smoothing: String(localized: "日ごとの調子の波をならして、伸びを 1 本の線で出します。")
        case .sharing: String(localized: "記録をまとめて、ChatGPT や Claude などの AI のアプリに渡せます。")
        }
    }

    /// 無料の人が押したときの見出し。押した流れで急に出るので、benefit だけだと何の話か伝わらない。
    /// Pro を買うとどうなるかを、一文で言い切る
    var offer: String {
        switch self {
        case .exercises: String(localized: "Pro を購入すると、10 種目を超えて追加できるようになります")
        case .longRange: String(localized: "Pro を購入すると、6 か月・1 年・全期間のグラフを見られるようになります")
        case .smoothing: String(localized: "Pro を購入すると、移動平均と代表線を見られるようになります")
        case .sharing: String(localized: "Pro を購入すると、記録を共有できるようになります")
        }
    }

    /// 無料の人が押したときの、絵の下の文。種目の数は、見出しと同じことを繰り返さないよう、今ある種目がどうなるかを伝える
    var offerExplanation: String {
        self == .exercises ? String(localized: "無料では 10 種目までです。今ある種目の記録は、そのまま続けられます。") : explanation
    }

    /// 無料で登録できる種目の数。非表示の種目も数える
    static let freeExerciseLimit = 10

    /// 種目を足せるか。止めるのは画面からの追加だけで、CSV の読み込みでは超えても全部入れる
    static func canAddExercise(count: Int, isPro: Bool) -> Bool {
        isPro || count < freeExerciseLimit
    }

    /// 絵が動き終わるまでの秒数
    var duration: TimeInterval {
        switch self {
        case .exercises: 3.2
        case .longRange: 3.4
        case .smoothing: 4
        case .sharing: 3.5
        }
    }
}

/// Pro でできることの説明のシート
struct ProFeatureView: View {
    let feature: ProFeature
    /// 無料の人が押したときの見出しにし、Pro の画面へ進むボタンを出すか。Pro の画面から開いたときは、戻れば買えるので出さない
    var offersPro = false

    @Environment(\.dismiss) private var dismiss
    @State private var isShowingPro = false
    @State private var contentHeight: CGFloat = 340

    /// シートの高さのうち、「×」の並ぶ上のバーの分
    private static let barHeight: CGFloat = 64

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(offersPro ? feature.offer : feature.benefit)
                        .font(.title3.bold())
                        .accessibilityAddTraits(.isHeader)
                    ProFeaturePicture(feature: feature)
                    Text(offersPro ? feature.offerExplanation : feature.explanation)
                        .font(.subheadline)
                    if offersPro {
                        Button { isShowingPro = true } label: {
                            Text("WeightAlbum Pro を見る")
                                .frame(maxWidth: .infinity, minHeight: 32)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
                .inked()
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .toolbar {
                ThemedToolbarItems(placement: .cancellationAction) {
                    Button("説明を閉じる", systemImage: "xmark") { dismiss() }
                }
            }
            .navigationDestination(isPresented: $isShowingPro) {
                ProView()
                    .toolbar {
                        ConfirmToolbarItem("閉じる") { dismiss() }
                    }
            }
        }
        .presentationDetents([isShowingPro ? .large : .height(contentHeight + Self.barHeight)])
    }
}

extension View {
    /// 無料の人が Pro の機能を押したときに、その説明と、Pro の画面へ進むボタンを出す
    func proOffer(_ feature: Binding<ProFeature?>) -> some View {
        sheet(item: feature) { ProFeatureView(feature: $0, offersPro: true).id($0) }
    }
}

/// Pro の機能に付ける、控えめな鍵の印
struct ProLock: View {
    var body: some View {
        Image(systemName: "lock.fill")
            .foregroundStyle(Color(.tertiaryLabel))
            .accessibilityLabel("Pro が必要")
    }
}

/// 説明の絵。シートを開くと一度だけ動き、押すともう一度動く。
/// 視差効果を減らす設定がオンのときは、動き終わった絵だけを出す。UI テストも、撮るたびに同じ絵になるよう同じにする
private struct ProFeaturePicture: View {
    let feature: ProFeature

    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(SettingsKey.weightUnit) private var unit = WeightUnit.kg
    @State private var startedAt = Date.now
    @State private var isFinished = false

    /// シートが出てくる間に動き終わらないよう、動き始めるまで少し待つ
    private static let delay: TimeInterval = 0.35

    var body: some View {
        let isStill = isFinished || reduceMotion || isUITesting
        TimelineView(.animation(paused: isStill)) { timeline in
            let elapsed = timeline.date.timeIntervalSince(startedAt) - Self.delay
            let drawing = ProFeatureDrawing(time: isStill ? feature.duration : min(max(elapsed, 0), feature.duration), theme: theme, unit: unit)
            Canvas { context, size in
                let scale = size.width / ProFeatureDrawing.size.width
                context.scaleBy(x: scale, y: scale)
                drawing.draw(feature, in: context)
            }
        }
        .aspectRatio(ProFeatureDrawing.size, contentMode: .fit)
        .contentShape(.rect)
        .onTapGesture {
            isFinished = false
            startedAt = .now
        }
        .task(id: startedAt) {
            try? await Task.sleep(for: .seconds(Self.delay + feature.duration))
            if !Task.isCancelled { isFinished = true }
        }
        // 絵の中の数字や返事は見本なので読み上げない。言いたいことは、見出しと説明文にある
        .accessibilityHidden(true)
    }
}

/// 説明の絵の、動き始めてから time 秒の一こまを描く。大きさは size に合わせて描き、画面の幅に合わせて伸ばす
private struct ProFeatureDrawing {
    static let size = CGSize(width: 350, height: 210)

    let time: TimeInterval
    let theme: Theme
    let unit: WeightUnit

    /// 絵の中の重さ。ポンドでは、換算した値ではなく、ジムで使う切りのよい重さにする
    private func weight(kg: String, lb: String) -> String { unit == .kg ? kg : lb }

    private var width: CGFloat { Self.size.width }
    private var primary: Color { theme.ink?.primary ?? .primary }
    private var secondary: Color { theme.ink?.secondary ?? .secondary }
    private var line: Color { secondary.opacity(0.75) }

    func draw(_ feature: ProFeature, in context: GraphicsContext) {
        switch feature {
        case .exercises: drawExercises(context)
        case .longRange: drawLongRange(context)
        case .smoothing: drawSmoothing(context)
        case .sharing: drawSharing(context)
        }
    }

    /// start 秒から end 秒までの進み具合（0〜1）。動き始めと終わりをゆるめる
    private func progress(_ start: Double, _ end: Double) -> Double {
        let x = min(max((time - start) / (end - start), 0), 1)
        return x * x * (3 - 2 * x)
    }

    private func text(_ string: String, size: CGFloat, color: Color, weight: Font.Weight = .regular) -> Text {
        Text(verbatim: string).font(.system(size: size, weight: weight)).foregroundStyle(color)
    }

    // MARK: 種目の数

    /// 10 種目のカードがそろった後、11 種目めから先が足されていく。
    /// 最後のカードは「…」にし、数の代わりに「無制限」と出す。「15 種目」で終えると、Pro の上限に見えたため
    private func drawExercises(_ context: GraphicsContext) {
        let names = String(localized: "ベンチ,スクワット,デッド,懸垂,プレス,ローイング,カール,ディップス,レッグ,腹筋,フライ,ランジ,シュラッグ,カーフ")
            .split(separator: ",").map(String.init) + ["…"]
        let free = 10
        let start = { (i: Int) in i < free ? Double(i) * 0.06 : 1.3 + Double(i - free) * 0.32 }
        for (i, name) in names.enumerated() {
            let shown = progress(start(i), start(i) + 0.3)
            guard shown > 0 else { continue }
            var card = context
            card.opacity = shown
            card.translateBy(x: CGFloat(i % 5) * 70 + 35, y: CGFloat(i / 5) * 62 + 31)
            card.scaleBy(x: 0.8 + 0.2 * shown, y: 0.8 + 0.2 * shown)
            let shape = Path(roundedRect: CGRect(x: -33, y: -27, width: 66, height: 54), cornerRadius: theme.cardRadius ?? 11)
            card.fill(shape, with: .color(secondary.opacity(0.16)))
            if i >= free { card.stroke(shape, with: .color(theme.accent), lineWidth: 1.2) }
            card.draw(text(name, size: 11.5, color: primary), at: .zero)
        }
        let count = names.indices.filter { start($0) <= time }.count
        context.draw(text(count == names.count ? String(localized: "無制限") : String(localized: "\(count) 種目"), size: 16, color: count > free ? theme.accent : primary),
                     at: CGPoint(x: 2, y: 201), anchor: .leading)
    }

    // MARK: グラフ

    /// 直近 3 か月の線から、1 年の線へ引いていく
    private func drawLongRange(_ context: GraphicsContext) {
        let zoom = progress(1.5, 3)
        let isYear = time > 1.5
        let firstDay = 274 * (1 - zoom), lastDay = 364.0
        let low = 97 + (74 - 97) * zoom, high = 106.0
        let points = Self.yearValues.enumerated().map { i, value in
            CGPoint(x: 8 + (Double(i * 7 + 2) - firstDay) / (lastDay - firstDay) * (width - 16),
                    y: 48 + (high - value) / (high - low) * 118)
        }
        var chart = context
        chart.clip(to: Path(CGRect(x: 0, y: 34, width: width, height: 146)))
        if isYear {
            drawLine(points, color: zoom > 0.5 ? theme.accent : line, width: 2, in: chart)
        } else {
            drawLine(points.filter { $0.x >= 8 }, color: line, width: 2, shown: progress(0.1, 1), in: chart)
        }
        drawAxis(from: isYear ? String(localized: "1月") : String(localized: "10月"), in: context)

        // 期間の切り替え
        let short = context.resolve(text(String(localized: "3 か月"), size: 13, color: isYear ? secondary : primary))
        let long = context.resolve(text(String(localized: "1 年"), size: 13, color: isYear ? theme.accent : secondary))
        var x: CGFloat = 2
        for (label, isSelected) in [(short, !isYear), (long, isYear)] {
            let pill = CGRect(x: x, y: 2, width: label.measure(in: Self.size).width + 26, height: 26)
            if isSelected { context.fill(Path(roundedRect: pill, cornerRadius: 13), with: .color(secondary.opacity(0.25))) }
            context.draw(label, at: CGPoint(x: pill.midX, y: pill.midY))
            x = pill.maxX + 6
        }
        var caption = context
        caption.opacity = isYear ? progress(2.7, 3.2) : progress(0.7, 1.1)
        caption.draw(text(isYear ? String(localized: "しっかり伸びてる") : String(localized: "横ばい？"), size: 15, color: isYear ? theme.accent : secondary),
                     at: CGPoint(x: width - 4, y: 15), anchor: .trailing)
    }

    /// 1 回ごとのギザギザの線が薄くなり、同じ記録をならした線が引かれる
    private func drawSmoothing(_ context: GraphicsContext) {
        let place = { (values: [Double]) in
            zip(Self.days, values).map { day, value in
                CGPoint(x: 10 + day / 90 * (width - 20), y: 44 + (113 - value) / 27 * 122)
            }
        }
        let recorded = place(Self.recordedValues), smoothed = place(Self.smoothedValues)
        let faded = progress(1.9, 2.4), drawn = progress(0.1, 1.3)
        var raw = context
        raw.opacity = 1 - faded
        drawLine(recorded, color: line, width: 1.6, shown: drawn, in: raw)
        var dots = context
        dots.opacity = 1 - 0.55 * faded
        for point in recorded where point.x <= edge(recorded, shown: drawn) {
            dots.fill(circle(point, radius: 2.4), with: .color(line))
        }
        drawAxis(from: String(localized: "10月"), in: context)

        let isSmoothed = time > 2.3
        if isSmoothed, let first = smoothed.first, let last = smoothed.last {
            drawLine(smoothed, color: theme.accent, width: 3.2, shown: progress(2.3, 3.5), in: context)
            context.fill(circle(first, radius: 4), with: .color(theme.accent))
            context.draw(text(weight(kg: "92", lb: "205") + unit.label, size: 15, color: primary), at: CGPoint(x: first.x - 4, y: first.y - 24), anchor: .leading)
            var end = context
            end.opacity = progress(3.3, 3.8)
            end.fill(circle(last, radius: 4), with: .color(theme.accent))
            end.draw(text(weight(kg: "105", lb: "230") + unit.label, size: 15, color: primary), at: CGPoint(x: width - 4, y: last.y - 24), anchor: .trailing)
        }
        var caption = context
        caption.opacity = isSmoothed ? progress(2.9, 3.4) : progress(1, 1.4) * (1 - progress(1.9, 2.2))
        caption.draw(text(isSmoothed ? String(localized: "ちゃんと伸びてる") : String(localized: "上がってる？下がってる？"), size: 15,
                          color: isSmoothed ? theme.accent : secondary),
                     at: CGPoint(x: 2, y: 15), anchor: .leading)
    }

    private func drawAxis(from start: String, in context: GraphicsContext) {
        context.fill(Path(CGRect(x: 0, y: 180, width: width, height: 1)), with: .color(secondary.opacity(0.4)))
        context.draw(text(start, size: 13, color: secondary), at: CGPoint(x: 8, y: 195), anchor: .leading)
        context.draw(text(String(localized: "12月"), size: 13, color: secondary), at: CGPoint(x: width - 8, y: 195), anchor: .trailing)
    }

    private func circle(_ center: CGPoint, radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    /// 左から shown の割合まで線を引いたときの、右の端
    private func edge(_ points: [CGPoint], shown: Double) -> CGFloat {
        guard let first = points.first, let last = points.last else { return 0 }
        return first.x + (last.x - first.x) * shown
    }

    private func drawLine(_ points: [CGPoint], color: Color, width: CGFloat, shown: Double = 1, in context: GraphicsContext) {
        guard shown > 0 else { return }
        var clipped = context
        // 右の端の線の太さが切れないよう、引き終わったら切り取らない
        if shown < 1 { clipped.clip(to: Path(CGRect(x: -10, y: 0, width: edge(points, shown: shown) + 10, height: Self.size.height))) }
        var path = Path()
        path.addLines(points)
        clipped.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    // MARK: 記録の共有

    /// AI のアプリに記録を渡して聞くと、記録をふまえた答えが返る
    private func drawSharing(_ context: GraphicsContext) {
        let mine = theme.accent.opacity(0.2), theirs = secondary.opacity(0.16)
        drawBubble([text(String(localized: "筋トレの記録") + ".txt", size: 14, color: primary)], y: 2, isMine: true,
                   showsFile: true, fill: mine, shown: progress(0.1, 0.5), in: context)
        drawBubble([text(String(localized: "次は何\(unit.label)がいい？"), size: 15, color: primary)], y: 52, isMine: true,
                   fill: mine, shown: progress(0.9, 1.3), in: context)
        if time > 1.8, time < 2.9 {
            context.fill(Path(roundedRect: CGRect(x: 2, y: 104, width: 62, height: 34), cornerRadius: 16), with: .color(theirs))
            for i in 0..<3 {
                context.fill(circle(CGPoint(x: 20 + Double(i) * 13, y: 121), radius: 3.5),
                             with: .color(secondary.opacity(0.35 + 0.65 * max(0, sin(time * 7 - Double(i))))))
            }
        }
        drawBubble([
            text(String(localized: "前回は \(weight(kg: "100", lb: "225"))\(unit.label) を 5 回 × 3 セット、"), size: 14.5, color: primary),
            text(String(localized: "余裕を残してできています。"), size: 14.5, color: primary),
            text(String(localized: "次は \(weight(kg: "102.5", lb: "230"))\(unit.label) で 5 回！"), size: 16, color: theme.accent, weight: .semibold),
        ], y: 104, isMine: false, fill: theirs, shown: progress(2.9, 3.3), in: context)
    }

    /// 吹き出し。自分の分は右に、AI の分は左に寄せ、下から浮かせて出す
    private func drawBubble(_ lines: [Text], y: CGFloat, isMine: Bool, showsFile: Bool = false, fill: Color, shown: Double, in context: GraphicsContext) {
        guard shown > 0 else { return }
        var bubble = context
        bubble.opacity = shown
        bubble.translateBy(x: 0, y: (1 - shown) * 14)
        let resolved = lines.map { bubble.resolve($0) }
        let sizes = resolved.map { $0.measure(in: Self.size) }
        let fileWidth: CGFloat = showsFile ? 26 : 0
        let spacing: CGFloat = 7
        let width = (sizes.map(\.width).max() ?? 0) + 32 + fileWidth
        let height = sizes.map(\.height).reduce(0, +) + spacing * CGFloat(lines.count - 1) + 20
        let frame = CGRect(x: isMine ? self.width - 2 - width : 2, y: y, width: width, height: height)
        bubble.fill(Path(roundedRect: frame, cornerRadius: 16), with: .color(fill))
        if showsFile {
            // 角を折った紙の形
            let paper = CGRect(x: frame.minX + 16, y: frame.midY - 10, width: 15, height: 20)
            var path = Path()
            path.addLines([
                CGPoint(x: paper.minX, y: paper.minY), CGPoint(x: paper.maxX - 5, y: paper.minY),
                CGPoint(x: paper.maxX, y: paper.minY + 5), CGPoint(x: paper.maxX, y: paper.maxY), CGPoint(x: paper.minX, y: paper.maxY),
            ])
            path.closeSubpath()
            bubble.stroke(path, with: .color(theme.accent), lineWidth: 1.4)
        }
        var top = frame.minY + 10
        for (line, size) in zip(resolved, sizes) {
            bubble.draw(line, at: CGPoint(x: frame.minX + 16 + fileWidth, y: top), anchor: .topLeading)
            top += size.height + spacing
        }
    }

    // MARK: 見本の数字

    /// 1 週間おきの 1 年分の重さ。最初の 9 か月で伸び、直近の 3 か月は横ばいに見える
    private static let yearValues: [Double] = [
        75.4, 80.8, 79.1, 79.1, 81.4, 79.4, 82.6, 81, 82.4, 84.3, 84.5, 82.7, 83.6, 86.8, 86.5, 87.6, 89.6, 89.9,
        88.5, 88.1, 88.4, 90.2, 90.6, 93.1, 93.6, 92.1, 91.5, 94.9, 94.3, 93.6, 97.8, 97.7, 98.9, 96.7, 100, 101.4,
        101.3, 101.7, 100.3, 100.5, 101.9, 103.4, 102.4, 101.6, 102.3, 100.2, 98.7, 104, 100.7, 102.5, 104.1, 102.8,
    ]

    /// 3 か月の記録の日と重さ。日ごとのばらつきが大きく、線だけでは伸びているかがわからない
    private static let days: [Double] = [
        1, 4, 8, 11, 15, 18, 22, 25, 29, 32, 36, 39, 43, 46, 50, 53, 57, 60, 64, 67, 71, 74, 78, 81, 85, 88,
    ]
    private static let recordedValues: [Double] = [
        100.4, 90.9, 87.9, 93.5, 106.4, 101.3, 91.5, 89.5, 97.8, 108, 102.5, 99.8, 98.7, 99, 102.1, 99.7, 96.5,
        101.2, 103.9, 100.8, 95.6, 102.6, 104.8, 105.5, 106.4, 97.1,
    ]
    /// recordedValues を、分析のグラフの代表線と同じ方法でならした値
    private static let smoothedValues: [Double] = [
        92.2, 92.5, 92.7, 93.2, 94.4, 95.2, 96.1, 97.3, 98.6, 99, 99.4, 99.8, 99.6, 99.6, 99.9, 100.1, 100.3, 100.7,
        101.3, 101.6, 102.4, 103.2, 104, 104.6, 105.1, 105.1,
    ]
}
