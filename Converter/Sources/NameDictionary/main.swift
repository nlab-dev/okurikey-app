// Builds the extra name dictionary (user.*) from Mozc's open-source dictionary: people and place names that the
// default dictionary lacks.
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
let maxCost: Float = 8000  // rarer entries are mostly noise
let penalty: Float = -1.5  // keeps the added names from breaking up ordinary sentences

func katakana(_ s: some StringProtocol) -> String {
    String(String.UnicodeScalarView(s.unicodeScalars.map { ("ぁ"..."ゖ").contains($0) ? UnicodeScalar($0.value + 0x60)! : $0 }))
}

var entries: [DicdataElement] = []
for path in args.dropFirst(3) {
    for line in try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n") {
        let f = line.split(separator: "\t")
        guard f.count >= 5, f[1] == f[2], let id = Int(f[1]), let kind = kinds[id], let cost = Float(f[3]), cost <= maxCost, f[4].count > 1,
              f[4].unicodeScalars.contains(where: { $0.properties.isIdeographic }) else { continue }
        entries.append(.init(word: String(f[4]), ruby: katakana(f[0]), cid: kind.cid, mid: MIDData.一般.mid, value: PValue(kind.base + kind.slope * cost + penalty)))
    }
}
precondition(entries.contains { $0.word == "日下部" && $0.ruby == "クサカベ" }, "expected name missing")
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
try DictionaryBuilder.exportDictionary(
    entries: entries, to: output, baseName: "user", shardByFirstCharacter: false, charIDFileURL: URL(fileURLWithPath: args[1])
)
print("NameDictionary: \(entries.count) entries")
