import Testing
@testable import WeightAlbum

struct NumberInputTests {
    @Test func 重さとRPEの欄は数字と最初のドット1つだけを残す() {
        #expect(NumberInput.decimal("102.5") == "102.5")
        #expect(NumberInput.decimal("8a.5") == "8.5")
        #expect(NumberInput.decimal("1.2.3") == "1.23")
        #expect(NumberInput.decimal("-8+") == "8")
        #expect(NumberInput.decimal("8,5") == "85")
    }

    @Test func 回数とRIRの欄は数字だけを残す() {
        #expect(NumberInput.integer("10") == "10")
        #expect(NumberInput.integer("1.5") == "15")
        #expect(NumberInput.integer("2+") == "2")
        #expect(NumberInput.integer("abc") == "")
    }

    @Test func 欄ごとの最大の桁数を超えた数字は落とす() {
        // 重さは整数 3 桁・小数 2 桁
        #expect(NumberInput.weight("999.99", unit: .kg) == "999.99")
        #expect(NumberInput.weight("1234", unit: .kg) == "123")
        #expect(NumberInput.weight("102.255", unit: .kg) == "102.25")
        #expect(NumberInput.weight("095.5", unit: .kg) == "095.5")
        // 回数は 2 桁
        #expect(NumberInput.reps("99") == "99")
        #expect(NumberInput.reps("100") == "10")
        // RPE は整数 2 桁・小数 1 桁
        #expect(NumberInput.rpe("10") == "10")
        #expect(NumberInput.rpe("100") == "10")
        #expect(NumberInput.rpe("7.55") == "7.5")
        // RIR は 2 桁
        #expect(NumberInput.rir("12") == "12")
        #expect(NumberInput.rir("123") == "12")
    }

    @Test func 全角の数字とドットは半角にして残す() {
        #expect(NumberInput.decimal("１０２．５") == "102.5")
        #expect(NumberInput.integer("１０") == "10")
    }

    @Test func 重さは整数部を打ち切ると点が入り_小数部を打ち切ると次の欄へ移る() {
        // 整数 3・小数 1。95kg は「095」と打つ
        #expect(NumberInput.fixedDigits(old: "09", new: "095", integer: 3, fraction: 1) == ("095.", false))
        #expect(NumberInput.fixedDigits(old: "095.", new: "095.5", integer: 3, fraction: 1) == ("095.5", true))
        #expect(NumberInput.fixedDigits(old: "0", new: "09", integer: 3, fraction: 1) == ("09", false))
        // 小数 2 桁は 2 桁打つまで移らない
        #expect(NumberInput.fixedDigits(old: "102.", new: "102.2", integer: 3, fraction: 2) == ("102.2", false))
        #expect(NumberInput.fixedDigits(old: "102.2", new: "102.25", integer: 3, fraction: 2) == ("102.25", true))
        // 小数なしなら、整数部を打ち切った時点で移る
        #expect(NumberInput.fixedDigits(old: "18", new: "180", integer: 3, fraction: 0) == ("180", true))
    }

    @Test func 整数部を打ち切る前に自分で点を打てば小数部に入る() {
        #expect(NumberInput.fixedDigits(old: "7", new: "7.", integer: 2, fraction: 1) == ("7.", false))
        #expect(NumberInput.fixedDigits(old: "7.", new: "7.5", integer: 2, fraction: 1) == ("7.5", true))
    }

    @Test func 消したときや描き直したときは点も足さず移らない() {
        // 「.」を消しても、もう一度足さない
        #expect(NumberInput.fixedDigits(old: "095.", new: "095", integer: 3, fraction: 1) == ("095", false))
        #expect(NumberInput.fixedDigits(old: "095.5", new: "095.", integer: 3, fraction: 1) == ("095.", false))
        #expect(NumberInput.fixedDigits(old: "180", new: "180", integer: 3, fraction: 0) == ("180", false))
    }

    @Test func 回数は桁を打ち切ると次の欄へ移る() {
        #expect(NumberInput.fixedDigits(old: "0", new: "08", integer: 2, fraction: 0) == ("08", true))
        #expect(NumberInput.fixedDigits(old: "", new: "0", integer: 2, fraction: 0) == ("0", false))
    }

    @Test func 点が自動で入る前に届いた数字は小数部に回す() {
        #expect(NumberInput.weightInsertingDot(old: "09", new: "0975", integer: 3, unit: .kg) == "097.5")
        #expect(NumberInput.weightInsertingDot(old: "097.", new: "0975", integer: 3, unit: .kg) == "097.5")
        #expect(NumberInput.weightInsertingDot(old: "4", new: "475", integer: 2, unit: .kg) == "47.5")
        #expect(NumberInput.weightInsertingDot(old: "47.", new: "475", integer: 2, unit: .kg) == "47.5")
        // 1 つずつ打ったときと、「.」を消したときは変えない
        #expect(NumberInput.weightInsertingDot(old: "09", new: "097", integer: 3, unit: .kg) == "097")
        #expect(NumberInput.weightInsertingDot(old: "097.", new: "097.5", integer: 3, unit: .kg) == "097.5")
        #expect(NumberInput.weightInsertingDot(old: "47.", new: "47", integer: 2, unit: .kg) == "47")
        // 自分で「.」を消してから打った 3 桁目は、整数部に残す
        #expect(NumberInput.weightInsertingDot(old: "10", new: "100", integer: 2, unit: .kg) == "100")
        // 整数部の最大の桁数を超えた数字は、小数部に回す
        #expect(NumberInput.weightInsertingDot(old: "097", new: "0975", integer: 3, unit: .kg) == "097.5")
        // 「.」が入って次の欄へ移るのは、1 つずつ打ったときと同じ
        #expect(NumberInput.fixedDigits(old: "09", new: "097.5", integer: 3, fraction: 1) == ("097.5", true))
        #expect(NumberInput.fixedDigits(old: "097.", new: "097.5", integer: 3, fraction: 1) == ("097.5", true))
    }

    @Test func 次の欄へ移るまでに残っている桁を出す() {
        // 整数 3 桁・小数 1 桁
        #expect(NumberInput.remainingDigits("", integer: 3, fraction: 1) == ("000", ".0"))
        #expect(NumberInput.remainingDigits("80", integer: 3, fraction: 1) == ("0", ".0"))
        #expect(NumberInput.remainingDigits("095.", integer: 3, fraction: 1) == ("", "0"))
        #expect(NumberInput.remainingDigits("095.5", integer: 3, fraction: 1) == ("", ""))
        // 自分で「.」を打ったら、整数部の残りは数えない
        #expect(NumberInput.remainingDigits("7.", integer: 3, fraction: 1) == ("", "0"))
        // 規定より多く打ってあっても、残りは無いものとして扱う
        #expect(NumberInput.remainingDigits("102.25", integer: 3, fraction: 1) == ("", ""))
        // 小数なしの重さと回数
        #expect(NumberInput.remainingDigits("1", integer: 3, fraction: 0) == ("00", ""))
        #expect(NumberInput.remainingDigits("08", integer: 2, fraction: 0) == ("", ""))
    }

    @Test func 設定の見本は桁数に合わせて打つ文字と値を出す() {
        #expect(NumberInput.weightExample(integer: 3, fraction: 1) == ("0975", "97.5"))
        #expect(NumberInput.weightExample(integer: 2, fraction: 0) == ("47", "47"))
        #expect(NumberInput.weightExample(integer: 3, fraction: 2) == ("09725", "97.25"))
        #expect(NumberInput.repsExample(digits: 2) == ("08", "8"))
        #expect(NumberInput.repsExample(digits: 3) == ("010", "10"))
    }
}
