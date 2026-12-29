import Testing
@testable import WeightAlbum

struct ExerciseSearchTests {
    @Test(arguments: [
        ("べんぷれ", "ベンチプレス"),
        ("ベンチ", "ベンチプレス"),
        ("ﾍﾞﾝﾁ", "ベンチプレス"),
        ("へんちふれす", "ベンチプレス"),
        ("らっとぷる", "ラットプルダウン"),
        ("らとぷる", "ラットプルダウン"),
        ("れっぐかーる", "レッグカール"),
        ("れっくかる", "レッグカール"),
        ("row", "D.Y. ROW (Hammer)"),
        ("ＲＯＷ", "D.Y. ROW (Hammer)"),
        ("dyrow", "D.Y. ROW (Hammer)"),
        ("iso べんち", "ISO-ベンチ (HAMMER)"),
        ("けんすい", "懸垂"),
        ("kensui", "懸垂"),
        ("benchi", "ベンチプレス"),
    ])
    func 雑に打っても当たる(query: String, name: String) {
        #expect(ExerciseSearch.matches(query, name: name))
    }

    @Test(arguments: [
        ("すくわっと", "ベンチプレス"),
        ("ぷれべん", "ベンチプレス"),
        ("かーる", "懸垂"),
    ])
    func 含まない文字や順の違う文字は当たらない(query: String, name: String) {
        #expect(!ExerciseSearch.matches(query, name: name))
    }

    @Test(arguments: [
        ("足", "足"), ("あし", "足"), ("ashi", "足"), ("うで", "腕"), ("背中", "背中"), ("せなか", "背中"),
        ("legs", "Legs"), ("leg", "Legs"),
    ])
    func 部位の名前でも当たる(query: String, part: String) {
        #expect(ExerciseSearch.matches(query, partKeys: ExerciseSearch.keys(for: part)))
    }

    @Test(arguments: [("あ", "足"), ("せ", "背中"), ("胸", "足"), ("", "足"), ("le", "Legs")])
    func 部位の名前の一部や違う部位では当たらない(query: String, part: String) {
        #expect(!ExerciseSearch.matches(query, partKeys: ExerciseSearch.keys(for: part)))
    }

    @Test func 空や空白だけの検索はすべてに当たる() {
        #expect(ExerciseSearch.matches("", name: "ベンチプレス"))
        #expect(ExerciseSearch.matches("  ", name: "懸垂"))
    }
}

struct CardSizeTests {
    @Test func 呼び名をずらす前に選んだ表示を同じ見た目で読む() {
        #expect(CardSize(rawValue: "large") == .medium)
        #expect(CardSize(rawValue: "medium") == .small)
        #expect(CardSize(rawValue: "small") == .extraSmall)
        #expect(CardSize(rawValue: "list") == .list)
    }

    @Test func 設定の選択肢にすべての表示が1つずつ並ぶ() {
        #expect(CardSize.cards + [.list] == CardSize.allCases)
    }
}

struct CardRowsTests {
    @Test func 同じ大きさは1行に入るだけ並べる() {
        #expect(CardRows.pack(Array(repeating: 4, count: 7)) == [0..<3, 3..<6, 6..<7])
        #expect(CardRows.pack(Array(repeating: 6, count: 3)) == [0..<2, 2..<3])
        #expect(CardRows.pack(Array(repeating: 3, count: 8)) == [0..<4, 4..<8])
    }

    @Test func 大きさが混ざると入らないカードを次の行に送る() {
        // 中(6)+小(4) の後に小(4)は入らない。極小(3)+極小(3)+中(6) はちょうど入る
        #expect(CardRows.pack([6, 4, 4, 3, 3, 6]) == [0..<2, 2..<5, 5..<6])
        #expect(CardRows.pack([3, 3, 6, 4]) == [0..<3, 3..<4])
    }

    @Test func カードが無ければ行も無い() {
        #expect(CardRows.pack([]).isEmpty)
    }
}
