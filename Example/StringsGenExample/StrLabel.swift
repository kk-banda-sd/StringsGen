import StringsGen
import SwiftUI
import UIKit

/// A UIKit label filled from the `Str` namespace in `layoutSubviews`. From iOS 18 UIKit's observation tracking
/// reruns it when the language or the strings change; iOS 17 has no such tracking, so the label also asks for
/// a new layout on `StringsStore.didChangeNotification`.
struct StrLabel: UIViewRepresentable {
    func makeUIView(context: Context) -> LabelView {
        LabelView()
    }

    func updateUIView(_ view: LabelView, context: Context) {}

    final class LabelView: UIView {
        private let label = UILabel()

        override init(frame: CGRect) {
            super.init(frame: frame)
            label.translatesAutoresizingMaskIntoConstraints = false
            label.font = .preferredFont(forTextStyle: .body)
            addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: leadingAnchor),
                label.trailingAnchor.constraint(equalTo: trailingAnchor),
                label.centerYAnchor.constraint(equalTo: centerYAnchor),
            ])
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(stringsDidChange),
                name: StringsStore.didChangeNotification,
                object: nil
            )
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) is not supported")
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            label.text = "\(Str.tabBarHome) · \(Str.itemsCount(5))"
        }

        @objc private func stringsDidChange() {
            setNeedsLayout()
        }
    }
}
