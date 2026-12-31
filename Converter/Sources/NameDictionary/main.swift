// Builds the extra name dictionary (user.*) from Mozc's open-source dictionary: people and place names that the
// default dictionary lacks, e.g. 日下部.
//   swift run --package-path Converter NameDictionary <charID.chid> <output directory> <mozc dictionaryNN.txt>...
import Converter
import Foundation

let args = CommandLine.arguments
let output = URL(fileURLWithPath: args[2], isDirectory: true)

/// Mozc part of speech -> converter part of speech, and value = base + slope * cost.
/// Base and slope were fitted on the ~51,000 names that both dictionaries contain.
let kinds: [Int: (cid: Int, base: Float, slope: Float)] = [
    1921: (CIDData.人名一般.cid, -7.19, -0.00141),
    1922: (CIDData.人名名.cid, -5.63, -0.00142),
    1923: (CIDData.人名姓.cid, -4.40, -0.00156),
    1924: (CIDData.地名一般.cid, -6.05, -0.00129),
]
/// Mozc right part of speech -> converter part of speech, for entries whose end differs from their start:
/// 中央区 (place + suffix). Left out on purpose: surname + given name (36,000 famous people), which made ordinary full names
/// worse (a celebrity's spelling won), and surname + title (鈴木さん), which hides the surname from ChoiceMemory.
func right(_ id: Int) -> Int? {
    switch id {
    case 1949...1998: 1298  // general suffix
    case 2011...2018: 1300  // counter
    case 2019...2027: 1303  // suffix of a place name
    default: nil
    }
}
let maxCost: Float = 8000  // rarer entries are mostly noise
let penalty: Float = -1.5  // keeps the added names from breaking up ordinary sentences

func katakana(_ s: some StringProtocol) -> String {
    String(String.UnicodeScalarView(s.unicodeScalars.map { ("ぁ"..."ゖ").contains($0) ? UnicodeScalar($0.value + 0x60)! : $0 }))
}

/// One-character given names (誠, 茂, 健) turned up inside ordinary words of a sentence: 不逮捕特権 became 不逮捕特健.
/// They go into a list of their own, which KeyboardConverter uses for short readings only. The default dictionary values
/// the one-character names it has (眞, 茂) about 2 above the formula.
var givenNames: [String] = []
var entries: [DicdataElement] = []
for path in args.dropFirst(3) {
    for line in try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n") {
        let f = line.split(separator: "\t")
        guard f.count >= 5, let id = Int(f[1]), let kind = kinds[id], let end = f[1] == f[2] ? kind.cid : Int(f[2]).flatMap(right), let cost = Float(f[3]), cost <= maxCost,
              f[4].unicodeScalars.contains(where: { $0.properties.isIdeographic }) else { continue }
        if f[4].count == 1 {
            if f[1] == f[2], id == 1922, cost <= 5000 { givenNames.append("\(katakana(f[0]))\t\(f[4])\t\(kind.base + kind.slope * cost + 2)") }
            continue
        }
        entries.append(.init(word: String(f[4]), ruby: katakana(f[0]), lcid: kind.cid, rcid: end, mid: MIDData.一般.mid, value: PValue(kind.base + kind.slope * cost + penalty)))
    }
}
precondition(entries.contains { $0.word == "日下部" && $0.ruby == "クサカベ" }, "expected name missing")
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
try DictionaryBuilder.exportDictionary(
    entries: entries, to: output, baseName: "user", shardByFirstCharacter: false, charIDFileURL: URL(fileURLWithPath: args[1])
)
try Set(givenNames).sorted().joined(separator: "\n").write(to: output.appendingPathComponent("given.tsv"), atomically: true, encoding: .utf8)
print("NameDictionary: \(entries.count) entries, \(givenNames.count) one-character given names")
