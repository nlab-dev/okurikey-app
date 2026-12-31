// CI check (macOS): the neural model loads and beats the plain dictionary. A model that fails to load is
// otherwise silent and makes conversion worse.  swift run --package-path Converter NeuralCheck <model.gguf> <name dictionary>
import Converter
import Foundation

let model = URL(fileURLWithPath: CommandLine.arguments[1])
let converter = KanaKanjiConverter.withDefaultDictionary()
let dir = FileManager.default.temporaryDirectory
let names = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)

@MainActor func convert(_ kana: String, preferred: String? = nil) -> String {
    var text = ComposingText()
    text.insertAtCursorPosition(kana, inputStyle: .direct)
    let result = converter.requestCandidates(text, options: .init(
        requireJapanesePrediction: true, requireEnglishPrediction: false, keyboardLanguage: .ja_JP,
        learningType: .nothing, memoryDirectoryURL: dir, sharedContainerURL: names,
        textReplacer: .withDefaultEmojiDictionary(), specialCandidateProviders: nil,
        zenzaiMode: .on(weight: model, inferenceLimit: 3, personalizationMode: nil,
                        versionDependentMode: .v3(.init(leftSideContext: "", maxLeftSideContextLength: 20))),
        metadata: nil
    ))
    converter.stopComposition()
    return orderedCandidates(result.mainResults, reading: kana, preferred: preferred).first?.text ?? ""
}

for (kana, expected) in [
    ("はしをつかってたべる", "箸を使って食べる"),
    ("このじしょはあつい", "この辞書は厚い"),
    ("くさかべ", "日下部"), ("くさかべさん", "日下部さん"), ("すずき", "鈴木"), ("ふじさん", "富士山"), ("かめら", "カメラ"),
    ("しりょうをてんぷしましたのでごかくにんおねがいします", "資料を添付しましたのでご確認お願いします"),
] {
    let actual = convert(kana)
    print(actual, "|", converter.zenzStatus)
    fflush(nil)  // keep the output when a check traps
    precondition(converter.zenzStatus == "load \(model.absoluteString)", "neural model did not load")
    precondition(actual == expected, "expected \(expected)")
}
// What the user picked once comes first the next time, survives a restart, and can be forgotten.
let store = dir.appendingPathComponent("choices-\(UUID()).json")
var choices = ChoiceMemory(url: store)
choices.remember("橋", for: "はし")
choices.remember("箸", for: "はし")
precondition(ChoiceMemory(url: store)["はし"] == "箸")
precondition(convert("くさかべ", preferred: "草壁") == "草壁")
choices.forget("はし")
precondition(ChoiceMemory(url: store)["はし"] == nil)
print("NeuralCheck OK")
