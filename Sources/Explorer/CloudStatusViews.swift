import AppKit
import ExplorerCore

/// 클라우드 동기화 상태의 Windows 탐색기식 표시: 아이콘, 색, 설명.
@MainActor
enum CloudStatusStyle {
    static let green = Theme.dynamic(light: Theme.hex(0x107C10), dark: Theme.hex(0x6CCB5F))

    /// 목록 열의 기호. 동기화 제외는 Windows 처럼 아무것도 그리지 않는다.
    static func symbol(for state: CloudSyncState) -> (name: String, color: NSColor)? {
        switch state {
        case .onlineOnly, .partiallyOnline: return ("icloud", Theme.accent)
        case .local: return ("checkmark.circle", green)
        case .syncing: return ("arrow.triangle.2.circlepath", Theme.accent)
        case .error: return ("xmark.circle.fill", Theme.driveCritical)
        case .excluded: return nil
        }
    }

    /// 아이콘 보기 배지. 아이콘 위에서도 보이도록 채운 기호를 쓴다.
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
        case .onlineOnly: text = L("온라인에서만 사용 가능")
        case .partiallyOnline: text = L("일부 항목은 온라인에서만 사용 가능")
        case .local: text = L("이 Mac에서 사용 가능")
        case .syncing: text = L("동기화 중")
        case .error: text = L("동기화 오류")
        case .excluded: text = L("동기화에서 제외됨")
        }
        return status.isShared ? text + " · " + L("공유됨") : text
    }
}

/// 자세히 보기의 "상태" 열 셀: 상태 기호와, 공유 항목이면 사람 기호.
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
        sharedImage.image = Theme.symbol("person.2", L("공유됨"), size: 11)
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
