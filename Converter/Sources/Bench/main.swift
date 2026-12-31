// Scores the converter with the keyboard's own settings and candidate order.
//   Bench <model.gguf> <name dictionary> <Bench directory> [set]...      (a word list is a JSON array of {query, answer})
// TYPED=1 converts after every kana, as on the phone, and also prints how long each key takes.
import Converter
import Foundation

struct Item: Decodable { let query: String; let answer: [String]; let left_context: String?; let picked: [String]? }

let args = CommandLine.arguments
let model = URL(fileURLWithPath: args[1])
let names = URL(fileURLWithPath: args[2], isDirectory: true)
let bench = URL(fileURLWithPath: args[3], isDirectory: true)
let sets = args.count > 4 ? Array(args[4...]) : ["surname", "surname2", "rare", "san", "fullname", "fullname2", "namesent", "place", "word", "word2", "daily",
     "new-chat", "new-work", "new-fullname", "new-place", "new-long", "judge-place", "judge-surname", "learned", "judge-learned", "ajimee"]
let converter = KeyboardConverter()
let typed = ProcessInfo.processInfo.environment["TYPED"] != nil
/// Milliseconds per conversion.
var times: [Double] = []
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
    // "picked": the user chose this conversion for this reading earlier (set `learned`).
    let memory = dir.appendingPathComponent("bench-\(UUID())", isDirectory: true)
    var choices: ChoiceMemory?
    if item.picked != nil {
        try! FileManager.default.createDirectory(at: memory, withIntermediateDirectories: true)
        choices = ChoiceMemory(url: memory.appendingPathComponent("choices.json"))
    }
    defer { if item.picked != nil { try? FileManager.default.removeItem(at: memory) } }
    let options = ConvertRequestOptions(
        requireJapanesePrediction: true, requireEnglishPrediction: false, keyboardLanguage: .ja_JP,
        learningType: item.picked == nil ? .nothing : .inputAndOutput, memoryDirectoryURL: memory, sharedContainerURL: names,
        textReplacer: .withDefaultEmojiDictionary(), specialCandidateProviders: nil,
        zenzaiMode: .on(weight: model, inferenceLimit: 3, personalizationMode: nil,
                        versionDependentMode: .v3(.init(leftSideContext: item.left_context, maxLeftSideContextLength: 20))),
        metadata: nil
    )
    if let picked = item.picked {
        var text = ComposingText()
        text.insertAtCursorPosition(picked[0], inputStyle: .direct)
        let offered = converter.candidates(for: text, options: options)
        if let candidate = offered.first(where: { $0.text == picked[1] }) {
            if ProcessInfo.processInfo.environment["NO_CHOICES"] == nil { choices!.remember(candidate, over: offered[0], for: picked[0]) }
            converter.main.updateLearningData(candidate)
            converter.main.commitUpdateLearningData()
        } else {
            print("not offered:", picked, offered.prefix(5).map(\.text))
        }
        converter.stopComposition()
    }
    var text = ComposingText()
    var out: [Candidate] = []
    for part in typed ? item.query.map(String.init) : [item.query] {
        text.insertAtCursorPosition(part, inputStyle: .direct)
        let start = Date()
        out = converter.candidates(for: text, options: options, choices: choices)
        times.append(Date().timeIntervalSince(start) * 1000)
    }
    converter.stopComposition()
    let status = converter.main.zenzStatus
    precondition(status == "load \(model.absoluteString)", "neural model did not load: \(status)")
    return out.map(\.text)
}

func percent(_ n: Int, _ total: Int) -> String {
    total == 0 ? "-" : "\(Double((Double(n) / Double(total) * 1000).rounded()) / 10)%"
}

/// Memory that belongs to this process alone (the model file itself is mapped and not counted), in MB. Linux only.
func ownMemory() -> Int {
    let status = (try? String(contentsOfFile: "/proc/self/status", encoding: .utf8)) ?? ""
    return status.split(separator: "\n").first { $0.hasPrefix("RssAnon") }.flatMap { Int($0.filter(\.isNumber)) }.map { $0 / 1024 } ?? 0
}

// "stress <keys>": random kana, ⌫, ◀▶ and commits without waiting for a finished word, then one very long reading.
if sets.first == "stress" {
    var random = SystemRandomNumberGenerator()
    let kana = Array("あいうえおかきくけこさしすせそたちつてとなにぬねのはひふへほまみむめもやゆよらりるれろわをんがぎぐげござじずぜぞだでどばびぶべぼゃゅょっー、。")
    let options = ConvertRequestOptions(
        requireJapanesePrediction: true, requireEnglishPrediction: false, keyboardLanguage: .ja_JP,
        learningType: .nothing, memoryDirectoryURL: dir, sharedContainerURL: names,
        textReplacer: .withDefaultEmojiDictionary(), specialCandidateProviders: nil,
        zenzaiMode: .on(weight: model, inferenceLimit: 3, personalizationMode: nil,
                        versionDependentMode: .v3(.init(leftSideContext: "", maxLeftSideContextLength: 20))),
        metadata: nil
    )
    var text = ComposingText()
    func run() -> Int {
        let start = Date()
        _ = converter.candidates(for: text.prefixToCursorPosition(), options: options)
        return Int(Date().timeIntervalSince(start) * 1000)
    }
    print("start: \(ownMemory()) MB")
    var slowest = 0
    let keys = sets.count > 1 ? Int(sets[1])! : 1000
    for i in 1...keys {
        switch Int.random(in: 0..<20, using: &random) {
        case 0..<13: text.insertAtCursorPosition(String(kana.randomElement(using: &random)!), inputStyle: .direct)
        case 13..<16: text.deleteBackwardFromCursorPosition(count: 1)
        case 16, 17: _ = text.moveCursorFromCursorPosition(count: -1)
        case 18: _ = text.moveCursorFromCursorPosition(count: 1)
        default:
            if text.convertTarget.count > 20 { text = ComposingText(); converter.stopComposition() }
        }
        slowest = max(slowest, run())
        if i % (keys / 5) == 0 { print("\(i) keys: \(ownMemory()) MB, slowest \(slowest) ms"); fflush(nil) }
    }
    text = ComposingText()
    converter.stopComposition()
    let sentence = "きょうはあめがふっていたのでいえでほんをよんでいましたがゆうがたにははれたのでさんぽにいきました"
    while text.convertTarget.count < 400 {
        text.insertAtCursorPosition(sentence, inputStyle: .direct)
        print("\(text.convertTarget.count) kana: \(run()) ms, \(ownMemory()) MB, \(converter.candidates(for: text, options: options).first?.text.suffix(12) ?? "-")")
        fflush(nil)
    }
    exit(0)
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
times.sort()
@MainActor func at(_ q: Double) -> Int { Int(times[min(times.count - 1, Int(Double(times.count) * q))]) }
print("\nms per conversion: median \(at(0.5)), 95% \(at(0.95)), 99% \(at(0.99)), max \(at(1)), n \(times.count)")
print("\nMISSES\n" + misses.joined(separator: "\n"))
