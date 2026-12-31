import SwiftUI
import UIKit

final class KeyboardViewController: UIInputViewController {
    private let engine = InputEngine()
    private var heightConstraint: NSLayoutConstraint?

    override func viewDidLoad() {
        super.viewDidLoad()
        engine.controller = self
        // shortcut: no in-keyboard globe key; Face ID iPhones show the system globe below the keyboard.
        // Add one (advanceToNextInputMode) if Home-button iPhones (needsInputModeSwitchKey == true) must be supported.
        let host = UIHostingController(rootView: KeyboardView(engine: engine) { [weak self] height in
            self?.heightConstraint?.constant = height
        })
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        let height = view.heightAnchor.constraint(equalToConstant: KeyboardView.totalHeight(keyHeight: 52))
        height.priority = .defaultHigh
        height.isActive = true
        heightConstraint = height
        host.didMove(toParent: self)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        engine.updateReturnKey()
        engine.warmUp()
        engine.loadUserDictionary()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        engine.updateReturnKey()
    }

    override func viewWillDisappear(_ animated: Bool) {
        engine.commitRaw()
        super.viewWillDisappear(animated)
    }
}
