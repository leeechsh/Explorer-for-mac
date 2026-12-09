import AppKit
import ExplorerCore

/// Windows Explorer-style display of cloud sync status: icon, color and description.
@MainActor
enum CloudStatusStyle {
    static let green = Theme.dynamic(light: Theme.hex(0x107C10), dark: Theme.hex(0x6CCB5F))

    /// Symbol for the list column. Items excluded from sync draw nothing, as in Windows.
    static func symbol(for state: CloudSyncState) -> (name: String, color: NSColor)? {
        switch state {
        case .onlineOnly, .partiallyOnline: return ("icloud", Theme.accent)
        case .local: return ("checkmark.circle", green)
        case .syncing: return ("arrow.triangle.2.circlepath", Theme.accent)
        case .error: return ("xmark.circle.fill", Theme.driveCritical)
        case .excluded: return nil
        }
    }

    /// Icon view badge. Uses filled symbols so they read on top of icons.
    static func badgeSymbol(for state: CloudSyncState) -> (name: String, color: NSColor)? {
        switch state {
        case .onlineOnly, .partiallyOnline: return ("icloud.circle.fill", Theme.accent)
        case .local: return ("checkmark.circle.fill", green)
        case .syncing: return ("arrow.triangle.2.circlepath.circle.fill", Theme.accent)
        case .error: return ("xmark.circle.fill", Theme.driveCritical)
        case .excluded: return nil
        }
    }

    static func description(_ status: CloudStatus) -> String {
        let text: String
        switch status.state {
        case .onlineOnly: text = L("Available when online")
        case .partiallyOnline: text = L("Some items available only when online")
        case .local: text = L("Available on this Mac")
        case .syncing: text = L("Syncing")
        case .error: text = L("Sync error")
        case .excluded: text = L("Excluded from sync")
        }
        return status.isShared ? text + " · " + L("Shared") : text
    }
}

/// "Status" column cell in details view: the status symbol, plus a person symbol for shared items.
final class CloudStatusCellView: NSTableCellView {
    private let stateImage = NSImageView()
    private let sharedImage = NSImageView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        let stack = NSStackView(views: [stateImage, sharedImage])
        stack.orientation = .horizontal
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        for image in [stateImage, sharedImage] {
            image.imageScaling = .scaleProportionallyDown
            image.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                image.widthAnchor.constraint(equalToConstant: 16),
                image.heightAnchor.constraint(equalToConstant: 16),
            ])
        }
        sharedImage.image = Theme.symbol("person.2", L("Shared"), size: 11)
        sharedImage.contentTintColor = Theme.secondaryText
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(_ status: CloudStatus?) {
        let symbol = status.flatMap { CloudStatusStyle.symbol(for: $0.state) }
        stateImage.image = symbol.map { Theme.symbol($0.name, nil, size: 13) }
        stateImage.contentTintColor = symbol?.color
        stateImage.isHidden = symbol == nil
        sharedImage.isHidden = status?.isShared != true
        toolTip = status.map(CloudStatusStyle.description)
        setAccessibilityLabel(toolTip)
    }
}
