import SwiftUI

/// 線だけで描く、両端のとがった縦長の氷の粒 1 つ
struct Crystal: Sendable {
    /// 置く場所の下端から、粒の中心までの高さ
    var bottom: CGFloat
    /// 置く場所の左右どちらかの端から、粒の中心までの幅
    var side: CGFloat
    var height: CGFloat
    var degrees: Double
    var isLeading = false

    /// 輪郭と、中の面の境目の線
    fileprivate func draw(in context: GraphicsContext, size: CGSize, color: Color, lineWidth: CGFloat) {
        var context = context
        context.translateBy(x: isLeading ? side : size.width - side, y: size.height - bottom)
        context.rotate(by: .degrees(degrees))
        let y = height / 2, x = height * 0.17
        let outline = Path { path in
            path.addLines([CGPoint(x: 0, y: -y), CGPoint(x: x, y: -y * 0.55), CGPoint(x: x, y: y * 0.55),
                           CGPoint(x: 0, y: y), CGPoint(x: -x, y: y * 0.55), CGPoint(x: -x, y: -y * 0.55)])
            path.closeSubpath()
        }
        let facet = Path { path in
            path.move(to: CGPoint(x: -x * 0.25, y: -y * 0.5))
            path.addLine(to: CGPoint(x: -x * 0.25, y: y * 0.5))
        }
        context.stroke(outline, with: .color(color), style: StrokeStyle(lineWidth: lineWidth, lineJoin: .round))
        context.stroke(facet, with: .color(color), lineWidth: lineWidth * 0.7)
    }
}

/// 画面の下のすみに散る氷の粒。目立たないよう、小さく薄い線だけにする
struct CornerCrystals: View {
    let crystals: [Crystal]

    var body: some View {
        Canvas { context, size in
            for crystal in crystals { crystal.draw(in: context, size: size, color: .crystal.opacity(0.8), lineWidth: 0.8) }
        }
        .frame(height: 100)
        .frame(maxWidth: .infinity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    static let home = [
        Crystal(bottom: 30, side: 38, height: 22, degrees: 4), Crystal(bottom: 18, side: 56, height: 13, degrees: -6),
        Crystal(bottom: 56, side: 28, height: 11, degrees: 8), Crystal(bottom: 34, side: 72, height: 9, degrees: 4),
        Crystal(bottom: 50, side: 50, height: 8, degrees: -8), Crystal(bottom: 16, side: 90, height: 8, degrees: 6),
        Crystal(bottom: 12, side: 22, height: 9, degrees: 0),
    ]
    /// 記録の画面。左のすみにも少し散らす
    static let record = home + [
        Crystal(bottom: 26, side: 114, height: 8, degrees: -4),
        Crystal(bottom: 20, side: 34, height: 14, degrees: -5, isLeading: true),
        Crystal(bottom: 12, side: 48, height: 8, degrees: 6, isLeading: true),
        Crystal(bottom: 38, side: 26, height: 8, degrees: 4, isLeading: true),
    ]
}

/// 種目のカードの右下に散る氷の粒。日があくほど増える
struct CardCrystals: View {
    let elapsedDays: Int?

    var body: some View {
        Canvas { context, size in
            for crystal in Self.crystals.prefix(Self.count(elapsedDays: elapsedDays)) {
                crystal.draw(in: context, size: size, color: .crystal, lineWidth: 0.8)
            }
        }
        .frame(width: 34, height: 34)
        .accessibilityHidden(true)
    }

    /// 粒の数。3 日・7 日・14 日・30 日あくごとに増やす。未実施の種目には出さない
    nonisolated static func count(elapsedDays: Int?) -> Int {
        switch elapsedDays ?? 0 {
        case ..<3: 0
        case ..<7: 1
        case ..<14: 2
        case ..<30: 3
        default: 5
        }
    }

    private static let crystals = [
        Crystal(bottom: 11, side: 10, height: 14, degrees: 4), Crystal(bottom: 8, side: 19, height: 9, degrees: -6),
        Crystal(bottom: 26, side: 8, height: 8, degrees: 6), Crystal(bottom: 6.5, side: 28, height: 7, degrees: 8),
        Crystal(bottom: 22, side: 17, height: 6, degrees: -4),
    ]
}

/// セットの番号を囲む、氷の断面の六角形
struct CrystalHexagon: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.addLines([
                CGPoint(x: rect.midX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY + rect.height / 4),
                CGPoint(x: rect.maxX, y: rect.maxY - rect.height / 4), CGPoint(x: rect.midX, y: rect.maxY),
                CGPoint(x: rect.minX, y: rect.maxY - rect.height / 4), CGPoint(x: rect.minX, y: rect.minY + rect.height / 4),
            ])
            path.closeSubpath()
        }
    }
}

extension Color {
    /// 氷の粒の線
    fileprivate static let crystal = Color(red: 0.64, green: 0.745, blue: 0.792)
}
