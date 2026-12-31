import SwiftUI

/// Page opened by the 記号 key: tabs of symbols, kaomoji and emoji. Tapping an item types it.
struct SymbolPage: View {
    let backLabel: String
    let onInput: (String) -> Void
    let onBack: () -> Void
    let onDelete: () -> Void

    @State private var tab = 0

    private static func split(_ s: String) -> [String] { s.map { String($0) } }

    static let tabs: [(title: String, columns: Int, items: [String])] = [
        ("記号", 8, split("、。，．・：；？！ー〜…‥「」『』（）［］【】〈〉《》｛｝“”‘’＋－±×÷＝≠＜＞≦≧∞∴♂♀°′″℃￥＄％＃＆＊＠§☆★○●◎◇◆□■△▲▽▼※〒→←↑↓♪")),
        ("ABC記号", 8, split("!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~")),
        ("顔文字", 3, [
            "(^^)", "(^_^)", "(*^^*)", "(^o^)", "(^_^;)", "(T_T)", "(>_<)", "(；＿；)",
            "(´・ω・｀)", "(・∀・)", "(＾▽＾)", "m(_ _)m", "(￣▽￣)", "(・_・;)", "┐(´д｀)┌",
            "(≧▽≦)", "(^^ゞ)", "＼(^o^)／", "(*_*)", "(｀・ω・´)", "(・ω・)", "ヽ(・∀・)ﾉ", "(；´Д｀)", "orz",
        ]),
        ("絵文字", 8, split("😀😂🤣😊😍🥰😘😎🤔😅😭😢😡😱😴🙄🥺😇🤗🤩👍👎👏🙏🙌💪👀✌️👌🤝❤️🧡💛💚💙💜🖤💔💯✨🔥🎉🎂🎁⭐🌸🍀☀️🌙⛄☔🍣🍜🍺☕🍰🐶🐱🐼🚗✈️🏠📱💻📷⏰📝✅❌⚠️❓❗💤💦")),
    ]

    var body: some View {
        let current = Self.tabs[tab]
        VStack(spacing: KeyboardView.spacing) {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: current.columns), spacing: 4) {
                    ForEach(current.items.indices, id: \.self) { i in
                        Text(current.items[i])
                            .font(.system(size: current.columns == 3 ? 16 : 22))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Palette.key))
                            .foregroundColor(Palette.text)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                Feedback.key()
                                onInput(current.items[i])
                            }
                            .accessibilityAddTraits(.isKeyboardKey)
                    }
                }
            }
            .id(tab) // start each tab at the top
            HStack(spacing: KeyboardView.spacing) {
                ActionKey(label: backLabel, fontSize: 16, action: onBack)
                ForEach(Self.tabs.indices, id: \.self) { i in
                    ActionKey(label: Self.tabs[i].title, isFunction: i != tab, accent: i == tab, fontSize: 13) { tab = i }
                }
                ActionKey(label: "⌫", repeats: true, feedback: Feedback.delete, action: onDelete)
            }
            .frame(height: 44)
        }
    }
}
