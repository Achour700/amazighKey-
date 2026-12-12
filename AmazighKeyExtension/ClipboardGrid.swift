import UIKit

@MainActor
final class ClipboardGrid: UICollectionView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    private var clips: [ClipItem] = []
    private var transcript: String?
    var onClip: ((ClipItem) -> Void)?
    var onTranscript: ((String) -> Void)?

    init() {
        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 6
        layout.minimumLineSpacing = 6
        layout.sectionInset = UIEdgeInsets(top: 2, left: 3, bottom: 4, right: 3)
        super.init(frame: .zero, collectionViewLayout: layout)
        backgroundColor = .clear
        dataSource = self
        delegate = self
        register(ClipCell.self, forCellWithReuseIdentifier: ClipCell.identifier)
    }

    required init?(coder: NSCoder) { nil }

    func refresh() {
        clips = ClipboardStore.items()
        transcript = DictationTransfer.current()
        reloadData()
    }

    func purge() {
        clips = []
        transcript = nil
        reloadData()
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        clips.count + (transcript == nil ? 0 : 1)
    }

    func collectionView(
        _ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
        sizeForItemAt indexPath: IndexPath
    ) -> CGSize {
        let columns = bounds.width > 540 ? 5 : 3
        return CGSize(width: floor((bounds.width - CGFloat(columns * 6)) / CGFloat(columns)), height: 58)
    }

    func collectionView(
        _ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath
    ) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: ClipCell.identifier, for: indexPath)
        guard let cell = cell as? ClipCell else { return cell }
        if indexPath.item == 0, let transcript {
            cell.show("Dictée · " + transcript, image: nil)
        } else {
            let clip = clips[indexPath.item - (transcript == nil ? 0 : 1)]
            let image = clip.kind == .image
                ? ClipboardStore.thumbnailURL(for: clip).flatMap { UIImage(contentsOfFile: $0.path) } : nil
            cell.show(clip.text ?? "Image", image: image)
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        if indexPath.item == 0, let transcript {
            onTranscript?(transcript)
        } else {
            onClip?(clips[indexPath.item - (transcript == nil ? 0 : 1)])
        }
    }
}

@MainActor
private final class ClipCell: UICollectionViewCell {
    static let identifier = "ClipCell"
    private let label = UILabel()
    private let thumbnail = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = .secondarySystemGroupedBackground
        contentView.layer.cornerRadius = 9
        contentView.clipsToBounds = true
        label.font = .systemFont(ofSize: 12)
        label.numberOfLines = 3
        thumbnail.contentMode = .scaleAspectFill
        for child in [label, thumbnail] {
            child.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview(child)
            let inset: CGFloat = child === label ? 6 : 0
            NSLayoutConstraint.activate([
                child.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: inset),
                child.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -inset),
                child.topAnchor.constraint(equalTo: contentView.topAnchor, constant: inset),
                child.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -inset)
            ])
        }
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    required init?(coder: NSCoder) { nil }

    override func prepareForReuse() {
        super.prepareForReuse()
        thumbnail.image = nil
        label.text = nil
    }

    func show(_ title: String, image: UIImage?) {
        label.text = title
        label.isHidden = image != nil
        thumbnail.image = image
        thumbnail.isHidden = image == nil
        accessibilityLabel = title
    }
}
