// SPDX-License-Identifier: AGPL-3.0-or-later
import UIKit
import KeyStoneCore

/// Shown when a Pro feature is tapped without Pro. A keyboard can't run a purchase sheet, so this points at the app.
final class ProPanel: UIView {
    init(feature: String, onDone: @escaping () -> Void) {
        super.init(frame: .zero)
        let header = PanelHeader(title: "KeyStone Pro", done: onDone)
        let title = UILabel(); title.text = feature; title.font = .systemFont(ofSize: 22, weight: .bold); title.textAlignment = .center
        let body = UILabel(); body.numberOfLines = 0; body.textAlignment = .center; body.font = .systemFont(ofSize: 15); body.textColor = .secondaryLabel
        body.text = "\(feature) is part of KeyStone Pro, an optional one-time purchase, and free with Miller Suite or Ultimate. Open the KeyStone app to unlock it. Typing, swipe, autocorrect, emoji, writing tools and the number row are always free."
        let stack = UIStackView(arrangedSubviews: [title, body]); stack.axis = .vertical; stack.spacing = 10; stack.alignment = .fill
        for v in [header, stack] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor), header.leadingAnchor.constraint(equalTo: leadingAnchor), header.trailingAnchor.constraint(equalTo: trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: PanelMetrics.header),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 28), stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -28),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
}

extension KeyboardViewController {
    func showProPanel(for feature: String) {
        present(ProPanel(feature: feature) { [weak self] in self?.dismissPanel() }, minHeight: 300)
    }
}
