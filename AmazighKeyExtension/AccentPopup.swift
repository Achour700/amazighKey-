import UIKit

@MainActor
final class AccentPopup: UIView {
    private let letters: [String]
    private let source: CGRect
    private let strip = UIStackView()
    private var labels: [UILabel] = []
    private var selected: Int?

    init(letters: [String], source: CGRect, bounds: CGRect) {
        self.letters = letters
        self.source = source
        let width = min(CGFloat(letters.count) * 42, bounds.width - 12)
        let x = min(max(source.midX - 21, 6), bounds.width - width - 6)
        let y = source.minY > 50 ? source.minY - 49 : source.maxY + 4
        super.init(frame: CGRect(x: x, y: y, width: width, height: 45))
        isUserInteractionEnabled = false
        backgroundColor = .secondarySystemGroupedBackground
        layer.cornerRadius = 11
        layer.borderWidth = 1
        layer.borderColor = UIColor.separator.cgColor
        layer.shadowOpacity = 0.18
        layer.shadowRadius = 5
        layer.shadowOffset = CGSize(width: 0, height: 2)
        strip.distribution = .fillEqually
        strip.frame = self.bounds.insetBy(dx: 3, dy: 3)
        strip.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(strip)
        for letter in letters {
            let label = UILabel()
            label.text = letter
            label.textAlignment = .center
            label.font = .systemFont(ofSize: 22, weight: .medium)
            label.layer.cornerRadius = 8
            label.clipsToBounds = true
            strip.addArrangedSubview(label)
            labels.append(label)
        }
    }

    required init?(coder: NSCoder) { nil }

    func track(_ point: CGPoint, initial: Bool = false) {
        let activeArea = frame.union(source).insetBy(dx: -24, dy: -28)
        if initial {
            selected = 0
        } else if activeArea.contains(point) {
            let fraction = (point.x - frame.minX) / frame.width
            let index = Int(max(0, min(0.999, fraction)) * CGFloat(letters.count))
            selected = index
        } else {
            selected = nil
        }
        for (index, label) in labels.enumerated() {
            label.backgroundColor = index == selected ? .systemIndigo : .clear
            label.textColor = index == selected ? .white : .label
        }
    }

    var choice: String? { selected.map { letters[$0] } }
}
