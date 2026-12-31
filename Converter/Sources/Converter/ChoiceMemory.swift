public import Foundation
public import KanaKanjiConverterModuleWithDefaultDictionary

/// Remembers which conversion the user picked instead of the first one, so it comes first the next time: for the same
/// reading, and for the same word inside another sentence.
/// The converter's own learning is only a hint that the neural model may overrule. Stored on the device only.
public struct ChoiceMemory: Sendable {
    /// `cid` is the word's part of speech; nil when the reading was more than one word.
    private struct Entry: Codable { let reading: String; let text: String; var cid: Int? }
    /// Oldest first.
    private var entries: [Entry]
    private let url: URL
    private static let limit = 2000

    public init(url: URL) {
        self.url = url
        entries = (try? JSONDecoder().decode([Entry].self, from: Data(contentsOf: url))) ?? []
    }

    public subscript(reading: String) -> String? { entries.last { $0.reading == reading }?.text }

    /// `first` is the candidate that was offered first; the words in which the two differ are remembered as well.
    public mutating func remember(_ picked: Candidate, over first: Candidate?, for reading: String) {
        add(Entry(reading: reading, text: picked.text, cid: picked.data.count == 1 ? picked.data[0].lcid : nil))
        let offered = first.map(Self.words) ?? [:]
        for (range, word) in Self.words(picked) where picked.data.count > 1 {
            guard let other = offered[range], other.word != word.word, Self.isSameWord(other.word, cid: other.lcid, word.word, cid: word.lcid) else { continue }
            add(Entry(reading: Self.hiragana(word.ruby), text: word.word, cid: word.lcid))
        }
        save()
    }

    /// The candidate with the user's own spellings put in, or nil when nothing changes.
    public func applied(to candidate: Candidate) -> Candidate? {
        // A candidate whose text is not simply its words (a template, a date) is left alone.
        guard !entries.isEmpty, candidate.data.map(\.word).joined() == candidate.text else { return nil }
        let data = candidate.data.map { respelled($0) ?? $0 }
        let text = data.map(\.word).joined()
        guard text != candidate.text else { return nil }
        return Candidate(text: text, value: candidate.value, composingCount: candidate.composingCount, lastMid: candidate.lastMid, data: data)
    }

    private func respelled(_ word: DicdataElement) -> DicdataElement? {
        let ruby = Array(Self.hiragana(word.ruby)), chars = Array(word.word)
        // The dictionary also has words with particles attached (友達と, は可愛い), so look inside those too.
        for before in 0...2 {
            for after in 0...3 where ruby.count - before - after >= 2 {
                let reading = String(ruby[before..<ruby.count - after])
                guard let entry = entries.last(where: { $0.reading == reading }), let cid = entry.cid else { continue }
                let whole = before + after == 0
                guard chars.count > before + after, whole || chars.prefix(before) == ruby.prefix(before) && chars.suffix(after) == ruby.suffix(after)
                else { continue }
                let core = String(chars[before..<chars.count - after])
                guard core != entry.text, Self.isSameWord(core, cid: before == 0 ? word.lcid : word.rcid, entry.text, cid: cid),
                      whole || !Self.kanji(core).isEmpty else { continue }
                return DicdataElement(word: String(chars.prefix(before)) + entry.text + String(chars.suffix(after)), ruby: word.ruby,
                                      lcid: word.lcid, rcid: word.rcid, mid: word.mid, value: word.value())
            }
        }
        return nil
    }

    /// Forgets the reading and the words in the candidate.
    public mutating func forget(_ candidate: Candidate, for reading: String?) {
        let words = Set(candidate.data.map { Self.hiragana($0.ruby) + "\t" + $0.word })
        entries.removeAll { ($0.reading == reading && $0.text == candidate.text) || words.contains($0.reading + "\t" + $0.text) }
        save()
    }

    public mutating func forgetAll() {
        entries = []
        save()
    }

    // MARK: -

    private mutating func add(_ entry: Entry) {
        entries.removeAll { $0.reading == entry.reading }
        entries.append(entry)
        entries.removeFirst(max(0, entries.count - Self.limit))
    }

    private func save() {
        try? JSONEncoder().encode(entries).write(to: url, options: .atomic)
    }

    /// Whether `b` is the user's other spelling of the word `a`: names (斎藤, 斉藤), or the same kanji with more or less kana (子供, 子ども; 下さい, ください).
    /// Homophones such as 橋 and 箸 are different words: which one is right depends on the sentence, so the model decides.
    private static func isSameWord(_ a: String, cid aCid: Int, _ b: String, cid bCid: Int) -> Bool {
        let names = CIDData.固有名詞.cid...CIDData.地名一般.cid  // people, organizations, places
        if names.contains(aCid) && names.contains(bCid) { return true }
        let (x, y) = (kanji(a), kanji(b))
        // Writing a word with fewer kanji is always possible; putting kanji in needs the same part of speech (こと, 事).
        guard y.isSubset(of: x) && y.count < x.count || aCid == bCid && (x.isSubset(of: y) || y.isSubset(of: x)) else { return false }
        // Fewer kanji must mean more kana (子供, 子ども). 風 and 風邪 are two words.
        func kana(_ text: String) -> Int { text.count { !$0.unicodeScalars.first!.properties.isIdeographic } }
        return x == y || (x.count < y.count) == (kana(a) > kana(b))
    }

    private static func kanji(_ text: String) -> Set<Character> {
        Set(text.filter { $0.unicodeScalars.first!.properties.isIdeographic })
    }

    /// Position in the reading -> word.
    private static func words(_ candidate: Candidate) -> [Range<Int>: DicdataElement] {
        var start = 0
        var words: [Range<Int>: DicdataElement] = [:]
        for word in candidate.data {
            words[start..<start + word.ruby.count] = word
            start += word.ruby.count
        }
        return words
    }

    private static func hiragana(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { ("ァ"..."ヶ").contains($0) ? UnicodeScalar($0.value - 0x60)! : $0 }))
    }
}
