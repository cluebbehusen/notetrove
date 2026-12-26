import NotebookEditing
import NotebookFormat
import SwiftUI
import UIKit

/// Says why there is nothing to see on a page. A page that can't be read never looks like an empty one.
final class PageMessageView: UIView {
    private let label = UILabel()
    private let symbol = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    /// For something that is good to know and doesn't keep anyone from writing.
    private let caption = UILabel()

    /// What the page says at the moment, for VoiceOver.
    var text: String? {
        isHidden ? nil : caption.text ?? label.text
    }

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
        caption.font = .preferredFont(forTextStyle: .footnote)
        caption.textColor = UIColor(Theme.quietText)
        caption.numberOfLines = 0
        caption.textAlignment = .center
        caption.translatesAutoresizingMaskIntoConstraints = false
        addSubview(caption)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 180),
            stack.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, multiplier: 0.7),
            symbol.heightAnchor.constraint(equalToConstant: 32),
            caption.centerXAnchor.constraint(equalTo: centerXAnchor),
            caption.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16),
            caption.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, multiplier: 0.8),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("not used")
    }

    func show(_ presentation: PagePresentation?) {
        spinner.stopAnimating()
        caption.text = nil
        switch presentation {
        case .ready(let page) where page.isEditable:
            isHidden = page.contents.background.asset == nil
            label.text = nil
            symbol.image = nil
            caption.text = "The PDF or image behind this page can’t be shown yet. It stays in the notebook."
        case .ready:
            // Damaged parts are left out of the picture, so the page has to say so.
            isHidden = false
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
