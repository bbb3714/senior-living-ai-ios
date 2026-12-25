import UIKit

enum Brand {
    static let primary = UIColor(red: 36.0 / 255, green: 91.0 / 255, blue: 131.0 / 255, alpha: 1)
    static let background = UIColor(red: 240.0 / 255, green: 245.0 / 255, blue: 249.0 / 255, alpha: 1)
    static let ink = UIColor(red: 20.0 / 255, green: 49.0 / 255, blue: 68.0 / 255, alpha: 1)
}

final class LaunchPanel: UIView {
    private let mark = UIImageView(image: UIImage(named: "AppMark"))
    private let heading = UILabel()
    private let detail = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let retry = UIButton(type: .system)
    var onRetry: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Brand.background

        mark.clipsToBounds = true
        mark.layer.cornerRadius = 20
        mark.contentMode = .scaleAspectFit
        mark.isAccessibilityElement = false
        heading.font = .preferredFont(forTextStyle: .title2)
        heading.adjustsFontForContentSizeCategory = true
        heading.textColor = Brand.ink
        heading.textAlignment = .center
        heading.numberOfLines = 0
        heading.accessibilityTraits = .header
        detail.font = .preferredFont(forTextStyle: .body)
        detail.adjustsFontForContentSizeCategory = true
        detail.textColor = Brand.ink
        detail.textAlignment = .center
        detail.numberOfLines = 0
        spinner.color = Brand.primary
        spinner.hidesWhenStopped = true
        spinner.isAccessibilityElement = false
        var config = UIButton.Configuration.filled()
        config.title = "Try again"
        config.baseBackgroundColor = Brand.primary
        config.baseForegroundColor = .white
        config.cornerStyle = .large
        config.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 24, bottom: 12, trailing: 24)
        retry.configuration = config
        retry.titleLabel?.adjustsFontForContentSizeCategory = true
        retry.addTarget(self, action: #selector(retryPressed), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [mark, heading, detail, spinner, retry])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.alwaysBounceVertical = false
        addSubview(scroll)
        scroll.addSubview(stack)
        let frame = scroll.frameLayoutGuide
        let content = scroll.contentLayoutGuide
        let center = stack.centerYAnchor.constraint(equalTo: frame.centerYAnchor)
        center.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -28),
            content.widthAnchor.constraint(equalTo: frame.widthAnchor),
            stack.topAnchor.constraint(greaterThanOrEqualTo: content.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -20),
            content.heightAnchor.constraint(greaterThanOrEqualTo: frame.heightAnchor),
            center,
            mark.widthAnchor.constraint(equalToConstant: 88),
            mark.heightAnchor.constraint(equalTo: mark.widthAnchor),
            heading.widthAnchor.constraint(lessThanOrEqualToConstant: 440),
            detail.widthAnchor.constraint(lessThanOrEqualToConstant: 440),
            heading.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor),
            detail.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor),
            retry.heightAnchor.constraint(greaterThanOrEqualToConstant: 48)
        ])
        // When content fits, prefer the viewport's size; large accessibility
        // text and small landscape layouts can expand vertically.
        let contentHeight = content.heightAnchor.constraint(equalTo: frame.heightAnchor)
        contentHeight.priority = .defaultLow
        contentHeight.isActive = true
        loading()
    }

    required init?(coder: NSCoder) { fatalError("Programmatic view") }
    @objc private func retryPressed() { onRetry?() }

    func loading() {
        heading.text = "Senior Living AI"
        detail.text = "Opening your dashboard..."
        retry.isHidden = true
        spinner.startAnimating()
        isHidden = false
    }

    func failed(_ description: String) {
        heading.text = "Unable to connect"
        detail.text = description
        spinner.stopAnimating()
        retry.isHidden = false
        isHidden = false
        UIAccessibility.post(notification: .screenChanged, argument: heading)
    }
}
