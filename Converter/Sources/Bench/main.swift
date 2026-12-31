// Scores the converter with the keyboard's own settings and candidate order.
//   Bench <model.gguf> <name dictionary> <Bench directory> [set]...      (a word list is a JSON array of {query, answer})
import Converter
import Foundation

struct Item: Decodable { let query: String; let answer: [String]; let left_context: String? }

let args = CommandLine.arguments
let model = URL(fileURLWithPath: args[1])
let names = URL(fileURLWithPath: args[2], isDirectory: true)
let bench = URL(fileURLWithPath: args[3], isDirectory: true)
let sets = args.count > 4 ? Array(args[4...]) : ["surname", "rare", "san", "fullname", "namesent", "place", "word", "daily", "ajimee"]
let converter = KanaKanjiConverter.withDefaultDictionary()
let dir = FileManager.default.temporaryDirectory

/// "set \t reading" -> the stock keyboard's candidates.
var stock: [String: [String]] = [:]
for file in try FileManager.default.contentsOfDirectory(at: bench.appendingPathComponent("stock"), includingPropertiesForKeys: nil) {
    for line in try String(contentsOf: file, encoding: .utf8).split(separator: "\n") {
        let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        if f.count == 5, f[2] == f[3] { stock[f[1] + "\t" + f[2]] = f[4].split(separator: "|").map(String.init) }
    }
}

@MainActor func convert(_ item: Item) -> [String] {
    var text = ComposingText()
    text.insertAtCursorPosition(item.query, inputStyle: .direct)
    let result = converter.requestCandidates(text, options: .init(
        needTypoCorrection: true,  // the converter's default on iOS
        requireJapanesePrediction: true, requireEnglishPrediction: false, keyboardLanguage: .ja_JP,
        learningType: .nothing, memoryDirectoryURL: dir, sharedContainerURL: names,
        textReplacer: .withDefaultEmojiDictionary(), specialCandidateProviders: nil,
        zenzaiMode: .on(weight: model, inferenceLimit: 3, personalizationMode: nil,
                        versionDependentMode: .v3(.init(leftSideContext: item.left_context, maxLeftSideContextLength: 20))),
        metadata: nil
    ))
    converter.stopComposition()
    precondition(converter.zenzStatus == "load \(model.absoluteString)", "neural model did not load: \(converter.zenzStatus)")
    return orderedCandidates(result.mainResults, reading: item.query).map(\.text)
}

func percent(_ n: Int, _ total: Int) -> String {
    total == 0 ? "-" : "\(Double((Double(n) / Double(total) * 1000).rounded()) / 10)%"
}

print("set\tn\ttop1\ttop5\tms/item\t| vs stock: n\tstock top1\tours top1\tstock top5\tours top5")
var misses: [String] = []
for set in sets {
    let items = try JSONDecoder().decode([Item].self, from: Data(contentsOf: bench.appendingPathComponent("sets/\(set).json")))
    var top1 = 0, top5 = 0, both = 0, stock1 = 0, stock5 = 0, ours1 = 0, ours5 = 0
    let start = Date()
    for item in items {
        let out = convert(item)
        let first = out.first.map(item.answer.contains) ?? false
        let five = out.prefix(5).contains(where: item.answer.contains)
        if first { top1 += 1 }
        if five { top5 += 1 }
        let other = stock[set + "\t" + item.query]
        if let other {
            both += 1
            if first { ours1 += 1 }
            if five { ours5 += 1 }
            if let top = other.first, item.answer.contains(top) { stock1 += 1 }
            if other.prefix(5).contains(where: item.answer.contains) { stock5 += 1 }
        }
        if !first {
            misses.append("\(set)\t\(item.query)\twant \(item.answer[0])\tgot \(out.prefix(3).joined(separator: "|"))\tstock \(other?.prefix(3).joined(separator: "|") ?? "-")")
        }
    }
    let ms = Int(Date().timeIntervalSince(start) / Double(items.count) * 1000)
    print("\(set)\t\(items.count)\t\(percent(top1, items.count))\t\(percent(top5, items.count))\t\(ms)\t| \(both)\t\(percent(stock1, both))\t\(percent(ours1, both))\t\(percent(stock5, both))\t\(percent(ours5, both))")
    fflush(nil)
}
print("\nMISSES\n" + misses.joined(separator: "\n"))
