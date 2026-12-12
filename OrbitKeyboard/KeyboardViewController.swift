import UIKit

final class KeyboardViewController: UIInputViewController {
    private let rows = ["qwertzuiopü", "asdfghjklöä", "yxcvbnm"]
    private var nextKeyboardButton: UIButton?

    override func viewDidLoad() {
        super.viewDidLoad()
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        for row in rows {
            stack.addArrangedSubview(rowView(row.map { key(String($0)) }))
        }
        let next = systemKey(symbol: "globe")
        next.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        nextKeyboardButton = next
        let space = key("Leerzeichen", insert: " ")
        let delete = systemKey(symbol: "delete.left")
        delete.addAction(UIAction { [weak self] _ in self?.textDocumentProxy.deleteBackward() }, for: .touchUpInside)
        let enter = systemKey(symbol: "return")
        enter.addAction(UIAction { [weak self] _ in self?.textDocumentProxy.insertText("\n") }, for: .touchUpInside)
        let bottom = rowView([next, space, delete, enter])
        space.widthAnchor.constraint(equalTo: next.widthAnchor, multiplier: 4).isActive = true
        stack.addArrangedSubview(bottom)
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -8),
        ])
    }

    override func viewWillLayoutSubviews() {
        nextKeyboardButton?.isHidden = !needsInputModeSwitchKey
        super.viewWillLayoutSubviews()
    }

    private func rowView(_ keys: [UIButton]) -> UIStackView {
        let row = UIStackView(arrangedSubviews: keys)
        row.spacing = 5
        row.distribution = keys.count > 4 ? .fillEqually : .fill
        row.heightAnchor.constraint(equalToConstant: 44).isActive = true
        return row
    }

    private func key(_ title: String, insert: String? = nil) -> UIButton {
        var configuration = UIButton.Configuration.gray()
        configuration.title = title
        let button = UIButton(configuration: configuration)
        let text = insert ?? title
        button.addAction(UIAction { [weak self] _ in self?.textDocumentProxy.insertText(text) }, for: .touchUpInside)
        return button
    }

    private func systemKey(symbol: String) -> UIButton {
        var configuration = UIButton.Configuration.tinted()
        configuration.image = UIImage(systemName: symbol)
        return UIButton(configuration: configuration)
    }
}
