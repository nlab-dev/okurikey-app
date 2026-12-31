import Combine
import Converter
import Foundation
import os
import UIKit

/// Holds the text being composed (marked text) and talks to the kana-kanji converter.
/// The converter runs on a background serial queue so typing never waits for it.
final class InputEngine: ObservableObject {
    @Published private(set) var candidates: [Candidate] = []
    @Published private(set) var selectedIndex: Int?
    /// Next-word suggestions shown after a conversion is committed.
    @Published private(set) var predictions: [PostCompositionPredictionCandidate] = []
    @Published private(set) var returnKeyType: UIReturnKeyType = .default
    /// nil while loading or when switched off.
    @Published private(set) var neuralLoaded: Bool?
    @Published private var composing = ComposingText()
    /// A long-pressed candidate whose learning the user is asked to delete.
    @Published var forgetTarget: Candidate?

    weak var controller: UIInputViewController?
    private var proxy: UITextDocumentProxy? { controller?.textDocumentProxy }

    /// iOS makes a new keyboard for each app in the same process and may keep the old ones, so the parts that use much
    /// memory (dictionary, neural model) and what the user picked exist once per process.
    private static let sharedConverter = KeyboardConverter(names: names)
    private var converter: KeyboardConverter { Self.sharedConverter }
    /// The converter is not thread-safe: every converter call goes through this serial queue.
    private static let sharedQueue = DispatchQueue(label: "okurikey.converter", qos: .userInitiated)
    private var queue: DispatchQueue { Self.sharedQueue }
    /// Extra name dictionary.
    private static let names = Bundle.main.bundleURL.appendingPathComponent("Names", isDirectory: true)
    private let options: ConvertRequestOptions
    private static var sharedChoices = ChoiceMemory(url: learningDirectory.appendingPathComponent("choices.json"))
    private var choices: ChoiceMemory {
        get { Self.sharedChoices }
        set { Self.sharedChoices = newValue }
    }
    /// Text before the cursor when the composition started; the neural converter picks homophones from it.
    private var leftContext = ""

    /// Bumped on every change of the composing text; stale background results are dropped.
    private var generation = 0 {
        didSet {
            let value = generation
            latestGeneration.withLock { $0 = value }
        }
    }
    /// `generation` readable from the converter queue, so a backlog of outdated requests is skipped.
    private let latestGeneration = OSAllocatedUnfairLock(initialState: 0)
    private var candidatesGeneration = -1
    /// Last committed conversion, the base for next-word predictions.
    private var lastCommitted: Candidate?

    private static let learningDirectory: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("learning", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    init() {
        options = ConvertRequestOptions(
            N_best: 10,
            requireJapanesePrediction: true,
            requireEnglishPrediction: false,
            keyboardLanguage: .ja_JP,
            learningType: .inputAndOutput,
            memoryDirectoryURL: Self.learningDirectory,
            sharedContainerURL: Self.names,
            textReplacer: .withDefaultEmojiDictionary(),
            specialCandidateProviders: nil,
            metadata: .init(versionString: "OkuriKey 0.6")
        )
    }

    private static let neuralModel = Bundle.main.url(forResource: "zenz-v3.2-small", withExtension: "gguf")

    /// nil when switched off or when it did not load.
    private var neural: NeuralModel? {
        guard Settings.neural, neuralLoaded != false, let url = Self.neuralModel else { return nil }
        return NeuralModel(url: url, leftContext: leftContext)
    }

    var isComposing: Bool { !composing.isEmpty }
    var hasFullAccess: Bool { controller?.hasFullAccess ?? false }

    // MARK: - Lifecycle

    /// Counts one load per process, however often the keyboard appears before it is done.
    private static var loadStarted = false

    /// Load the dictionary in the background before the first key press.
    func warmUp() {
        // iOS kills a keyboard that uses too much memory. If that happened twice in a row while the neural model was
        // loading, switch it off so the keyboard stays usable; the user can turn it back on in ⚙. Once is not enough:
        // iOS may also end the keyboard at that moment because the user closed it.
        let defaults = UserDefaults.standard
        if defaults.integer(forKey: Settings.neuralUnfinishedLoadsKey) >= 2 {
            defaults.set(false, forKey: Settings.neuralKey)
            defaults.set(0, forKey: Settings.neuralUnfinishedLoadsKey)
        }
        neuralLoaded = nil
        let options = self.options, neural = self.neural
        if neural != nil, !Self.loadStarted {
            Self.loadStarted = true
            defaults.set(defaults.integer(forKey: Settings.neuralUnfinishedLoadsKey) + 1, forKey: Settings.neuralUnfinishedLoadsKey)
        }
        queue.async { [self] in
            var text = ComposingText()
            text.insertAtCursorPosition("あ", inputStyle: .direct)
            _ = converter.candidates(for: text, options: options, neural: neural)
            converter.stopComposition()
            defaults.set(0, forKey: Settings.neuralUnfinishedLoadsKey)
            guard neural != nil, let model = Self.neuralModel else { return }
            let loaded = converter.main.zenzStatus == "load \(model.absoluteString)"
            DispatchQueue.main.async { [self] in neuralLoaded = loaded }
        }
    }

    /// The iPhone's own user dictionary and shortcuts (設定 → 一般 → キーボード → ユーザ辞書).
    func loadUserDictionary() {
        controller?.requestSupplementaryLexicon { [weak self] lexicon in
            let words = lexicon.entries.map {
                let reading = $0.userInput.applyingTransform(.hiraganaToKatakana, reverse: false) ?? $0.userInput
                return DicdataElement(word: $0.documentText, ruby: reading, cid: CIDData.固有名詞.cid, mid: MIDData.一般.mid, value: -6)
            }
            self?.queue.async { self?.converter.main.importDynamicUserDictionary(words) }
        }
    }

    func updateReturnKey() {
        returnKeyType = proxy?.returnKeyType ?? .default
    }

    // MARK: - Key actions

    func input(_ s: String) {
        dismissPredictions()
        selectedIndex = nil
        if !isComposing {
            leftContext = proxy?.documentContextBeforeInput?.components(separatedBy: "\n").last ?? ""
        }
        composing.insertAtCursorPosition(s, inputStyle: .direct)
        refresh()
    }

    /// Text that skips conversion (English, numbers, symbols, paste).
    func insertDirect(_ s: String) {
        dismissPredictions()
        commitRaw()
        proxy?.insertText(s)
    }

    /// Needs Full Access; iOS may ask the user to allow pasting.
    func paste() {
        guard hasFullAccess, let s = UIPasteboard.general.string else { return }
        insertDirect(s)
    }

    func backspace() {
        guard isComposing else {
            dismissPredictions()
            proxy?.deleteBackward()
            return
        }
        if selectedIndex != nil {
            selectedIndex = nil
            updateMarkedText()
            return
        }
        composing.deleteBackwardFromCursorPosition(count: 1)
        refresh()
    }

    /// ◀ / ▶. While converting (a candidate is selected) it shrinks/extends the part being converted;
    /// while composing it moves inside the kana; otherwise it moves the cursor in the document.
    func moveCursor(_ delta: Int) {
        if isComposing {
            let converting = selectedIndex != nil
            _ = composing.moveCursorFromCursorPosition(count: delta)
            if converting && composing.convertTargetCursorPosition == 0 {
                _ = composing.moveCursorFromCursorPosition(count: 1)
            }
            selectedIndex = nil
            refresh()
            if converting {
                ensureCandidates()
                if !candidates.isEmpty { selectedIndex = 0 }
                updateMarkedText()
            }
            return
        }
        dismissPredictions()
        guard let proxy else { return }
        // adjustTextPosition counts UTF-16 units, so step over a whole character (emoji etc.).
        let ch = delta < 0 ? proxy.documentContextBeforeInput?.last : proxy.documentContextAfterInput?.first
        let step = ch.map { String($0).utf16.count } ?? 1
        proxy.adjustTextPosition(byCharacterOffset: delta < 0 ? -step : step)
    }

    /// `halfWidth`: QWERTY always types a half-width space.
    func space(halfWidth: Bool = false) {
        let blank = (!halfWidth && Settings.fullWidthSpace) ? "　" : " "
        guard isComposing else {
            insertDirect(blank)
            return
        }
        ensureCandidates()
        guard !candidates.isEmpty else {
            insertDirect(blank)
            return
        }
        selectedIndex = ((selectedIndex ?? -1) + 1) % candidates.count
        updateMarkedText()
    }

    func enter() {
        guard isComposing else {
            dismissPredictions()
            proxy?.insertText("\n")
            return
        }
        if let i = selectedIndex, candidates.indices.contains(i) {
            select(candidates[i])
        } else {
            commitRaw()
        }
    }

    /// ゛゜大⇔小: change the character just before the cursor.
    func cycleModifier() {
        if isComposing {
            guard let ch = composing.convertTargetBeforeCursor.last, let next = KanaTable.cycle(ch) else { return }
            selectedIndex = nil
            composing.deleteBackwardFromCursorPosition(count: 1)
            composing.insertAtCursorPosition(String(next), inputStyle: .direct)
            refresh()
        } else if let proxy, let ch = proxy.documentContextBeforeInput?.last, let next = KanaTable.cycle(ch) {
            dismissPredictions()
            proxy.deleteBackward()
            proxy.insertText(String(next))
        }
    }

    func select(_ candidate: Candidate) {
        // A tap on a list that no longer matches the kana would complete the wrong characters.
        guard let proxy, candidatesGeneration == generation else { return }
        proxy.setMarkedText(candidate.text, selectedRange: NSRange(location: candidate.text.utf16.count, length: 0))
        proxy.unmarkText()
        if candidate.text != candidates.first?.text, let reading = reading(of: candidate) {
            choices.remember(candidate, over: candidates.first, for: reading)
        }
        composing.prefixComplete(composingCount: candidate.composingCount)
        leftContext += candidate.text
        selectedIndex = nil
        queue.async { [self] in
            converter.main.setCompletedData(candidate)
            converter.main.updateLearningData(candidate)
        }
        if isComposing {
            refresh()
        } else {
            finishComposition()
            for case .moveCursor(let offset) in candidate.actions {
                proxy.adjustTextPosition(byCharacterOffset: offset)
            }
            requestPredictions(after: candidate)
        }
    }

    func selectPrediction(_ prediction: PostCompositionPredictionCandidate) {
        guard let proxy, let base = lastCommitted else { return }
        let joined = prediction.join(to: base)
        if joined.text.hasPrefix(base.text) {
            proxy.insertText(String(joined.text.dropFirst(base.text.count)))
        } else if proxy.documentContextBeforeInput?.hasSuffix(base.text) == true {
            // "replacement" predictions rewrite the word just committed.
            for _ in base.text { proxy.deleteBackward() }
            proxy.insertText(joined.text)
        } else {
            return
        }
        queue.async { [self] in
            converter.main.updateLearningData(base, with: prediction)
            converter.main.commitUpdateLearningData()
        }
        predictions = []
        if prediction.isTerminal {
            lastCommitted = nil
        } else {
            requestPredictions(after: joined)
        }
    }

    /// Commit whatever is composed as-is (kana). Also used when the keyboard goes away.
    func commitRaw() {
        guard isComposing else { return }
        proxy?.unmarkText()
        finishComposition()
    }

    /// Deletes what was learned about a candidate (long press → confirm).
    func forget(_ candidate: Candidate) {
        choices.forget(candidate, for: reading(of: candidate))
        queue.async { [self] in converter.main.forgetMemory(candidate) }
        forgetTarget = nil
        if isComposing { refresh() }
    }

    func forgetEverything() {
        choices.forgetAll()
        queue.async { [self] in converter.main.resetMemory() }
    }

    // MARK: - Internals

    /// The kana a candidate stands for; nil for completions, which cover more than what was typed.
    private func reading(of candidate: Candidate) -> String? {
        let kana = composing.convertTarget
        return candidate.rubyCount <= kana.count ? String(kana.prefix(candidate.rubyCount)) : nil
    }

    private func dismissPredictions() {
        guard lastCommitted != nil || !predictions.isEmpty else { return }
        lastCommitted = nil
        predictions = []
        generation += 1
    }

    private func requestPredictions(after base: Candidate) {
        lastCommitted = base
        let gen = generation
        let options = self.options
        queue.async { [self] in
            let results = converter.main.requestPostCompositionPredictionCandidates(leftSideCandidate: base, options: options)
            DispatchQueue.main.async { [self] in
                guard gen == generation, !isComposing else { return }
                predictions = Array(results.prefix(20))
            }
        }
    }

    private func finishComposition() {
        generation += 1
        composing.stopComposition()
        candidates = []
        forgetTarget = nil
        selectedIndex = nil
        candidatesGeneration = -1
        queue.async { [self] in
            converter.main.commitUpdateLearningData()
            converter.stopComposition()
        }
    }

    private func refresh() {
        guard isComposing else {
            proxy?.setMarkedText("", selectedRange: NSRange(location: 0, length: 0))
            proxy?.unmarkText()
            finishComposition()
            return
        }
        generation += 1
        updateMarkedText()
        // Like azooKey: convert the part before the cursor; the rest stays as kana.
        let gen = generation
        let target = composing.prefixToCursorPosition()
        let options = self.options, neural = self.neural, choices = self.choices
        queue.async { [self] in
            guard latestGeneration.withLock({ $0 }) == gen else { return }
            let result = Array(converter.candidates(for: target, options: options, neural: neural, choices: choices).prefix(60))
            DispatchQueue.main.async { [self] in
                guard gen == generation else { return }
                candidates = result
                candidatesGeneration = gen
            }
        }
    }

    /// Space / ◀▶ in conversion need the list for the current kana right now.
    private func ensureCandidates() {
        guard isComposing, candidatesGeneration != generation else { return }
        let target = composing.prefixToCursorPosition()
        let options = self.options, neural = self.neural, choices = self.choices
        candidates = queue.sync { Array(converter.candidates(for: target, options: options, neural: neural, choices: choices).prefix(60)) }
        candidatesGeneration = generation
    }

    private func updateMarkedText() {
        let text: String
        let cursor: Int
        if let i = selectedIndex, candidates.indices.contains(i) {
            let rest = String(composing.convertTarget.dropFirst(composing.convertTargetCursorPosition))
            text = candidates[i].text + rest
            cursor = candidates[i].text.utf16.count
        } else {
            text = composing.convertTarget
            cursor = String(composing.convertTargetBeforeCursor).utf16.count
        }
        proxy?.setMarkedText(text, selectedRange: NSRange(location: cursor, length: 0))
    }
}

/// Preferences changed from the ⚙ page inside the keyboard (stored in the keyboard's own defaults).
enum Settings {
    static let hapticsKey = "haptics"
    static let soundKey = "sound"
    static let fullWidthSpaceKey = "fullWidthSpace"
    static let keyHeightKey = "keyHeight"
    static let neuralKey = "neural"
    static let neuralUnfinishedLoadsKey = "neuralUnfinishedLoads"

    static var neural: Bool { UserDefaults.standard.object(forKey: neuralKey) as? Bool ?? true }
    static var haptics: Bool { UserDefaults.standard.object(forKey: hapticsKey) as? Bool ?? true }
    static var sound: Bool { UserDefaults.standard.object(forKey: soundKey) as? Bool ?? true }
    static var fullWidthSpace: Bool { UserDefaults.standard.bool(forKey: fullWidthSpaceKey) }
}
