import AudioToolbox
import Converter
import SwiftUI
import UIKit

enum KeyboardMode { case kana, english, number, symbol }

/// Full-size pages that temporarily replace the keys.
enum Panel { case candidates, settings }

/// Gboard-style 12-key layout (かな):
///   123  あ か さ ⌫
///   ◀    た な は ▶
///   記号 ま や ら 空白
///   あa1 ゛゜ わ 、。 ⏎
/// 数字 keeps the same frame and swaps the middle keys; 英字 is QWERTY (QwertyKeys).
struct KeyboardView: View {
    @ObservedObject var engine: InputEngine
    /// Tells the controller the keyboard height whenever the key size setting changes.
    let onHeightChange: (CGFloat) -> Void

    @State private var mode: KeyboardMode = .kana
    /// Where the symbol page and the 123 key return to.
    @State private var typingMode: KeyboardMode = .kana
    @State private var shift: Shift = .off
    @State private var panel: Panel?
    @AppStorage(Settings.keyHeightKey) private var keyHeight: Double = 52

    static let spacing: CGFloat = 6
    static let candidateBarHeight: CGFloat = 44

    static func totalHeight(keyHeight: CGFloat) -> CGFloat {
        candidateBarHeight + keyHeight * 4 + spacing * 5
    }

    var body: some View {
        VStack(spacing: 0) {
            CandidateBar(
                engine: engine,
                isExpanded: panel == .candidates,
                onToggleExpand: { panel = panel == .candidates ? nil : .candidates },
                onSettings: { panel = panel == .settings ? nil : .settings }
            )
            .frame(height: Self.candidateBarHeight)
            Group {
                switch panel {
                case .candidates:
                    CandidateGrid(engine: engine) { panel = nil }
                case .settings:
                    SettingsPage(engine: engine) { panel = nil }
                case nil:
                    switch mode {
                    case .symbol:
                        SymbolPage(
                            backLabel: Self.label(for: typingMode),
                            onInput: engine.insertDirect,
                            onBack: { mode = typingMode },
                            onDelete: engine.backspace
                        )
                    case .english:
                        QwertyKeys(
                            engine: engine,
                            shift: $shift,
                            returnLabel: returnLabel,
                            onModeCycle: { switchMode(to: Self.next(after: mode)) },
                            onSymbol: { switchMode(to: .symbol) }
                        )
                    default:
                        keys
                    }
                }
            }
            .padding(Self.spacing)
            .frame(height: CGFloat(keyHeight) * 4 + Self.spacing * 5)
        }
        .background(Palette.background)
        .onAppear { onHeightChange(Self.totalHeight(keyHeight: CGFloat(keyHeight))) }
        .onChange(of: keyHeight) { onHeightChange(Self.totalHeight(keyHeight: CGFloat($0))) }
        .onChange(of: engine.candidates.isEmpty) { empty in
            if empty && panel == .candidates { panel = nil }
        }
    }

    /// ⏎ shows what it will do: 確定 while composing, otherwise the text field's return key.
    private var returnLabel: String {
        if engine.isComposing { return "確定" }
        switch engine.returnKeyType {
        case .search, .google, .yahoo: return "検索"
        case .send: return "送信"
        case .go: return "開く"
        case .done: return "完了"
        case .next: return "次へ"
        case .join: return "参加"
        case .route: return "経路"
        case .continue: return "続ける"
        default: return "改行"
        }
    }

    private var keys: some View {
        let rows = Self.flickRows(for: mode)
        return VStack(spacing: Self.spacing) {
            HStack(spacing: Self.spacing) {
                ActionKey(label: mode == .number ? Self.label(for: typingMode) : "123", fontSize: 16) {
                    switchMode(to: mode == .number ? typingMode : .number)
                }
                flickKeys(rows[0])
                ActionKey(label: "⌫", repeats: true, feedback: Feedback.delete) { engine.backspace() }
            }
            .zIndex(0)
            HStack(spacing: Self.spacing) {
                ActionKey(label: "◀", repeats: true) { engine.moveCursor(-1) }
                flickKeys(rows[1])
                ActionKey(label: "▶", repeats: true) { engine.moveCursor(1) }
            }
            .zIndex(1)
            HStack(spacing: Self.spacing) {
                ActionKey(label: "記号", fontSize: 16) { switchMode(to: .symbol) }
                flickKeys(rows[2])
                SpaceKey(label: "空白", isFunction: true, engine: engine) { engine.space() }
            }
            .zIndex(2)
            HStack(spacing: Self.spacing) {
                ActionKey(label: "あa1", fontSize: 16) { switchMode(to: Self.next(after: mode)) }
                switch mode {
                case .kana:
                    ActionKey(label: "゛゜大⇔小", isFunction: false, fontSize: 14) { engine.cycleModifier() }
                    flickKey(KanaTable.wa)
                    flickKey(KanaTable.punct, fontSize: 16)
                default:
                    flickKey(KanaTable.paren, fontSize: 16)
                    flickKey(KanaTable.n0)
                    flickKey(KanaTable.numPunct, fontSize: 16)
                }
                ActionKey(label: returnLabel, accent: true, fontSize: 16) { engine.enter() }
            }
            .zIndex(3)
        }
    }

    private func flickKeys(_ keys: [FlickKey]) -> some View {
        ForEach(keys.indices, id: \.self) { i in flickKey(keys[i]) }
    }

    private func flickKey(_ key: FlickKey, fontSize: CGFloat = 24) -> some View {
        FlickKeyView(key: key, fontSize: key.label.count > 3 ? 16 : fontSize) { s in
            // Only kana goes through conversion; numbers are typed as-is.
            if mode == .kana { engine.input(s) } else { engine.insertDirect(s) }
        }
    }

    private func switchMode(to newMode: KeyboardMode) {
        engine.commitRaw()
        if newMode == .kana || newMode == .english { typingMode = newMode }
        if shift == .once { shift = .off }
        mode = newMode
    }

    private static func next(after mode: KeyboardMode) -> KeyboardMode {
        switch mode {
        case .kana: return .english
        case .english: return .number
        default: return .kana
        }
    }

    private static func label(for mode: KeyboardMode) -> String {
        mode == .english ? "abc" : "あいう"
    }

    private static func flickRows(for mode: KeyboardMode) -> [[FlickKey]] {
        switch mode {
        case .number:
            return [[KanaTable.n1, KanaTable.n2, KanaTable.n3],
                    [KanaTable.n4, KanaTable.n5, KanaTable.n6],
                    [KanaTable.n7, KanaTable.n8, KanaTable.n9]]
        default:
            return [[KanaTable.a, KanaTable.ka, KanaTable.sa],
                    [KanaTable.ta, KanaTable.na, KanaTable.ha],
                    [KanaTable.ma, KanaTable.ya, KanaTable.ra]]
        }
    }
}

enum Palette {
    private static func dynamic(light: UIColor, dark: UIColor) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
    private static func rgb(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
    static let background = dynamic(light: rgb(0xE8EAED), dark: rgb(0x1B1B1F))
    static let key = dynamic(light: rgb(0xFFFFFF), dark: rgb(0x2E2F33))
    static let functionKey = dynamic(light: rgb(0xD3D6DB), dark: rgb(0x3C3D44))
    static let pressed = dynamic(light: rgb(0xBDC1C6), dark: rgb(0x55565E))
    static let accent = dynamic(light: rgb(0xC2D7F5), dark: rgb(0x3D4A63))
    static let bubble = dynamic(light: rgb(0xFFFFFF), dark: rgb(0x4A4B53))
    static let text = Color(UIColor.label)
}

/// Key-press vibration and click sound. iOS only lets a keyboard use these when Full Access is allowed;
/// without it the calls do nothing. Each can be turned off on the ⚙ page.
enum Feedback {
    private static let haptic = UIImpactFeedbackGenerator(style: .light)
    static func key() { play(1104) }
    static func delete() { play(1155) }
    static func modifier() { play(1156) }
    private static func play(_ sound: SystemSoundID) {
        if Settings.haptics { haptic.impactOccurred() }
        if Settings.sound { AudioServicesPlaySystemSound(sound) }
    }
}

struct FlickKeyView: View {
    let key: FlickKey
    var isFunction = false
    var fontSize: CGFloat = 24
    let onInput: (String) -> Void

    @State private var direction: FlickDirection?

    var body: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(direction != nil ? Palette.pressed : (isFunction ? Palette.functionKey : Palette.key))
            .overlay(Text(key.label).font(.system(size: fontSize)))
            .overlay(guide)
            .overlay(alignment: .top) { bubble }
            .foregroundColor(Palette.text)
            .contentShape(Rectangle())
            .zIndex(direction != nil ? 1 : 0)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged {
                        if direction == nil { Feedback.key() }
                        direction = KanaTable.direction(dx: $0.translation.width, dy: $0.translation.height)
                    }
                    .onEnded { value in
                        let dir = KanaTable.direction(dx: value.translation.width, dy: value.translation.height)
                        direction = nil
                        if let s = key.chars[dir] { onInput(s) }
                    }
            )
            .accessibilityLabel(key.label)
            .accessibilityAddTraits(.isKeyboardKey)
    }

    /// The character that will be typed, shown above the finger so the thumb does not hide it.
    @ViewBuilder private var bubble: some View {
        if let dir = direction, let s = key.chars[dir] {
            Text(s)
                .font(.system(size: 30, weight: .medium))
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(RoundedRectangle(cornerRadius: 10).fill(Palette.bubble).shadow(radius: 2))
                .offset(y: -48)
                .allowsHitTesting(false)
        }
    }

    /// While pressed, show the four flick characters at the key's edges.
    @ViewBuilder private var guide: some View {
        if direction != nil {
            let small = Font.system(size: 11)
            VStack(spacing: 0) {
                Text(key.chars[.up] ?? " ").font(small)
                HStack {
                    Text(key.chars[.left] ?? " ").font(small)
                    Spacer()
                    Text(key.chars[.right] ?? " ").font(small)
                }
                Spacer(minLength: 0)
                Text(key.chars[.down] ?? " ").font(small)
            }
            .padding(3)
            .foregroundColor(.secondary)
        }
    }
}

struct ActionKey: View {
    let label: String
    let isFunction: Bool
    let accent: Bool
    let strong: Bool
    let fontSize: CGFloat
    let repeats: Bool
    let feedback: () -> Void
    let onHold: (() -> Void)?
    let action: () -> Void

    @State private var pressed = false
    @StateObject private var repeater = Repeater()

    /// `strong`: inverted colors, for a key that stays switched on. `onHold` replaces `action` when the key is held.
    init(label: String, isFunction: Bool = true, accent: Bool = false, strong: Bool = false, fontSize: CGFloat = 20, repeats: Bool = false,
         feedback: @escaping () -> Void = Feedback.modifier, onHold: (() -> Void)? = nil, action: @escaping () -> Void) {
        self.label = label
        self.isFunction = isFunction
        self.accent = accent
        self.strong = strong
        self.fontSize = fontSize
        self.repeats = repeats
        self.feedback = feedback
        self.onHold = onHold
        self.action = action
    }

    var body: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(strong ? Palette.text : (pressed ? Palette.pressed : (accent ? Palette.accent : (isFunction ? Palette.functionKey : Palette.key))))
            .overlay(Text(label).font(.system(size: fontSize)).minimumScaleFactor(0.5).lineLimit(1).padding(.horizontal, 2)
                .foregroundColor(strong ? Palette.background : Palette.text))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !pressed else { return }
                        pressed = true
                        feedback()
                        if repeats { repeater.start(action) }
                        if let onHold { repeater.startHold { feedback(); onHold() } }
                    }
                    .onEnded { _ in
                        pressed = false
                        repeater.stop()
                        if !repeats && !repeater.held { action() }
                    }
            )
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isKeyboardKey)
    }
}

/// Tap: space (or next candidate). Slide left/right: move the cursor one character per step.
struct SpaceKey: View {
    let label: String
    let isFunction: Bool
    @ObservedObject var engine: InputEngine
    let onTap: () -> Void

    @State private var pressed = false
    @State private var dragging = false
    @State private var lastStep = 0
    private static let stepWidth: CGFloat = 12

    var body: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(pressed ? Palette.pressed : (isFunction ? Palette.functionKey : Palette.key))
            .overlay(Text(dragging ? "◀  ▶" : label).font(.system(size: 16)))
            .foregroundColor(Palette.text)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !pressed {
                            pressed = true
                            Feedback.modifier()
                        }
                        let step = Int(value.translation.width / Self.stepWidth)
                        guard step != lastStep else { return }
                        dragging = true
                        let delta = step - lastStep
                        for _ in 0..<abs(delta) { engine.moveCursor(delta > 0 ? 1 : -1) }
                        lastStep = step
                    }
                    .onEnded { _ in
                        if !dragging { onTap() }
                        pressed = false
                        dragging = false
                        lastStep = 0
                    }
            )
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isKeyboardKey)
    }
}

/// Fires once on press, then repeats while held (⌫ ◀ ▶); or fires once when held (⇧).
final class Repeater: ObservableObject {
    private var timer: Timer?
    private(set) var held = false

    func startHold(_ action: @escaping () -> Void) {
        held = false
        timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            self?.held = true
            action()
        }
    }

    func start(_ action: @escaping () -> Void) {
        action()
        timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            self?.timer = Timer.scheduledTimer(withTimeInterval: 0.07, repeats: true) { _ in action() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }
}

/// Conversion candidates while composing, next-word predictions after a commit,
/// otherwise 📋 paste and ⚙ settings.
struct CandidateBar: View {
    @ObservedObject var engine: InputEngine
    let isExpanded: Bool
    let onToggleExpand: () -> Void
    let onSettings: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        if let target = engine.forgetTarget {
                            Text("「\(target.text)」を忘れますか？")
                                .font(.system(size: 16))
                                .foregroundColor(Palette.text)
                                .lineLimit(1)
                                .padding(.horizontal, 12)
                            cell("忘れる", selected: true) { engine.forget(target) }
                            cell("やめる", selected: false) { engine.forgetTarget = nil }
                        } else if !engine.candidates.isEmpty {
                            ForEach(Array(engine.candidates.enumerated()), id: \.offset) { i, candidate in
                                cell(candidate.text, selected: i == engine.selectedIndex) { engine.select(candidate) }
                                    .onLongPressGesture { engine.forgetTarget = candidate }
                                    .accessibilityAction(named: "学習を忘れる") { engine.forgetTarget = candidate }
                                    .id(i)
                            }
                        } else if !engine.predictions.isEmpty {
                            ForEach(Array(engine.predictions.enumerated()), id: \.offset) { _, prediction in
                                cell(prediction.text, selected: false) { engine.selectPrediction(prediction) }
                            }
                        } else if engine.hasFullAccess {
                            cell("📋 貼り付け", selected: false) { engine.paste() }
                        }
                    }
                }
                .onChange(of: engine.selectedIndex) { index in
                    if let index { withAnimation { reader.scrollTo(index, anchor: .center) } }
                }
            }
            if !engine.candidates.isEmpty {
                barButton(isExpanded ? "▲" : "▼", label: isExpanded ? "候補を閉じる" : "候補をすべて表示", action: onToggleExpand)
            } else if engine.predictions.isEmpty {
                barButton("⚙", label: "設定", action: onSettings)
            }
        }
    }

    private func cell(_ text: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Text(text)
            .font(.system(size: 18))
            .foregroundColor(Palette.text)
            .padding(.horizontal, 12)
            .frame(height: KeyboardView.candidateBarHeight)
            .background(selected ? Palette.accent : Color.clear)
            .contentShape(Rectangle())
            .onTapGesture {
                Feedback.key()
                action()
            }
            .accessibilityAddTraits(.isButton)
    }

    private func barButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Text(symbol)
            .font(.system(size: 18))
            .foregroundColor(Palette.text)
            .frame(width: 44, height: KeyboardView.candidateBarHeight)
            .contentShape(Rectangle())
            .onTapGesture {
                Feedback.modifier()
                action()
            }
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
    }
}

/// ▼ in the candidate bar: every candidate in a grid.
struct CandidateGrid: View {
    @ObservedObject var engine: InputEngine
    let onClose: () -> Void

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 4)], spacing: 4) {
                ForEach(Array(engine.candidates.enumerated()), id: \.offset) { i, candidate in
                    Text(candidate.text)
                        .font(.system(size: 18))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.horizontal, 6)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(RoundedRectangle(cornerRadius: 6).fill(i == engine.selectedIndex ? Palette.accent : Palette.key))
                        .foregroundColor(Palette.text)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            Feedback.key()
                            engine.select(candidate)
                            onClose()
                        }
                        .onLongPressGesture {
                            engine.forgetTarget = candidate
                            onClose()
                        }
                        .accessibilityAddTraits(.isButton)
                }
            }
        }
    }
}

/// ⚙ in the candidate bar. Stored in the keyboard's own UserDefaults (no App Group needed).
struct SettingsPage: View {
    @ObservedObject var engine: InputEngine
    let onClose: () -> Void

    @AppStorage(Settings.hapticsKey) private var haptics = true
    @AppStorage(Settings.soundKey) private var sound = true
    @AppStorage(Settings.fullWidthSpaceKey) private var fullWidthSpace = false
    @AppStorage(Settings.keyHeightKey) private var keyHeight: Double = 52
    @AppStorage(Settings.neuralKey) private var neural = true
    @State private var confirmingForget = false

    var body: some View {
        VStack(spacing: KeyboardView.spacing) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("高精度変換（重いときはオフ）", isOn: $neural)
                        .onChange(of: neural) { _ in engine.warmUp() }
                    if neural {
                        Text(engine.neuralLoaded.map { $0 ? "高精度変換：動作中" : "高精度変換：読み込めませんでした" } ?? "高精度変換：準備中")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                    Toggle("キーの振動", isOn: $haptics)
                    Toggle("キーの音", isOn: $sound)
                    Toggle("全角スペース（かな・数字）", isOn: $fullWidthSpace)
                    Text("キーの高さ").font(.subheadline)
                    Picker("キーの高さ", selection: $keyHeight) {
                        Text("小").tag(46.0)
                        Text("中").tag(52.0)
                        Text("大").tag(58.0)
                    }
                    .pickerStyle(.segmented)
                    Button(confirmingForget ? "もう一度押すと、覚えた変換をすべて消します" : "覚えた変換をすべて消す", role: .destructive) {
                        if confirmingForget { engine.forgetEverything() }
                        confirmingForget.toggle()
                    }
                    if !engine.hasFullAccess {
                        Text("振動・音・貼り付けを使うには、設定 → 一般 → キーボード → キーボード → OkuriKey →「フルアクセスを許可」をオンにしてください。")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.horizontal, 8)
            }
            .foregroundColor(Palette.text)
            ActionKey(label: "閉じる", fontSize: 16, action: onClose)
                .frame(height: 40)
        }
    }
}
