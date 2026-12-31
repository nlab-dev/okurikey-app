import SwiftUI

enum Shift { case off, once, lock }

/// English mode: PC-style QWERTY. Letters are typed as-is (no conversion).
struct QwertyKeys: View {
    @ObservedObject var engine: InputEngine
    /// Kept by KeyboardView, so caps lock survives a visit to the number and symbol pages.
    @Binding var shift: Shift
    let returnLabel: String
    let onModeCycle: () -> Void
    let onSymbol: () -> Void


    private static let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"].map { $0.map { String($0) } }

    var body: some View {
        GeometryReader { geo in
            let gap = KeyboardView.spacing
            let unit = (geo.size.width - gap * 9) / 10
            let side = (geo.size.width - unit * 7 - gap * 8) / 2
            VStack(spacing: gap) {
                HStack(spacing: gap) { letters(Self.rows[0], width: unit) }
                HStack(spacing: gap) { letters(Self.rows[1], width: unit) }
                HStack(spacing: gap) {
                    ActionKey(label: shiftLabel, accent: shift == .once, strong: shift == .lock, onHold: { shift = .lock }) { shift = nextShift }
                        .frame(width: side)
                    letters(Self.rows[2], width: unit)
                    ActionKey(label: "⌫", repeats: true, feedback: Feedback.delete) { engine.backspace() }
                        .frame(width: side)
                }
                HStack(spacing: gap) {
                    ActionKey(label: "あa1", fontSize: 16, action: onModeCycle).frame(width: side)
                    ActionKey(label: "記号", fontSize: 16, action: onSymbol).frame(width: unit * 1.3)
                    ActionKey(label: "◀", repeats: true) { engine.moveCursor(-1) }.frame(width: unit)
                    SpaceKey(label: "space", isFunction: false, engine: engine) { engine.space(halfWidth: true) }
                    ActionKey(label: "▶", repeats: true) { engine.moveCursor(1) }.frame(width: unit)
                    ActionKey(label: returnLabel, accent: true, fontSize: 16) { engine.enter() }.frame(width: side)
                }
            }
        }
    }

    /// ⇧ cycles: next letter only → caps lock → off. Holding it goes straight to caps lock.
    private var nextShift: Shift {
        switch shift {
        case .off: return .once
        case .once: return .lock
        case .lock: return .off
        }
    }

    private var shiftLabel: String {
        switch shift {
        case .off: return "⇧"
        case .once: return "⬆︎"
        case .lock: return "⇪"
        }
    }

    private func letters(_ keys: [String], width: CGFloat) -> some View {
        ForEach(keys, id: \.self) { key in
            let s = shift == .off ? key : key.uppercased()
            ActionKey(label: s, isFunction: false, fontSize: 22, feedback: Feedback.key) {
                engine.insertDirect(s)
                if shift == .once { shift = .off }
            }
            .frame(width: width)
        }
    }
}
