// CI check (macOS): the neural model loads and beats the plain dictionary. A model that fails to load is
// otherwise silent and makes conversion worse.  swift run --package-path Converter NeuralCheck <model.gguf> <name dictionary>
import Converter
import Foundation

let model = URL(fileURLWithPath: CommandLine.arguments[1])
let converter = KeyboardConverter()
let dir = FileManager.default.temporaryDirectory
let names = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)

@MainActor func convert(_ kana: String, choices: ChoiceMemory? = nil) -> String {
    var text = ComposingText()
    text.insertAtCursorPosition(kana, inputStyle: .direct)
    let result = converter.candidates(for: text, options: .init(
        requireJapanesePrediction: true, requireEnglishPrediction: false, keyboardLanguage: .ja_JP,
        learningType: .nothing, memoryDirectoryURL: dir, sharedContainerURL: names,
        textReplacer: .withDefaultEmojiDictionary(), specialCandidateProviders: nil,
        zenzaiMode: .on(weight: model, inferenceLimit: 3, personalizationMode: nil,
                        versionDependentMode: .v3(.init(leftSideContext: "", maxLeftSideContextLength: 20))),
        metadata: nil
    ), choices: choices)
    converter.stopComposition()
    return result.first?.text ?? ""
}

for (kana, expected) in [
    ("はしをつかってたべる", "箸を使って食べる"),
    ("このじしょはあつい", "この辞書は厚い"),
    ("くさかべ", "日下部"), ("くさかべさん", "日下部さん"), ("すずき", "鈴木"), ("ふじさん", "富士山"), ("かめら", "カメラ"),
    ("しりょうをてんぷしましたのでごかくにんおねがいします", "資料を添付しましたのでご確認お願いします"),
] {
    let actual = convert(kana)
    print(actual, "|", converter.main.zenzStatus)
    fflush(nil)  // keep the output when a check traps
    precondition(converter.main.zenzStatus == "load \(model.absoluteString)", "neural model did not load")
    precondition(actual == expected, "expected \(expected)")
}
// What the user picked once comes first the next time, also inside a sentence, survives a restart, and can be forgotten.
let store = dir.appendingPathComponent("choices-\(UUID()).json")
var choices = ChoiceMemory(url: store)
func candidate(_ word: String, _ ruby: String, cid: Int) -> Candidate {
    Candidate(text: word, value: 0, composingCount: .surfaceCount(ruby.count), lastMid: MIDData.一般.mid,
              data: [DicdataElement(word: word, ruby: ruby, cid: cid, mid: MIDData.一般.mid, value: -5)])
}
let bridge = candidate("橋", "ハシ", cid: CIDData.一般名詞.cid), saito = candidate("斉藤", "サイトウ", cid: CIDData.人名姓.cid)
choices.remember(bridge, over: nil, for: "はし")
choices.remember(saito, over: nil, for: "さいとう")
choices = ChoiceMemory(url: store)
precondition(choices["はし"] == "橋")
precondition(convert("さいとう", choices: choices) == "斉藤")
precondition(convert("さいとうさんにれんらくしました", choices: choices) == "斉藤さんに連絡しました")
precondition(convert("はしをつかってたべる", choices: choices) == "箸を使って食べる")  // another word, not another spelling
choices.forget(bridge, for: "はし")
precondition(ChoiceMemory(url: store)["はし"] == nil && choices["さいとう"] == "斉藤")
print("NeuralCheck OK")
