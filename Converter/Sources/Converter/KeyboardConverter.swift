public import KanaKanjiConverterModuleWithDefaultDictionary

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

    public init() {
        store = DicdataStore.withDefaultDictionary()
        main = KanaKanjiConverter(dicdataStore: store)
        plain = KanaKanjiConverter(dicdataStore: store)
        // The dictionary has さん and 様 as titles but these only as ordinary nouns, so 牧野先生 lost to 巻の先生.
        // Not for `main`: in whole sentences they did harm.
        plain.importDynamicUserDictionary(Self.titles.map { ruby, word in
            DicdataElement(word: word, ruby: ruby, cid: 1302, mid: MIDData.一般.mid, value: -4.5)
        })
    }

    public func candidates(for text: ComposingText, options: ConvertRequestOptions, choices: ChoiceMemory? = nil) -> [Candidate] {
        let reading = text.convertTarget
        // While typing, the model keeps what it settled on for the shorter reading (さく 佐久 → さくら 佐倉). A short reading
        // is converted from scratch instead.
        if options.zenzaiMode != .off, reading.count <= Self.freshLimit { main.stopComposition() }
        let neural = options.zenzaiMode != .off
        let results = neural && reading.count > Self.neuralLimit ? dictionaryOnly(text, options) : main.requestCandidates(text, options: options).mainResults
        let extra = neural && (2...Self.plainLimit).contains(reading.count) ? dictionaryOnly(text, options) : []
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
