import AppKit

/// 插件排序的纯逻辑：统一计算插入位置、移动结果，并合并配置与新增插件。
enum PluginReorderSession {
    /// 浮动行越过另一行中心时让位。中心取自实际布局，包含分隔线间距。
    static func insertionTarget(centerY: CGFloat, rowCenters: [CGFloat]) -> Int {
        rowCenters.firstIndex { centerY < $0 } ?? rowCenters.count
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

/// 手柄位于原有左侧留白内，图形显示状态与鼠标事件接收分离。
final class PluginReorderHandle: NSView {
    var onDragStarted: ((NSPoint) -> Void)?
    var onDragChanged: ((NSPoint) -> Void)?
    var onDragEnded: ((NSPoint) -> Void)?
    var showsGrip = false {
        didSet { grip.isHidden = !showsGrip }
    }

    private let grip: NSImageView
    private var downLocation: NSPoint?
    private var isDragging = false

    init(symbol: NSImage.SymbolConfiguration, tint: NSColor) {
        grip = NSImageView(image: NSImage(systemSymbolName: "line.3.horizontal", accessibilityDescription: nil) ?? NSImage())
        super.init(frame: .zero)
        grip.symbolConfiguration = symbol
        grip.contentTintColor = tint
        grip.isHidden = true
        grip.translatesAutoresizingMaskIntoConstraints = false
        addSubview(grip)
        NSLayoutConstraint.activate([
            grip.centerXAnchor.constraint(equalTo: centerXAnchor),
            grip.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
        toolTip = "拖动排序"
        setAccessibilityElement(true)
        setAccessibilityLabel("拖动排序")
        setAccessibilityRole(.handle)
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
        downLocation = event.locationInWindow
        isDragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let downLocation else { return }
        if !isDragging {
            guard abs(event.locationInWindow.y - downLocation.y) >= 3 else { return }
            isDragging = true
            onDragStarted?(downLocation)
        }
        autoscroll(with: event)
        onDragChanged?(event.locationInWindow)
    }

    override func mouseUp(with event: NSEvent) {
        let didDrag = isDragging
        isDragging = false
        downLocation = nil
        if didDrag { onDragEnded?(event.locationInWindow) }
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
}
