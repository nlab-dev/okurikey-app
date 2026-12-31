public import KanaKanjiConverterModuleWithDefaultDictionary

/// Final order of the candidate list: the best conversion first, then the dictionary's other whole conversions near the top.
/// `reading` is the hiragana being converted; `preferred` is what the user picked for it last time; `dictionary` is what
/// the dictionary alone gives for the same reading; `likelihood` is a word's score as a phrase of its own.
public func orderedCandidates(
    _ results: [Candidate], dictionary: [Candidate] = [], reading: String, preferred: String? = nil,
    likelihood: (DicdataElement) -> Float
) -> [Candidate] {
    // What the user picked before may be in the dictionary's list only.
    let known = Set(results.map(\.text)), added = dictionary.filter { $0.rubyCount == reading.count && !known.contains($0.text) }
    let own = added.filter { $0.text == preferred }
    // One spelling can be several words: こと is above all the "thing" of 食べること, but also a rare noun. A spelling
    // counts as its most common word. The converter also offers every reading as it is, in both kana, as a made-up
    // proper noun with a fixed score; those are not words (a ward in kana would beat its kanji).
    var words: [String: [DicdataElement]] = [:]
    for c in results + dictionary where c.rubyCount == reading.count && c.data.count == 1 {
        if !isKana(c.text) || c.data[0].lcid != CIDData.固有名詞.cid { words[c.text, default: []].append(c.data[0]) }
    }
    var results = bestFirst(results + own, words: words, reading: reading, preferred: preferred) + added.filter { $0.text != preferred }
    if results.first?.text != preferred, let i = dictionaryPick(
        over: results.first, dictionary, reading: reading, likelihood: { (words[$0] ?? []).map(likelihood).max() })
        .flatMap({ pick in results.firstIndex { $0.text == pick.text } }) {
        results.insert(results.remove(at: i), at: 0)
    }

    // The model's list has two or three whole conversions; fill the places after its second one from the dictionary.
    let shown = Set(results.prefix(2).map(\.text))
    let extra = dictionary.filter { $0.rubyCount == reading.count && !shown.contains($0.text) }.prefix(3)
    let texts = Set(extra.map(\.text))
    results.removeAll { texts.contains($0.text) }
    results.insert(contentsOf: extra, at: min(2, results.count))
    return results
}

/// Two kinds of readings where the dictionary knows better than the model.
private func dictionaryPick(
    over top: Candidate?, _ dictionary: [Candidate], reading: String, likelihood: (String) -> Float?
) -> Candidate? {
    guard let top else { return nil }
    let exact = dictionary.filter { $0.rubyCount == reading.count }
    // 丸山系, なかのちゃん: the dictionary reads a person's name, the model does not.
    if let name = exact.first, isName(name), !isName(top) { return name }
    // 買わ over 川, 産ま over 馬: the model may pick a verb form that cannot stand alone. When the reading is one word,
    // the dictionary's statistics, which include how well a word ends a phrase, overrule it if the gap is large.
    // The same goes for words that are nearly always written in hiragana (こと, ところ).
    guard top.data.count == 1, !isKana(top.text), let topLikelihood = likelihood(top.text) else { return nil }
    return exact.filter { $0.data.count == 1 && (!isKana($0.text) || $0.text == reading) }
        .compactMap { c in likelihood(c.text).map { (candidate: c, likelihood: $0) } }
        .max { $0.likelihood < $1.likelihood }
        .flatMap { $0.likelihood > topLikelihood + 2.5 ? $0.candidate : nil }
}

/// The neural model is strong on sentences but, for a bare word, tends to leave it in kana (スズキ over 鈴木, はる over 春).
private func bestFirst(_ results: [Candidate], words: [String: [DicdataElement]], reading: String, preferred: String?) -> [Candidate] {
    var results = results
    func isExact(_ c: Candidate) -> Bool { c.rubyCount == reading.count }
    func moveToFront(_ i: Int) { results.insert(results.remove(at: i), at: 0) }

    if let preferred, let i = results.firstIndex(where: { isExact($0) && $0.text == preferred }) {
        moveToFront(i)
        return results
    }

    // The conversion itself comes before completions (はる → 春の): space picks the first candidate.
    guard let exact = results.firstIndex(where: isExact) else { return results }
    moveToFront(exact)
    let top = results[0]

    // 日下部 + 山 → 日下部さん. 富士山 is one dictionary word, so it is left alone.
    if top.data.count > 1, top.data.last?.word == "山", top.data.last?.ruby == "サン",
       let i = results.firstIndex(where: { isExact($0) && $0.text == top.text.dropLast() + "さん" }) {
        moveToFront(i)
        return results
    }

    guard reading.count > 1, isKana(top.text) else { return results }
    let topWord = words[top.text]?.max { $0.value() < $1.value() }
    let topScore = max(topWord.map { Float($0.value()) } ?? -.infinity, top.data.reduce(0) { $0 + Float($1.value()) })
    // Pronouns, dependent nouns (こと, とき, もの: 1306-1315) and interjections (はい: 3) are normally written in kana.
    let isKanaWord = topWord.map { $0.lcid == 3 || (1306...1315).contains($0.lcid) } ?? false
    let nouns = [CIDData.一般名詞.cid, 1298]  // 1298: verbal nouns (連絡, 確認)
    let names = [CIDData.人名一般.cid, CIDData.人名姓.cid, CIDData.人名名.cid, CIDData.地名一般.cid]
    /// How much rarer a kanji word may be than the plain hiragana and still win.
    func margin(_ c: Candidate) -> Float {
        let cid = c.data[0].lcid
        return top.text == reading && !isKanaWord && (nouns.contains(cid) || (names.contains(cid) && c.text.count > 1)) ? 2.5 : 0
    }
    let best = results.indices.filter { i in
        let c = results[i]
        return isExact(c) && c.data.count == 1 && !isKana(c.text) && Float(c.data[0].value()) > topScore - margin(c)
    }.max { results[$0].data[0].value() < results[$1].data[0].value() }
    if let best { moveToFront(best) }
    return results
}

/// Surname in kanji + given name (林誠) or title (中野ちゃん).
private func isName(_ c: Candidate) -> Bool {
    c.data.count == 2 && c.data[0].lcid == CIDData.人名姓.cid && !isKana(c.data[0].word)
        && [CIDData.人名名.cid, 1302].contains(c.data[1].lcid)
}

private func isKana(_ text: String) -> Bool {
    text.unicodeScalars.allSatisfy { ("ぁ"..."ヿ").contains($0) }
}
