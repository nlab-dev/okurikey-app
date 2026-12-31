public import KanaKanjiConverterModuleWithDefaultDictionary

/// Final order of the candidate list. The neural model is strong on sentences but, for a bare word, tends to leave
/// it in kana (スズキ over 鈴木, はる over 春). `reading` is the hiragana being converted; `preferred` is what the user
/// picked for it last time.
public func orderedCandidates(_ results: [Candidate], reading: String, preferred: String? = nil) -> [Candidate] {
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
    func score(_ c: Candidate) -> Float { c.data.reduce(0) { $0 + Float($1.value()) } }
    let nouns = [CIDData.一般名詞.cid, 1298]  // 1298: verbal nouns (連絡, 確認)
    let names = [CIDData.人名一般.cid, CIDData.人名姓.cid, CIDData.人名名.cid, CIDData.地名一般.cid]
    /// How much rarer a kanji word may be than the plain hiragana and still win.
    func margin(_ c: Candidate) -> Float {
        let cid = c.data[0].lcid
        return top.text == reading && (nouns.contains(cid) || (names.contains(cid) && c.text.count > 1)) ? 2.5 : 0
    }
    let best = results.indices.filter { i in
        let c = results[i]
        return isExact(c) && c.data.count == 1 && !isKana(c.text) && score(c) > score(top) - margin(c)
    }.max { score(results[$0]) < score(results[$1]) }
    if let best { moveToFront(best) }
    return results
}

private func isKana(_ text: String) -> Bool {
    text.unicodeScalars.allSatisfy { ("ぁ"..."ヿ").contains($0) }
}
