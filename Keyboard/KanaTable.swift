import Foundation

enum FlickDirection { case center, left, up, right, down }

struct FlickKey {
    let label: String
    let chars: [FlickDirection: String]

    /// `s` lists characters in the order center, left, up, right, down; a shorter string leaves the rest empty.
    init(_ label: String, _ s: String) {
        self.label = label
        var map: [FlickDirection: String] = [:]
        for (dir, ch) in zip([FlickDirection.center, .left, .up, .right, .down], s) {
            map[dir] = String(ch)
        }
        chars = map
    }
}

enum KanaTable {
    // かな
    static let a = FlickKey("あ", "あいうえお")
    static let ka = FlickKey("か", "かきくけこ")
    static let sa = FlickKey("さ", "さしすせそ")
    static let ta = FlickKey("た", "たちつてと")
    static let na = FlickKey("な", "なにぬねの")
    static let ha = FlickKey("は", "はひふへほ")
    static let ma = FlickKey("ま", "まみむめも")
    static let ya = FlickKey("や", "や「ゆ」よ")
    static let ra = FlickKey("ら", "らりるれろ")
    static let wa = FlickKey("わ", "わをんー")
    static let punct = FlickKey("、。?!", "、。？！…")

    // 数字
    static let n1 = FlickKey("1", "1☆♪→")
    static let n2 = FlickKey("2", "2¥$€")
    static let n3 = FlickKey("3", "3%°#")
    static let n4 = FlickKey("4", "4○*・")
    static let n5 = FlickKey("5", "5+×÷")
    static let n6 = FlickKey("6", "6<=>")
    static let n7 = FlickKey("7", "7「」:")
    static let n8 = FlickKey("8", "8〒々〆")
    static let n9 = FlickKey("9", "9^|\\")
    static let n0 = FlickKey("0", "0〜…_")
    static let paren = FlickKey("()[]", "()[]")
    static let numPunct = FlickKey(".,-/", ".,-/")

    static let flickThreshold: CGFloat = 18

    static func direction(dx: CGFloat, dy: CGFloat) -> FlickDirection {
        if (dx * dx + dy * dy).squareRoot() < flickThreshold { return .center }
        if abs(dx) > abs(dy) { return dx < 0 ? .left : .right }
        return dy < 0 ? .up : .down
    }

    /// ゛゜大⇔小 key: each group cycles to the next form and wraps around (か→が→か, は→ば→ぱ→は, つ→っ→づ→つ).
    private static let cycleGroups = [
        "かが", "きぎ", "くぐ", "けげ", "こご",
        "さざ", "しじ", "すず", "せぜ", "そぞ",
        "ただ", "ちぢ", "つっづ", "てで", "とど",
        "はばぱ", "ひびぴ", "ふぶぷ", "へべぺ", "ほぼぽ",
        "あぁ", "いぃ", "うぅゔ", "えぇ", "おぉ",
        "やゃ", "ゆゅ", "よょ", "わゎ",
    ]

    private static let cycleMap: [Character: Character] = {
        var map: [Character: Character] = [:]
        for group in cycleGroups {
            let chars = Array(group)
            for (i, c) in chars.enumerated() { map[c] = chars[(i + 1) % chars.count] }
        }
        return map
    }()

    static func cycle(_ c: Character) -> Character? { cycleMap[c] }
}
