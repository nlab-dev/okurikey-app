import XCTest

/// Types on OkuriKey itself (not the stock keyboard) in the simulator: the workflow installs the app, makes OkuriKey
/// the only keyboard, and then checks that it converts, survives fast mixed input, and is still the same process.
final class KeyboardTests: XCTestCase {
    private let app = XCUIApplication()
    private var frames: [String: CGRect] = [:]

    override func setUp() { continueAfterFailure = false }

    private func key(_ label: String) -> CGRect {
        if let f = frames[label] { return f }
        let element = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 20), "no key \(label)")
        frames[label] = element.frame
        return element.frame
    }

    private func point(_ p: CGPoint) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: p.x, dy: p.y))
    }

    private func tap(_ label: String) {
        let f = key(label)
        point(CGPoint(x: f.midX, y: f.midY)).tap()
    }

    private static let rows = ["あいうえお", "かきくけこ", "さしすせそ", "たちつてと", "なにぬねの", "はひふへほ", "まみむめも", "らりるれろ"]

    /// One kana: a tap or a flick on its row's key, then ゛゜ for voiced and small forms.
    private func type(_ kana: String) {
        for c in kana {
            if let (base, taps) = Self.marked[c] {
                type(String(base))
                for _ in 0..<taps { tap("゛゜大⇔小") }
                continue
            }
            var label = "", index = 0
            if let row = Self.rows.first(where: { $0.contains(c) }) {
                label = String(row.first!)
                index = Array(row).firstIndex(of: c)!
            } else if let i = Array("や ゆ よ").firstIndex(of: c) {
                (label, index) = ("や", i)
            } else if let i = Array("わをんー").firstIndex(of: c) {
                (label, index) = ("わ", i)
            }
            XCTAssertFalse(label.isEmpty, "cannot type \(c)")
            let f = key(label)
            let start = point(CGPoint(x: f.midX, y: f.midY))
            if index == 0 {
                start.tap()
            } else {
                let d = [(0, 0), (-40, 0), (0, -40), (40, 0), (0, 40)][index]
                start.press(forDuration: 0.01, thenDragTo: point(CGPoint(x: f.midX + CGFloat(d.0), y: f.midY + CGFloat(d.1))))
            }
        }
    }
    private static let marked: [Character: (Character, Int)] = [
        "が": ("か", 1), "ぎ": ("き", 1), "ぐ": ("く", 1), "げ": ("け", 1), "ざ": ("さ", 1), "じ": ("し", 1), "ず": ("す", 1),
        "だ": ("た", 1), "で": ("て", 1), "ど": ("と", 1), "ば": ("は", 1), "ぶ": ("ふ", 1), "ゃ": ("や", 1), "ゅ": ("ゆ", 1),
        "ょ": ("よ", 1), "っ": ("つ", 1),
    ]

    /// The app's only text field. Its placeholder is gone once it holds text, so it is not found by that.
    private var field: XCUIElement { app.textFields.firstMatch }
    private var text: String { field.value as? String ?? "" }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func openKeyboard() {
        app.launch()
        app.swipeUp()
        XCTAssertTrue(field.waitForExistence(timeout: 30))
        field.tap()
    }

    /// Taps a key that changes the page, so the keys have to be looked up again.
    private func turnPage(_ label: String) {
        tap(label)
        frames = [:]
        sleep(1)
    }

    /// Caps lock: ⇧ twice or a long press; it survives the number and symbol pages.
    func testCapsLock() throws {
        openKeyboard()
        turnPage("あa1")
        tap("⇧"); tap("⇧")
        tap("A"); tap("B")
        shot("caps lock")
        turnPage("あa1")
        tap("1")
        turnPage("abc")
        tap("C")
        turnPage("記号")
        turnPage("abc")
        tap("D")
        tap("⇪")
        tap("e")
        let f = key("⇧")
        point(CGPoint(x: f.midX, y: f.midY)).press(forDuration: 1)
        tap("F")
        tap("⇪")
        tap("⇧")
        tap("G"); tap("h")
        print("RESULT caps\t\(text)")
        XCTAssertEqual(text, "AB1CDeFGh")
    }

    /// iOS keeps the keyboard's process between apps and makes a new keyboard in it each time. Compare the times with memory.txt.
    func testReopen() throws {
        let clock = DateFormatter()
        clock.timeZone = TimeZone(identifier: "UTC")
        clock.dateFormat = "HH:mm:ss"
        for i in 1...6 {
            openKeyboard()
            sleep(6)
            type("きょうはあめがふる")
            sleep(2)
            tap("確定")
            sleep(2)
            print("RESULT open\t\(i)\t\(clock.string(from: Date()))\t\(text)")
            XCTAssertEqual(text, "きょうはあめがふる")
        }
    }

    func testTyping() throws {
        openKeyboard()
        sleep(8)  // the neural model loads
        shot("keyboard")
        print("TREE\n" + app.debugDescription)

        // A sentence, converted with 空白 and committed with 確定.
        type("きょうはあめがふる")
        sleep(2)
        shot("candidates")
        tap("空白")
        sleep(1)
        tap("確定")
        print("RESULT sentence\t\(text)")
        XCTAssertTrue(text.hasSuffix("今日は雨が降る"), text)

        // Fast mixed input: kana, ⌫, ◀▶, ゛゜, 空白 without waiting.
        let start = Date()
        for i in 0..<12 {
            type("かしなは")
            if i % 2 == 0 { tap("゛゜大⇔小") }
            tap("⌫"); tap("◀"); tap("◀"); tap("▶")
            if i % 3 == 0 { tap("空白"); tap("◀"); tap("▶") }
        }
        print("RESULT mixed\t\(Date().timeIntervalSince(start)) s")
        shot("mixed")
        for _ in 0..<5 { tap("⌫") }
        XCTAssertTrue(app.state == .runningForeground)

        // The keyboard still works afterwards.
        tap("確定")
        type("ありがとう")
        sleep(3)
        tap("空白")
        tap("確定")
        print("RESULT end\t\(text)")
        shot("end")
        // Each round leaves かし before the cursor and な after it; the last five ⌫ took しかしかし away.
        let expected = "今日は雨が降る" + String(repeating: "かし", count: 12).dropLast(5) + "ありがとう" + String(repeating: "な", count: 12)
        XCTAssertEqual(text, expected)
    }
}
