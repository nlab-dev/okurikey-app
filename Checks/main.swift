// Self-check for KanaTable (pure logic). Run on any machine with Swift:
//   swiftc Keyboard/KanaTable.swift Checks/main.swift -o kanacheck && ./kanacheck
precondition(KanaTable.direction(dx: 0, dy: 0) == .center)
precondition(KanaTable.direction(dx: 10, dy: 5) == .center)
precondition(KanaTable.direction(dx: -30, dy: 5) == .left)
precondition(KanaTable.direction(dx: 30, dy: -5) == .right)
precondition(KanaTable.direction(dx: 3, dy: -30) == .up)
precondition(KanaTable.direction(dx: 3, dy: 30) == .down)

precondition(KanaTable.a.chars == [.center: "あ", .left: "い", .up: "う", .right: "え", .down: "お"])
precondition(KanaTable.wa.chars[.down] == nil && KanaTable.wa.chars[.right] == "ー")
precondition(KanaTable.ya.chars[.left] == "「" && KanaTable.ya.chars[.right] == "」")
precondition(KanaTable.n9.chars[.right] == "\\" && KanaTable.n0.chars[.right] == "_" && KanaTable.n0.chars[.down] == nil)

precondition(KanaTable.cycle("か") == "が" && KanaTable.cycle("が") == "か")
precondition(KanaTable.cycle("は") == "ば" && KanaTable.cycle("ば") == "ぱ" && KanaTable.cycle("ぱ") == "は")
precondition(KanaTable.cycle("つ") == "っ" && KanaTable.cycle("っ") == "づ" && KanaTable.cycle("づ") == "つ")
precondition(KanaTable.cycle("ん") == nil && KanaTable.cycle("1") == nil && KanaTable.cycle("a") == nil)
print("KanaTable OK")
