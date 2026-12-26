import NotebookEditing
import SwiftUI
import UIKit

/// Says why there is nothing to see on a page. A page that can't be read never looks like an empty one.
final class PageMessageView: UIView {
    private let label = UILabel()
    private let symbol = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .medium)

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        label.font = .preferredFont(forTextStyle: .headline)
        label.textColor = UIColor(Theme.quietText)
        label.numberOfLines = 0
        label.textAlignment = .center
        symbol.contentMode = .scaleAspectFit
        let stack = UIStackView(arrangedSubviews: [symbol, label, spinner])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 180),
            stack.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, multiplier: 0.7),
            symbol.heightAnchor.constraint(equalToConstant: 32),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("not used")
    }

    func show(_ presentation: PagePresentation?) {
        spinner.stopAnimating()
        switch presentation {
        case .ready(let page):
            // Damaged parts are left out of the picture, so the page has to say so.
            isHidden = page.isEditable
            say("Part of this page is damaged. It can be read, but not changed.", symbol: "exclamationmark.triangle")
        case .missing:
            isHidden = false
            say("This page hasn’t arrived yet. It may still be on another device.", symbol: "icloud.and.arrow.down")
            symbol.tintColor = UIColor(Theme.quietText)
        case .unusable(let reason):
            isHidden = false
            say("This page can’t be opened.\n" + Wording.explanation(of: reason), symbol: "exclamationmark.triangle")
        case .loading, nil:
            isHidden = false
            label.text = nil
            symbol.image = nil
            spinner.startAnimating()
        }
    }

    private func say(_ text: String, symbol name: String) {
        label.text = text
        symbol.image = UIImage(systemName: name)
        symbol.tintColor = UIColor(Theme.margin)
    }
}
