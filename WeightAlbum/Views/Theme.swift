import GRDB
import SwiftUI

/// 外観ごとの色と形。ライトとダークは standard で、OS の色と部品をそのまま使う。
/// 外観を足すときは、値の組をここに足して Appearance.theme で返す
struct Theme: Equatable, Sendable {
    /// 画面の地
    var background = Color(.systemBackground)
    /// 種目のカードと検索欄の地と枠。枠を付けないときは nil
    var card = Color(.secondarySystemBackground)
    var cardBorder: Color?
    /// カードの角の丸み。nil なら、カードの大きさごとの丸みのまま
    var cardRadius: CGFloat?
    /// 選んでいるもの・押せるものに付ける色
    var accent = Color.accentColor
    /// 文字の濃さの 3 段（primary・secondary・tertiary）。nil なら OS の色のまま
    var ink: Ink?
    /// 自分で引く区切り線
    var line = Color(.separator)
    /// 部位の色。nil なら部位ごとの色
    var part: Color?
    /// 設定などの画面の地と、欄の地。nil なら OS の色のまま
    var formBackground: Color?
    var formRow: Color?
    /// レコードのジャケットのように、ツールバーのボタンを四角い枠にし、欄の角を立て、下の余白に型押しの名前と通し番号を置くか
    var isJacket = false
    /// 画面の下のすみと、日があいた種目のカードに、線だけの小さな氷の粒を散らすか
    var hasCrystals = false

    struct Ink: Equatable, Sendable {
        var primary: Color
        var secondary: Color
        var tertiary: Color
    }

    static let standard = Theme()

    /// 白一色のジャケット。色はすべて灰色で、明るい画面だけで使う
    static let whiteAlbum = Theme(
        background: Color(hex: 0xFBFBF9),
        card: Color(hex: 0xFBFBF9),
        cardBorder: Color(hex: 0xDEDED8),
        cardRadius: 2,
        accent: Color(hex: 0x1B1B1A),
        ink: Ink(primary: Color(hex: 0x1B1B1A), secondary: Color(hex: 0x6B6B67), tertiary: Color(hex: 0x73736E)),
        line: Color(hex: 0xE0E0DA),
        part: Color(hex: 0x6B6B67),
        formBackground: Color(hex: 0xFBFBF9),
        formRow: .white,
        isJacket: true
    )

    /// 白い画面に、薄い線の氷の粒が散る外観。明るい画面だけで使う。
    /// ホワイトアルバムと見分けがつくよう、部位の色と、OS の丸いボタンと角丸はそのまま使う
    static let gentlyWeeps = Theme(
        background: .white,
        card: .white,
        cardBorder: Color(hex: 0xE3E8EB),
        accent: Color(hex: 0x47768F),
        ink: Ink(primary: Color(hex: 0x1F272B), secondary: Color(hex: 0x66727A), tertiary: Color(hex: 0x6E7A81)),
        line: Color(hex: 0xE8ECEE),
        // 欄の白い地が見えるよう、画面の地をわずかに暗くする
        formBackground: Color(hex: 0xF6F8F9),
        formRow: .white,
        hasCrystals: true
    )

    /// OS の色ではなく、自分の色を使う外観か
    var isCustom: Bool { ink != nil }
    /// 押せるものに付ける色。nil なら、アクセントの色のまま
    var tint: Color? { isCustom ? accent : nil }

    /// 一覧の行の地と区切り線。standard では OS に任せるので nil
    var listRow: Color? { isCustom ? background : nil }
    var listLine: Color? { isCustom ? line : nil }

    func color(_ part: Part) -> Color { self.part ?? part.color }
}

extension Appearance {
    var theme: Theme {
        switch self {
        case .system, .light, .dark: .standard
        case .gentlyWeeps: .gentlyWeeps
        case .whiteAlbum: .whiteAlbum
        }
    }
}

extension EnvironmentValues {
    @Entry var theme = Theme.standard
}

private extension Color {
    init(hex: Int) {
        self.init(red: Double(hex >> 16 & 0xff) / 255, green: Double(hex >> 8 & 0xff) / 255, blue: Double(hex & 0xff) / 255)
    }
}

// MARK: - 文字と地

private struct Inked: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        if let ink = theme.ink {
            content.foregroundStyle(ink.primary, ink.secondary, ink.tertiary)
        } else {
            content
        }
    }
}

private struct CardBackground: ViewModifier {
    let radius: CGFloat
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: theme.cardRadius ?? radius)
        content
            .background(theme.card, in: shape)
            .overlay {
                if let border = theme.cardBorder {
                    shape.strokeBorder(border, lineWidth: 1)
                }
            }
    }
}

private struct ThemedList: ViewModifier {
    let showsDecoration: Bool
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(theme.isCustom ? .hidden : .automatic)
            .background {
                if theme.isCustom {
                    theme.background.ignoresSafeArea()
                }
                if showsDecoration {
                    // キーボードが出ても、飾りは画面の下端の同じ位置に置いたままにする
                    BottomDecoration(stampBottom: 72, crystals: CornerCrystals.record)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .ignoresSafeArea(.keyboard)
                }
            }
    }
}

private struct ThemedForm: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        if theme.isJacket {
            content
                .formStyle(JacketFormStyle())
                .scrollContentBackground(.hidden)
                .contentMargins(.horizontal, 16, for: .scrollContent)
                .background(theme.formBackground)
        } else if let background = theme.formBackground {
            content
                .scrollContentBackground(.hidden)
                .background(background)
        } else {
            content
        }
    }
}

/// 欄の角を立てるため、角の丸い insetGrouped ではなく、四角い grouped で並べる。
/// Form に付けた listStyle は効かないので、List に置き換える
private struct JacketFormStyle: FormStyle {
    func makeBody(configuration: FormStyleConfiguration) -> some View {
        List { configuration.content }
            .listStyle(.grouped)
    }
}

private struct FormRow: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content
            .listRowBackground(theme.formRow)
            .listRowSeparatorTint(theme.listLine)
    }
}

private struct ListRow: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content
            .listRowBackground(theme.listRow)
            .listRowSeparatorTint(theme.listLine)
            .modifier(Inked())
    }
}

extension View {
    /// 文字の濃さの 3 段を、外観の色にする。.secondary と .tertiary もこの色になる。
    /// 外観を変えると中身を作り直すので、画面の全体ではなく、行やカードに付ける
    func inked() -> some View { modifier(Inked()) }

    /// カードと検索欄の地。radius は、外観が角の丸みを決めていないときの丸み
    func cardBackground(radius: CGFloat) -> some View { modifier(CardBackground(radius: radius)) }

    /// 記録や履歴の一覧の地
    func themedList(showsDecoration: Bool = false) -> some View { modifier(ThemedList(showsDecoration: showsDecoration)) }

    /// 記録や履歴の一覧の行の地と区切り線と文字
    func themedListRow() -> some View { modifier(ListRow()) }

    /// 設定などの Form の地と欄の形
    func themedForm() -> some View { modifier(ThemedForm()) }

    /// 設定などの Form の行の地と区切り線
    func themedFormRow() -> some View { modifier(FormRow()) }
}

/// 画面の下の余白に置く、外観ごとの飾り。飾りの無い外観では何も出さない
struct BottomDecoration: View {
    var stampBottom: CGFloat = 116
    var crystals = CornerCrystals.home
    @Environment(\.theme) private var theme

    var body: some View {
        if theme.isJacket {
            JacketMarks(stampBottom: stampBottom)
        } else if theme.hasCrystals {
            CornerCrystals(crystals: crystals)
        }
    }
}

// MARK: - ジャケットの部品

/// 型押しのアプリ名と、右下の通し番号。実物のジャケットのように、よく見ると気づくくらいの薄さにする
struct JacketMarks: View {
    /// 型押しの文字の下端から、置いた場所の下端までの高さ
    var stampBottom: CGFloat = 116

    @Environment(\.appDatabase) private var database
    @Environment(\.theme) private var theme
    @State private var count: Int?

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Text("WeightAlbum")
                .font(.system(size: 32, weight: .medium))
                .foregroundStyle(theme.background)
                // 左上に光、右下に影を付けて、紙を押し上げたように見せる
                .shadow(color: .white, radius: 0.3, x: -0.5, y: -0.5)
                .shadow(color: Color(hex: 0xDCDCD7), radius: 0.5, x: 0.6, y: 0.7)
                .rotationEffect(.degrees(-3))
                .padding(.trailing, 30)
                .padding(.bottom, stampBottom)
                .accessibilityHidden(true)
            if let count {
                Text(Self.serialNumber(count))
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .kerning(0.9)
                    .foregroundStyle(Color(hex: 0xBDBDB7))
                    .padding(.trailing, 28)
                    .padding(.bottom, 8)
                    .accessibilityLabel("トレーニングの通算 \(count) 回")
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .task {
            let observation = ValueObservation.tracking { db in try WorkoutRecord.fetchTrainingDayCount(db) }
            do {
                for try await value in observation.values(in: database.reader) { count = value }
            } catch {
                print("トレーニングの通算の回数を読めない: \(error)")
            }
        }
    }

    /// 通し番号。実物のジャケットに合わせて 7 桁にそろえる
    nonisolated static func serialNumber(_ count: Int) -> String {
        "No. " + String(format: "%07d", count)
    }
}

/// ジャケットのツールバーのボタンの、角の立った四角い枠
private struct JacketPlate: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content
            .background(theme.background, in: .rect(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(theme.cardBorder ?? .clear, lineWidth: 1) }
    }
}

private struct JacketLabelStyle: LabelStyle {
    // Configuration と書くと、GRDB の同じ名前の型と取り違えられる
    func makeBody(configuration: LabelStyleConfiguration) -> some View {
        // configuration.icon だけを出すと、ボタンの名前が読み上げから消える
        Label(configuration)
            .labelStyle(.iconOnly)
            .font(.system(size: 17, weight: .medium))
            .frame(width: 42, height: 38)
            .contentShape(.rect)
    }
}

/// ツールバーのアイコンのボタン。ふだんは OS に任せ、ジャケットの外観では四角い枠に入れる。
/// 2 つ以上渡すと、1 つの枠に並べる
struct ThemedToolbarItems<Content: View>: ToolbarContent {
    let placement: ToolbarItemPlacement
    let content: Content
    @Environment(\.theme) private var theme

    init(placement: ToolbarItemPlacement, @ViewBuilder content: () -> Content) {
        self.placement = placement
        self.content = content()
    }

    var body: some ToolbarContent {
        if !theme.isJacket {
            ToolbarItemGroup(placement: placement) { content }
        } else if #available(iOS 26.0, *) {
            ToolbarItem(placement: placement) { plate }
                .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: placement) { plate }
        }
    }

    private var plate: some View {
        HStack(spacing: 0) { content }
            .labelStyle(JacketLabelStyle())
            .menuStyle(.button)
            .buttonStyle(.plain)
            .fixedSize()
            .foregroundStyle(theme.accent)
            .modifier(JacketPlate())
    }
}

/// シートの✓を、ジャケットの四角い枠に入れたもの
struct JacketConfirmLabel: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.theme) private var theme

    var body: some View {
        configuration.label
            .labelStyle(JacketLabelStyle())
            .foregroundStyle(isEnabled ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.tertiary))
            .modifier(JacketPlate())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

private struct JacketBackButton: ViewModifier {
    let hidesBackButton: Bool
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden(hidesBackButton || theme.isJacket)
            .toolbar {
                if theme.isJacket && !hidesBackButton {
                    ThemedToolbarItems(placement: .topBarLeading) {
                        Button("戻る", systemImage: "chevron.backward") { dismiss() }
                            .accessibilityIdentifier("BackButton")
                    }
                }
            }
    }
}

extension View {
    /// 左上の「‹」。ジャケットの外観では、ほかのボタンと同じ四角い枠で出す。hidesBackButton なら、どの外観でも出さない
    func themedBackButton(hidden hidesBackButton: Bool = false) -> some View {
        modifier(JacketBackButton(hidesBackButton: hidesBackButton))
    }
}

/// 横に並べて 1 つを選ぶ切り替え。ふだんは OS の部品で、ジャケットの外観では四角い枠にする
struct SegmentedChoice<Value: Hashable>: View {
    let title: LocalizedStringKey
    @Binding var selection: Value
    let options: [(value: Value, label: String)]
    /// 幅いっぱいに広げるか
    var fillsWidth = true
    /// 鍵の印を付ける選択肢。押したときにどうするかは、selection を渡す側で決める。幅いっぱいに広げるときだけ使う
    var locked: Set<Value> = []
    @Environment(\.theme) private var theme

    var body: some View {
        control.overlay { if !locked.isEmpty { locks } }
    }

    /// 選択肢はどれも同じ幅なので、同じ幅に分けた枠の右の端に鍵を重ねる。OS の部品は、文字と絵を並べて出せないため
    private var locks: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { option in
                Color.clear.overlay(alignment: .trailing) {
                    if locked.contains(option.value) {
                        ProLock()
                            .font(.system(size: 8))
                            .padding(.trailing, 7)
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var control: some View {
        if theme.isJacket {
            HStack(spacing: 0) {
                ForEach(options, id: \.value) { option in
                    let isSelected = selection == option.value
                    Button { selection = option.value } label: {
                        Text(option.label)
                            .font(.footnote.weight(.medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .padding(.horizontal, fillsWidth ? 4 : 10)
                            .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: 30)
                            .background(isSelected ? Color(hex: 0xEDEDE8) : .clear, in: .rect(cornerRadius: 4))
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .foregroundStyle(theme.accent)
            .padding(4)
            // 縮められると、ツールバーが文字の幅を空けず、隣のボタンが重なる
            .fixedSize(horizontal: !fillsWidth, vertical: !fillsWidth)
            .modifier(JacketPlate())
            .accessibilityElement(children: .contain)
            .accessibilityLabel(title)
        } else {
            Picker(title, selection: $selection) {
                ForEach(options, id: \.value) { Text($0.label).tag($0.value) }
            }
            .pickerStyle(.segmented)
            .fixedSize(horizontal: !fillsWidth, vertical: !fillsWidth)
        }
    }
}
