import SwiftUI

@main
struct OkuriKeyApp: App {
    var body: some Scene {
        WindowGroup { SetupView() }
    }
}

struct SetupView: View {
    @State private var text = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("キーボードを有効にする") {
                    Text("1. 設定 → 一般 → キーボード → キーボード → 新しいキーボードを追加 → OkuriKey")
                    Text("2. 同じ画面で OkuriKey →「フルアクセスを許可」をオン（振動・音・貼り付けに使います。入力内容は外部に送りません）")
                    Text("3. 文字入力中に画面下の 🌐 をタップして OkuriKey に切り替える")
                }
                Section("設定") {
                    Text("キーの高さ・振動・音・全角スペースは、キーボードの候補欄の右にある ⚙ から変えられます。")
                }
                Section("変換エンジン") {
                    Text("AzooKeyKanaKanjiConverter（MIT、Keita Miwa）と、変換モデル zenz-v3.2-small（CC BY-SA 4.0、Keita Miwa）、人名・地名の辞書 Mozc（BSD-3-Clause、Google Inc.／IPAdic、奈良先端科学技術大学院大学）を使っています。変換はすべて iPhone の中で行います。")
                }
                Section("試し打ち") {
                    TextField("ここで試せます", text: $text, axis: .vertical)
                        .lineLimit(3...8)
                }
            }
            .navigationTitle("OkuriKey")
        }
    }
}
