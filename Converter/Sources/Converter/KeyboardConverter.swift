public import Foundation
public import KanaKanjiConverterModuleWithDefaultDictionary

/// The neural model's file and the text before the cursor, from which it picks homophones.
public struct NeuralModel: Sendable {
    let url: URL
    let leftContext: String
    public init(url: URL, leftContext: String = "") {
        self.url = url
        self.leftContext = leftContext
    }

    /// Settings recommended by azooKey for iPhone 15 Pro and later.
    fileprivate func mode(inferenceLimit: Int = 3) -> ConvertRequestOptions.ZenzaiMode {
        .on(weight: url, inferenceLimit: inferenceLimit, personalizationMode: nil,
            versionDependentMode: .v3(.init(leftSideContext: leftContext, maxLeftSideContextLength: 20)))
    }
}

/// The conversion exactly as the keyboard shows it. The app and the benchmark share this code, so what is measured is
/// what the user gets. Not thread-safe.
public final class KeyboardConverter {
    /// Neural conversion, learning and next-word predictions.
    public let main: KanaKanjiConverter
    /// Dictionary only. The neural converter builds just two or three whole candidates, so for names (林誠, 林真琴, 林信)
    /// the common spelling was often missing from the list. It shares the loaded dictionary with `main`.
    private let plain: KanaKanjiConverter
    private let store: DicdataStore
    /// Longer readings are sentences: there the dictionary's own candidates are worse than the model's.
    private static let plainLimit = 12
    /// The model takes 512 tokens at once (left context + reading + conversion, up to three for a rare character) and the
    /// converter crashes beyond that, so a longer reading is converted by the dictionary alone.
    private static let neuralLimit = 100
    /// Up to this length the model starts over at every key.
    private static let freshLimit = 5

    private static let titles = [
        ("センセイ", "先生"), ("シャチョウ", "社長"), ("ブチョウ", "部長"), ("カチョウ", "課長"), ("テンチョウ", "店長"),
        ("カイチョウ", "会長"), ("カカリチョウ", "係長"), ("キョウジュ", "教授"), ("カントク", "監督"), ("センシュ", "選手"),
    ]

    /// `names`: the directory made by NameDictionary.
    public init(names: URL) {
        store = DicdataStore.withDefaultDictionary()
        main = KanaKanjiConverter(dicdataStore: store)
        plain = KanaKanjiConverter(dicdataStore: store)
        // The dictionary has さん and 様 as titles but these only as ordinary nouns, so 牧野先生 lost to 巻の先生.
        // Not for `main`: in whole sentences they did harm.
        let titles = Self.titles.map { ruby, word in
            DicdataElement(word: word, ruby: ruby, cid: 1302, mid: MIDData.一般.mid, value: -4.5)
        }
        let list = (try? String(contentsOf: names.appendingPathComponent("given.tsv"), encoding: .utf8)) ?? ""
        let given = list.split(separator: "\n").compactMap { line -> DicdataElement? in
            let f = line.split(separator: "\t")
            guard f.count == 3, let value = Float(f[2]) else { return nil }
            return DicdataElement(word: String(f[1]), ruby: String(f[0]), cid: CIDData.人名名.cid, mid: MIDData.一般.mid, value: PValue(value))
        }
        plain.importDynamicUserDictionary(titles + given)
    }

    /// `options` holds everything but the neural model; without `neural` the dictionary converts alone.
    public func candidates(
        for text: ComposingText, options: ConvertRequestOptions, neural: NeuralModel?, choices: ChoiceMemory? = nil
    ) -> [Candidate] {
        let reading = text.convertTarget
        var options = options
        options.zenzaiMode = neural?.mode() ?? .off
        // While typing, the model keeps what it settled on for the shorter reading (さく 佐久 → さくら 佐倉). A short reading
        // is converted from scratch instead.
        if let neural, reading.count <= Self.freshLimit { startOver(neural, options) }
        let results = neural != nil && reading.count > Self.neuralLimit
            ? dictionaryOnly(text, options) : main.requestCandidates(text, options: options).mainResults
        let extra = neural != nil && (2...Self.plainLimit).contains(reading.count) ? dictionaryOnly(text, options) : []
        let preferred = choices?[reading]
        var ordered = orderedCandidates(results, dictionary: extra, reading: reading, preferred: preferred) { [store] word in
            Float(store.getCCValue(CIDData.BOS.cid, word.lcid) + word.value() + store.getCCValue(word.rcid, CIDData.EOS.cid))
        }
        // Spellings picked before go into new sentences too; the original stays second.
        if let first = ordered.first, first.text != preferred, let own = choices?.applied(to: first) {
            ordered.removeAll { $0.text == own.text }
            ordered.insert(own, at: 0)
        }
        return ordered
    }

    /// Makes the model forget the previous reading. `stopComposition()` would do it too, but it also allocates the model's
    /// working memory anew, which is too much for every key. Converting something unrelated without running the model
    /// leaves nothing to carry over.
    private func startOver(_ neural: NeuralModel, _ options: ConvertRequestOptions) {
        var options = options
        options.zenzaiMode = neural.mode(inferenceLimit: 0)
        options.requireJapanesePrediction = false
        var unrelated = ComposingText()
        unrelated.insertAtCursorPosition("・", inputStyle: .direct)
        _ = main.requestCandidates(unrelated, options: options)
    }

    private func dictionaryOnly(_ text: ComposingText, _ options: ConvertRequestOptions) -> [Candidate] {
        var options = options
        options.zenzaiMode = .off
        options.needTypoCorrection = false
        options.requireJapanesePrediction = false
        options.learningType = .nothing
        return plain.requestCandidates(text, options: options).mainResults
    }

    public func stopComposition() {
        main.stopComposition()
        plain.stopComposition()
    }
}
