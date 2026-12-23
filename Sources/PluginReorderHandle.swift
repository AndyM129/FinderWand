import AppKit

/// 插件排序的纯逻辑：统一计算插入位置、移动结果，并合并配置与新增插件。
enum PluginReorderSession {
    /// 根据列表边界与鼠标 Y 坐标计算插入位置；列表视图使用向下为 y 增大的坐标系。
    static func insertionTarget(locationIn y: CGFloat, firstMinY: CGFloat, lastMaxY: CGFloat,
                                rowHeight: CGFloat, count: Int) -> Int {
        guard count > 0 else { return 0 }
        let height = max(rowHeight, 1)
        if y < firstMinY { return 0 }
        if y >= lastMaxY { return count }

        // 行坐标自上而下增长，因此使用列表上边界计算相对行号。
        let projectedRow = (y - firstMinY) / height
        let rawIndex = min(max(Int(projectedRow.rounded(.down)), 0), count - 1)
        let isUpperHalf = projectedRow - CGFloat(rawIndex) < 0.5
        return min(max(rawIndex + (isUpperHalf ? 0 : 1), 0), count)
    }

    /// 按插入位置移动插件，其余插件保持相对顺序。
    static func reordered(pluginIDs: [String], sourceIndex: Int, targetIndex: Int) -> [String] {
        guard pluginIDs.indices.contains(sourceIndex) else { return pluginIDs }
        var result = pluginIDs
        let moved = result.remove(at: sourceIndex)
        // 目标位置是行间插入槽位；向后移动时先移除源行，槽位会随之前移一位。
        let insertionIndex = targetIndex > sourceIndex ? targetIndex - 1 : targetIndex
        result.insert(moved, at: min(max(insertionIndex, 0), result.count))
        return result
    }

    /// 按配置顺序排列插件 id；配置外 id 按字典序追加，重复配置只取第一次出现的位置。
    static func orderedPluginIDs(_ ids: [String], preferredIDs: [String]) -> [String] {
        let validIDs = Set(ids)
        var seen = Set<String>()
        let preferred = preferredIDs.filter { validIDs.contains($0) && seen.insert($0).inserted }
        let remaining = ids.filter { !seen.contains($0) }.sorted()
        return preferred + remaining
    }
}

/// 插件列表左侧的拖拽手柄。鼠标移动到列表其他行时，由设置页统一更新插入指示器。
final class PluginReorderHandle: NSView {
    var pluginID: String?
    var onDragStarted: ((String, NSPoint) -> Void)?
    var onDragChanged: ((NSPoint) -> Void)?
    var onDragEnded: ((NSPoint) -> Void)?

    private var dragStartLocation: NSPoint = .zero
    private var isDragging = false
    private let dragThreshold: CGFloat = 3
    private var handleImage = NSImage()
    private lazy var panRecognizer = NSPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))

    init() {
        super.init(frame: .zero)
        handleImage = NSImage(systemSymbolName: "line.3.horizontal",
                              accessibilityDescription: "拖动排序")?.withSymbolConfiguration(
                                NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)) ?? NSImage()
        toolTip = "拖动排序"
        setAccessibilityElement(true)
        setAccessibilityLabel("拖动排序")
        setAccessibilityRole(.button)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 24),
            heightAnchor.constraint(equalToConstant: 24)
        ])
        addGestureRecognizer(panRecognizer)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        NSGraphicsContext.saveGraphicsState()
        NSColor.secondaryLabelColor.set()
        let size = handleImage.size
        handleImage.draw(in: NSRect(x: (bounds.width - size.width) / 2,
                                    y: (bounds.height - size.height) / 2,
                                    width: size.width,
                                    height: size.height),
                         from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func mouseDown(with event: NSEvent) {
        dragStartLocation = convert(event.locationInWindow, from: nil)
        isDragging = false
    }

    @objc private func handlePan(_ recognizer: NSPanGestureRecognizer) {
        let location = recognizer.location(in: nil)
        switch recognizer.state {
        case .began:
            isDragging = true
            if let pluginID { onDragStarted?(pluginID, location) }
            onDragChanged?(location)
        case .changed:
            guard isDragging else { return }
            onDragChanged?(location)
        case .ended, .cancelled, .failed:
            if isDragging { onDragEnded?(location) }
            isDragging = false
        default:
            break
        }
    }

    override func mouseDragged(with event: NSEvent) {
        processDrag(event)
    }

    private func processDrag(_ event: NSEvent) {
        let location = convert(event.locationInWindow, from: nil)
        if !isDragging {
            guard abs(location.x - dragStartLocation.x) > dragThreshold
                    || abs(location.y - dragStartLocation.y) > dragThreshold else { return }
            isDragging = true
            if let pluginID { onDragStarted?(pluginID, event.locationInWindow) }
        }
        onDragChanged?(event.locationInWindow)
    }

    override func mouseUp(with event: NSEvent) {
        if isDragging {
            onDragEnded?(event.locationInWindow)
        }
        isDragging = false
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }
}
