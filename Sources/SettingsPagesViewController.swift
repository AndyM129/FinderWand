import AppKit
import ApplicationServices
import CoreServices
import Darwin
import FinderSync
import UserNotifications

/// 设置页通用卡片布局。各页面只描述内容和动作，避免重复实现视觉规范。
class SettingsPageViewController: NSViewController {
    let content = NSStackView()
    fileprivate private(set) var currentGroup: NSStackView?
    private var didSetInitialScrollPosition = false

    override func loadView() {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.contentView.drawsBackground = false
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsets(top: SettingsLayout.headerFadeHeight, left: 0,
                                                bottom: SettingsLayout.contentBottomInset, right: 0)
        scrollView.scrollerInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)

        let document = FlippedView()
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 0
        content.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: document.topAnchor),
            content.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: SettingsLayout.contentHorizontalInset),
            content.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -SettingsLayout.contentHorizontalInset),
            content.bottomAnchor.constraint(lessThanOrEqualTo: document.bottomAnchor)
        ])
        // 内容栈按自身内容取高，不被文档视图的剩余空间拉伸
        content.setHuggingPriority(.required, for: .vertical)
        content.setContentHuggingPriority(.required, for: .vertical)
        scrollView.documentView = document
        view = scrollView
        buildContent()
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        guard let scrollView = view as? NSScrollView, let document = scrollView.documentView else { return }
        let width = scrollView.contentSize.width
        if document.frame.width != width { document.frame.size.width = width }
        // 文档高度取「内容在当前宽度下所需的高度」。不能用 content.frame：它受文档高度限制，
        // 内容变多时文档永远长不高，AppKit 只能压扁摘要或拉伸某一行来塞进去。
        let contentHeight = requiredContentHeight(width: width - SettingsLayout.contentHorizontalInset * 2)
        let target = max(scrollView.contentSize.height - scrollView.contentInsets.top - scrollView.contentInsets.bottom,
                         contentHeight)
        if abs(document.frame.height - target) > 0.5 {
            document.frame.size.height = target
        }
        if !didSetInitialScrollPosition {
            didSetInitialScrollPosition = true
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: -scrollView.contentInsets.top))
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
    }

    /// 以固定宽度测量内容栈所需高度：临时加一条宽度约束，取 fittingSize 后立即移除
    private func requiredContentHeight(width: CGFloat) -> CGFloat {
        guard width > 0 else { return content.fittingSize.height }
        // 多行文字的高度取决于折行宽度；测量前先按目标宽度布局一次，让文字和标签行拿到真实宽度
        if abs(content.frame.width - width) > 0.5 {
            content.frame.size.width = width
        }
        content.layoutSubtreeIfNeeded()
        let probe = content.widthAnchor.constraint(equalToConstant: width)
        probe.priority = .required
        probe.isActive = true
        let height = content.fittingSize.height
        probe.isActive = false
        return ceil(height)
    }

    func buildContent() {}

    /// 页面在导航或关闭窗口前可拦截，返回 false 表示保持当前页面。
    func canLeavePage() -> Bool { true }

    var hasUnsavedChanges: Bool { false }

    /// 页头标题左侧的图标；返回 nil 表示只显示标题文字。
    func headerIcon() -> NSImageView? { nil }

    /// 页头右侧的操作区，例如图标按钮与开关。
    func headerAccessory() -> NSView? { nil }

    /// 分区标题为空时不加标题，只新建圆角容器，并且不插入额外的分区间距
    func addSection(_ title: String, accessory: NSView? = nil) {
        let label = SettingsLabel(title)
        label.font = SettingsTypography.sectionTitle
        label.textColor = SettingsTheme.sectionText
        if !title.isEmpty {
            if !content.arrangedSubviews.isEmpty {
                content.setCustomSpacing(SettingsLayout.sectionGap, after: content.arrangedSubviews.last!)
            }
            let heading = NSView()
            label.translatesAutoresizingMaskIntoConstraints = false
            heading.addSubview(label)
            content.addArrangedSubview(heading)
            NSLayoutConstraint.activate([
                heading.widthAnchor.constraint(equalTo: content.widthAnchor),
                heading.heightAnchor.constraint(equalToConstant: SettingsLayout.sectionHeaderHeight),
                label.leadingAnchor.constraint(equalTo: heading.leadingAnchor, constant: SettingsLayout.listRowInset),
                label.topAnchor.constraint(equalTo: heading.topAnchor)
            ])
            if let accessory {
                accessory.translatesAutoresizingMaskIntoConstraints = false
                heading.addSubview(accessory)
                NSLayoutConstraint.activate([
                    accessory.leadingAnchor.constraint(greaterThanOrEqualTo: label.trailingAnchor, constant: SettingsLayout.sectionAccessoryGap),
                    accessory.trailingAnchor.constraint(equalTo: heading.trailingAnchor, constant: -SettingsLayout.listRowInset),
                    accessory.centerYAnchor.constraint(equalTo: label.centerYAnchor)
                ])
            }
        }

        let group = NSStackView()
        group.orientation = .vertical
        group.alignment = .leading
        group.spacing = 0
        group.wantsLayer = true
        group.layer?.backgroundColor = SettingsTheme.cardBackground.cgColor
        group.layer?.cornerRadius = SettingsLayout.cardRadius
        group.layer?.masksToBounds = true
        group.translatesAutoresizingMaskIntoConstraints = false
        content.addArrangedSubview(group)
        group.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true
        currentGroup = group
    }

    @discardableResult
    func addCard(title: String, subtitle: String, control: NSView? = nil,
                 controlSpacing: CGFloat = SettingsLayout.listControlGap,
                 controlTrailingInset: CGFloat = SettingsLayout.listRowInset,
                 titleDetail: String? = nil, titleAccessory: NSView? = nil,
                 icon: NSImageView? = nil,
                 onClick: (() -> Void)? = nil) -> NSView {
        if currentGroup == nil { addSection("") }
        guard let group = currentGroup else { return NSView() }
        if !group.arrangedSubviews.isEmpty { addSeparator(to: group) }

        let card = SettingsCardView()
        card.onClick = onClick
        card.translatesAutoresizingMaskIntoConstraints = false
        card.heightAnchor.constraint(equalToConstant: SettingsLayout.listRowHeight).isActive = true

        let titleLabel = SettingsLabel(title)
        titleLabel.font = SettingsTypography.rowTitle
        titleLabel.textColor = SettingsTheme.primaryText
        var titleViews: [NSView] = [titleLabel]
        if let titleDetail, !titleDetail.isEmpty {
            let detailLabel = SettingsLabel(titleDetail)
            detailLabel.font = SettingsTypography.metadata
            detailLabel.textColor = SettingsTheme.pluginMetadataText
            detailLabel.lineBreakMode = .byTruncatingTail
            titleViews.append(detailLabel)
        }
        if let titleAccessory { titleViews.append(titleAccessory) }
        let titleLine: NSView
        if titleViews.count > 1 {
            let line = NSStackView(views: titleViews)
            line.orientation = .horizontal
            line.alignment = .firstBaseline
            line.spacing = SettingsLayout.rowMetadataGap
            line.widthAnchor.constraint(lessThanOrEqualToConstant: ceil(line.fittingSize.width)).isActive = true
            titleLine = line
        } else {
            titleLine = titleLabel
        }
        let subtitleLabel = SettingsLabel(subtitle)
        subtitleLabel.font = SettingsTypography.description
        subtitleLabel.textColor = SettingsTheme.descriptionText
        subtitleLabel.usesSingleLineMode = false
        subtitleLabel.maximumNumberOfLines = SettingsLayout.rowDescriptionLines
        subtitleLabel.lineBreakMode = .byWordWrapping
        subtitleLabel.cell?.truncatesLastVisibleLine = true
        subtitleLabel.cell?.wraps = true
        subtitleLabel.cell?.isScrollable = false
        subtitleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 2
        paragraph.lineBreakMode = .byWordWrapping
        subtitleLabel.attributedStringValue = NSAttributedString(string: subtitle, attributes: [
            .font: SettingsTypography.description,
            .foregroundColor: SettingsTheme.descriptionText,
            .paragraphStyle: paragraph
        ])

        let copy = NSStackView(views: [titleLine, subtitleLabel])
        copy.orientation = .vertical
        copy.alignment = .leading
        copy.spacing = SettingsLayout.textLineGap
        copy.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(copy)

        var constraints = [
            copy.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: SettingsLayout.listRowInset),
            copy.centerYAnchor.constraint(equalTo: card.centerYAnchor)
        ]
        if let icon {
            icon.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(icon)
            constraints[0] = copy.leadingAnchor.constraint(equalTo: icon.trailingAnchor,
                                                            constant: SettingsLayout.listRowIconGap)
            constraints += [
                icon.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: SettingsLayout.listRowInset),
                icon.centerYAnchor.constraint(equalTo: card.centerYAnchor),
                icon.widthAnchor.constraint(equalToConstant: SettingsLayout.listRowIconSize),
                icon.heightAnchor.constraint(equalToConstant: SettingsLayout.listRowIconSize)
            ]
        }
        constraints.append(subtitleLabel.widthAnchor.constraint(equalTo: copy.widthAnchor))
        if let control {
            control.translatesAutoresizingMaskIntoConstraints = false
            control.setContentHuggingPriority(.required, for: .horizontal)
            control.setContentCompressionResistancePriority(.required, for: .horizontal)
            card.addSubview(control)
            constraints += [
                copy.trailingAnchor.constraint(equalTo: control.leadingAnchor, constant: -controlSpacing),
                control.trailingAnchor.constraint(equalTo: card.trailingAnchor,
                                                  constant: -controlTrailingInset),
                control.centerYAnchor.constraint(equalTo: card.centerYAnchor)
            ]
        } else {
            constraints.append(copy.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -SettingsLayout.listRowInset))
        }
        NSLayoutConstraint.activate(constraints)
        group.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: group.widthAnchor).isActive = true
        return card
    }

    private func addSeparator(to group: NSStackView) {
        addSeparatorLine(to: group)
    }

    /// 把自定义行放进当前分区，与普通设置行共用圆角容器和分隔线。
    func addRow(_ row: NSView) {
        if currentGroup == nil { addSection("") }
        guard let group = currentGroup else { return }
        if !group.arrangedSubviews.isEmpty { addSeparator(to: group) }
        row.translatesAutoresizingMaskIntoConstraints = false
        group.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: group.widthAnchor).isActive = true
    }

    func addSectionFooter(_ text: String) {
        guard let group = currentGroup else { return }
        let footer = NSView()
        let label = SettingsLabel(text)
        label.font = SettingsTypography.caption
        label.textColor = SettingsTheme.descriptionText
        label.usesSingleLineMode = false
        label.maximumNumberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.translatesAutoresizingMaskIntoConstraints = false
        footer.addSubview(label)
        content.addArrangedSubview(footer)
        content.setCustomSpacing(SettingsLayout.sectionFooterGap, after: group)
        NSLayoutConstraint.activate([
            footer.widthAnchor.constraint(equalTo: content.widthAnchor),
            label.leadingAnchor.constraint(equalTo: footer.leadingAnchor, constant: SettingsLayout.listRowInset),
            label.trailingAnchor.constraint(equalTo: footer.trailingAnchor, constant: -SettingsLayout.listRowInset),
            label.topAnchor.constraint(equalTo: footer.topAnchor),
            label.bottomAnchor.constraint(equalTo: footer.bottomAnchor)
        ])
    }

    private func addSeparatorLine(to group: NSStackView) {
        let container = NSView()
        let line = NSView()
        line.wantsLayer = true
        line.layer?.backgroundColor = SettingsTheme.divider.cgColor
        line.translatesAutoresizingMaskIntoConstraints = false
        container.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(line)
        group.addArrangedSubview(container)
        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalTo: group.widthAnchor),
            container.heightAnchor.constraint(equalToConstant: SettingsLayout.separatorThickness),
            line.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: SettingsLayout.listRowInset),
            line.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -SettingsLayout.listRowInset),
            line.topAnchor.constraint(equalTo: container.topAnchor),
            line.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
    }

    func button(_ title: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        button.controlSize = SettingsLayout.buttonControlSize
        return button
    }

    func symbolButton(_ symbol: String, label: String, action: Selector) -> NSButton {
        let control = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: label) ?? NSImage(),
                               target: self, action: action)
        control.bezelStyle = .rounded
        control.isBordered = false
        control.contentTintColor = SettingsTheme.secondaryText
        control.symbolConfiguration = SettingsTypography.rowActionSymbol
        control.toolTip = label
        control.setAccessibilityLabel(label)
        control.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            control.widthAnchor.constraint(equalToConstant: SettingsLayout.symbolButtonSize),
            control.heightAnchor.constraint(equalToConstant: SettingsLayout.symbolButtonSize)
        ])
        return control
    }

    func symbolButtons(_ items: [(symbol: String, label: String, action: Selector)]) -> NSStackView {
        let controls = items.map { symbolButton($0.symbol, label: $0.label, action: $0.action) }
        let stack = NSStackView(views: controls)
        stack.orientation = .horizontal
        stack.distribution = .fill
        stack.spacing = SettingsLayout.symbolButtonGap
        // 整组按图标与间距取宽，避免外层列表把空白分配给按钮组。
        let width = CGFloat(controls.count) * SettingsLayout.symbolButtonSize
            + CGFloat(max(0, controls.count - 1)) * stack.spacing
        stack.widthAnchor.constraint(equalToConstant: width).isActive = true
        return stack
    }

    func smallSwitch() -> NSSwitch {
        let control = NSSwitch()
        control.controlSize = SettingsLayout.switchControlSize
        return control
    }

    func rebuild() {
        content.arrangedSubviews.forEach { $0.removeFromSuperview() }
        currentGroup = nil
        buildContent()
        view.needsLayout = true
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

private final class SettingsCardView: NSView {
    var onClick: (() -> Void)?
    private(set) var reorderHandle: PluginReorderHandle?

    func installReorderHandle(_ handle: PluginReorderHandle) {
        reorderHandle = handle
        handle.showsGrip = false
        addSubview(handle)
        handle.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            handle.leadingAnchor.constraint(equalTo: leadingAnchor),
            handle.centerYAnchor.constraint(equalTo: centerYAnchor),
            handle.widthAnchor.constraint(equalToConstant: SettingsLayout.listRowInset),
            handle.heightAnchor.constraint(equalToConstant: SettingsLayout.pluginReorderHandleHeight)
        ])
    }

    func liftForReorder() {
        wantsLayer = true
        layer?.zPosition = 1
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.35
        layer?.shadowRadius = 8
        layer?.shadowOffset = CGSize(width: 0, height: -2)
        layer?.cornerRadius = SettingsLayout.pluginReorderCornerRadius
        layer?.backgroundColor = SettingsTheme.pluginReorderSurface.cgColor
    }

    func lowerAfterReorder() {
        layer?.zPosition = 0
        layer?.shadowOpacity = 0
        layer?.cornerRadius = 0
        layer?.backgroundColor = nil
    }

    /// 拖拽结束时让浮起态和普通行态同步淡出，避免松手瞬间闪回。
    func animateReleaseAppearance() {
        guard let layer else { return }
        let duration = SettingsMotion.pluginReorderDuration
        let shadow = CABasicAnimation(keyPath: "shadowOpacity")
        shadow.fromValue = layer.presentation()?.shadowOpacity ?? layer.shadowOpacity
        shadow.toValue = 0
        shadow.duration = duration
        shadow.timingFunction = SettingsMotion.sidebarTiming
        layer.add(shadow, forKey: "pluginReorderReleaseShadow")

        let radius = CABasicAnimation(keyPath: "cornerRadius")
        radius.fromValue = layer.presentation()?.cornerRadius ?? layer.cornerRadius
        radius.toValue = 0
        radius.duration = duration
        radius.timingFunction = SettingsMotion.sidebarTiming
        layer.add(radius, forKey: "pluginReorderReleaseRadius")
    }

    override func mouseUp(with event: NSEvent) {
        guard onClick != nil else { return super.mouseUp(with: event) }
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return }
        if let handle = reorderHandle, handle.frame.contains(point) {
            return
        }
        onClick?()
    }

    override func resetCursorRects() {
        guard onClick != nil else { return }
        var body = bounds
        if let handle = reorderHandle {
            body = body.divided(atDistance: handle.frame.maxX - bounds.minX, from: .minXEdge).remainder
        }
        addCursorRect(body, cursor: .arrow)
    }
}

/// 设置页中的普通说明文字只用于展示，不进入文本选择或编辑状态。
final class SettingsLabel: NSTextField {
    init(_ text: String) {
        super.init(frame: .zero)
        stringValue = text
        isEditable = false
        isSelectable = false
        isBezeled = false
        drawsBackground = false
        focusRingType = .none
        usesSingleLineMode = true
        maximumNumberOfLines = 1
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// 多行文字按实际宽度折行：宽度变化时更新折行宽度，并重新计算自身高度
    override func layout() {
        super.layout()
        guard maximumNumberOfLines != 1, abs(preferredMaxLayoutWidth - bounds.width) > 0.5 else { return }
        preferredMaxLayoutWidth = bounds.width
        invalidateIntrinsicContentSize()
    }
}

private final class DottedAuthorButton: NSButton {
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let cell else { return }
        let title = cell.titleRect(forBounds: bounds)
        let end = min(title.maxX, title.minX + attributedTitle.size().width)
        let size = SettingsLayout.authorDotSize
        let y = (isFlipped ? title.maxY : title.minY) - size / 2
        SettingsTheme.authorUnderline.setFill()
        for x in stride(from: title.minX + size / 2, to: end, by: SettingsLayout.authorDotPitch) {
            NSBezierPath(ovalIn: NSRect(x: x, y: y, width: size, height: size)).fill()
        }
    }
}

final class PluginsSettingsViewController: SettingsPageViewController {
    private let actions: SettingsActions
    private let onSelectPlugin: (PluginService.InstalledPlugin) -> Void
    private var pluginCards: [String: SettingsCardView] = [:]
    private var pluginOrder: [String] = []
    private var drag: ReorderDrag?
    private var hoverArea: NSTrackingArea?
    private weak var visibleGrip: PluginReorderHandle?
    private var refreshPending = false

    private struct ReorderDrag {
        let id: String
        let source: Int
        let rowCenters: [CGFloat]
        let grabY: CGFloat
        var slot: Int
        var settling = false
    }

    init(actions: SettingsActions, onSelectPlugin: @escaping (PluginService.InstalledPlugin) -> Void) {
        self.actions = actions
        self.onSelectPlugin = onSelectPlugin
        super.init(nibName: nil, bundle: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(pluginsChanged(_:)),
                                               name: MenuBarController.pluginsDidChangeNotification, object: nil)
    }

    required init?(coder: NSCoder) { nil }

    deinit { NotificationCenter.default.removeObserver(self) }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        if let hoverArea { pluginDocument?.removeTrackingArea(hoverArea) }
        hoverArea = nil
        showGrip(nil)
        if drag != nil { rebuild() }
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        guard let document = pluginDocument, hoverArea == nil else { return }
        let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow, .mouseEnteredAndExited, .mouseMoved],
                                  owner: self, userInfo: nil)
        document.addTrackingArea(area)
        hoverArea = area
        updateGrip(at: view.window?.mouseLocationOutsideOfEventStream)
    }

    override func mouseEntered(with event: NSEvent) { updateGrip(at: event.locationInWindow) }
    override func mouseMoved(with event: NSEvent) { updateGrip(at: event.locationInWindow) }
    override func mouseExited(with event: NSEvent) {
        if drag == nil { showGrip(nil) }
    }

    private func showGrip(_ handle: PluginReorderHandle?) {
        guard visibleGrip !== handle else { return }
        visibleGrip?.showsGrip = false
        visibleGrip = handle
        handle?.showsGrip = true
    }

    /// 在文档坐标中匹配一行，避开重排期间尚未更新的行跟踪区。
    private func updateGrip(at location: NSPoint?, restoreCursor: Bool = false) {
        guard drag == nil else { return }
        guard let location, let document = pluginDocument, document.window?.isKeyWindow == true else {
            showGrip(nil)
            return
        }
        let point = document.convert(location, from: nil)
        let card = document.visibleRect.contains(point) ? pluginCards.values.first {
            $0.convert($0.bounds, to: document).contains(point)
        } : nil
        let handle = card?.reorderHandle
        showGrip(handle)
        if restoreCursor {
            if let handle, handle.bounds.contains(handle.convert(location, from: nil)) {
                NSCursor.openHand.set()
            } else if let card, let handle, card.convert(location, from: nil).x >= handle.frame.maxX {
                NSCursor.pointingHand.set()
            } else {
                NSCursor.arrow.set()
            }
        }
    }

    override func buildContent() {
        drag = nil
        refreshPending = false
        showGrip(nil)
        pluginCards.removeAll()

        let plugins = PluginService.shared.installedPlugins()
        pluginOrder = plugins.map(\.id)
        let controls = NSStackView(views: [
            symbolButton("plus", label: "新增插件", action: #selector(showAddPluginMenu(_:))),
            symbolButton("arrow.clockwise", label: "刷新列表", action: #selector(refresh)),
            symbolButton("folder", label: "打开插件目录", action: #selector(openPluginDirectory))
        ])
        controls.orientation = .horizontal
        controls.spacing = SettingsLayout.symbolButtonGap
        addSection("已安装插件（\(plugins.count)）", accessory: controls)
        if plugins.isEmpty {
            addCard(title: "暂无插件", subtitle: "点击上方的「＋」新建或安装插件。")
        } else {
            for plugin in plugins { addPluginCard(for: plugin) }
        }
    }

    private func addPluginCard(for plugin: PluginService.InstalledPlugin) {
        let metadata = plugin.metadata
        let version = metadata.version.map { "v\($0)" } ?? "未标注版本"
        let compatibility = metadata.schemaRejection(pluginID: plugin.id) == nil ? nil : "需升级到 v2 契约"
        let details = NSStackView(views: [metadataView(version, symbol: "tag"),
                                          metadataView(plugin.id, symbol: "number")] +
            [authorView(metadata)].compactMap { $0 })
        details.orientation = .horizontal
        details.alignment = .firstBaseline
        details.spacing = SettingsLayout.pluginMetadataGap

        let card = addCard(title: metadata.title ?? plugin.id,
                           subtitle: metadata.pluginDescription ?? "未填写插件描述",
                           control: pluginSwitch(plugin),
                           titleDetail: compatibility,
                           titleAccessory: details,
                           icon: pluginIcon(plugin)) { [weak self] in self?.onSelectPlugin(plugin) }
        guard let card = card as? SettingsCardView else { return }
        pluginCards[plugin.id] = card
        guard pluginOrder.count > 1 else { return }
        let handle = PluginReorderHandle(symbol: SettingsTypography.pluginReorderSymbol,
                                         tint: SettingsTheme.secondaryText)
        handle.onDragStarted = { [weak self] location in
            self?.beginPluginReorder(pluginID: plugin.id, at: location)
        }
        handle.onDragChanged = { [weak self] location in self?.updatePluginReorder(at: location) }
        handle.onDragEnded = { [weak self] location in self?.finishPluginReorder(at: location) }
        card.installReorderHandle(handle)
    }

    private var pluginDocument: NSView? { (view as? NSScrollView)?.documentView }

    private func beginPluginReorder(pluginID: String, at location: NSPoint) {
        guard drag == nil, let document = pluginDocument,
              let source = pluginOrder.firstIndex(of: pluginID), let card = pluginCards[pluginID] else { return }
        view.layoutSubtreeIfNeeded()
        let centers = pluginOrder.compactMap { id in pluginCards[id].map { $0.convert($0.bounds, to: document).midY } }
        guard centers.count == pluginOrder.count, let first = centers.first, let last = centers.last, first < last else { return }
        drag = ReorderDrag(id: pluginID, source: source, rowCenters: centers,
                           grabY: document.convert(location, from: nil).y - centers[source], slot: source)
        card.liftForReorder()
        showGrip(card.reorderHandle)
        NSCursor.closedHand.set()
    }

    private func updatePluginReorder(at location: NSPoint) {
        guard var drag, !drag.settling, let document = pluginDocument,
              let card = pluginCards[drag.id], let first = drag.rowCenters.first, let last = drag.rowCenters.last else { return }
        let centerY = document.convert(location, from: nil).y - drag.grabY
        let floatingY = min(max(centerY, first), last)
        setReorderOffset(on: card, dy: floatingY - drag.rowCenters[drag.source], in: document, animated: false)

        let slot = PluginReorderSession.insertionTarget(centerY: centerY, rowCenters: drag.rowCenters)
        guard slot != drag.slot else { return }
        drag.slot = slot
        self.drag = drag
        let order = PluginReorderSession.reordered(pluginIDs: pluginOrder, sourceIndex: drag.source, targetIndex: slot)
        placeRows(in: order, for: drag, document: document, includeLifted: false)
    }

    private func placeRows(in order: [String], for drag: ReorderDrag, document: NSView, includeLifted: Bool) {
        let originalIndices = Dictionary(uniqueKeysWithValues: pluginOrder.enumerated().map { ($0.element, $0.offset) })
        for (slot, id) in order.enumerated() where includeLifted || id != drag.id {
            guard let card = pluginCards[id], let original = originalIndices[id] else { continue }
            let dy = drag.rowCenters[slot] - drag.rowCenters[original]
            setReorderOffset(on: card, dy: dy, in: document, animated: true, settling: includeLifted)
        }
    }

    /// 位移只作用于显示层，保留栈视图管理的行框与分隔线。
    private func setReorderOffset(on card: SettingsCardView, dy: CGFloat, in document: NSView, animated: Bool,
                                  settling: Bool = false) {
        guard let parent = card.superview else { return }
        card.wantsLayer = true
        guard let layer = card.layer else { return }
        let from = parent.convertToLayer(parent.convert(NSPoint.zero, from: document))
        let to = parent.convertToLayer(parent.convert(NSPoint(x: 0, y: dy), from: document))
        let transform = CATransform3DMakeTranslation(0, to.y - from.y, 0)
        guard !CATransform3DEqualToTransform(layer.transform, transform)
                || (settling && layer.animation(forKey: "pluginReorder") != nil) else { return }
        let previous = layer.presentation()?.transform ?? layer.transform
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.removeAnimation(forKey: "pluginReorder")
        layer.transform = transform
        if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let animation = CABasicAnimation(keyPath: "transform")
            animation.fromValue = NSValue(caTransform3D: previous)
            animation.toValue = NSValue(caTransform3D: transform)
            animation.duration = SettingsMotion.pluginReorderDuration
            animation.timingFunction = SettingsMotion.sidebarTiming
            layer.add(animation, forKey: "pluginReorder")
        }
        CATransaction.commit()
    }

    private func finishPluginReorder(at location: NSPoint) {
        guard drag?.settling == false else { return }
        updatePluginReorder(at: location)
        guard var drag, let document = pluginDocument, let card = pluginCards[drag.id] else { return }
        let order = PluginReorderSession.reordered(pluginIDs: pluginOrder, sourceIndex: drag.source, targetIndex: drag.slot)
        let changed = order != pluginOrder
        let saved = changed && AppSettings.shared.setContextMenuPluginOrder(order)
        drag.settling = true
        self.drag = drag
        NSCursor.openHand.set()
        card.animateReleaseAppearance()
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self, weak card] in
            guard let self, let card, self.pluginCards[drag.id] === card else { return }
            self.applySettledOrder(saved ? order : self.pluginOrder, liftedCard: card)
            if changed && !saved {
                self.showPluginError("无法保存插件排序", detail: AppSettings.fileURL.path)
            }
        }
        placeRows(in: saved ? order : pluginOrder, for: drag, document: document, includeLifted: true)
        CATransaction.commit()
        if saved {
            NotificationCenter.default.post(name: MenuBarController.pluginsDidChangeNotification, object: self)
        }
    }

    private func applySettledOrder(_ order: [String], liftedCard: SettingsCardView) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if order != pluginOrder, let group = currentGroup {
            // 原地调整现有行，分隔线继续留在各行之间。图标与开关随行复用。
            let separators = group.arrangedSubviews.filter { !($0 is SettingsCardView) }
            let cards = order.compactMap { pluginCards[$0] }
            var arranged: [NSView] = []
            for (index, card) in cards.enumerated() {
                if index > 0 { arranged.append(separators[index - 1]) }
                arranged.append(card)
            }
            for (index, row) in arranged.enumerated() where group.arrangedSubviews[index] !== row {
                group.insertArrangedSubview(row, at: index)
            }
            pluginOrder = order
            group.layoutSubtreeIfNeeded()
        }
        for card in pluginCards.values {
            card.layer?.transform = CATransform3DIdentity
        }
        liftedCard.lowerAfterReorder()
        drag = nil
        CATransaction.commit()
        updateGrip(at: view.window?.mouseLocationOutsideOfEventStream, restoreCursor: true)
        if refreshPending {
            refreshPending = false
            refresh()
        }
    }

    private func pluginIcon(_ plugin: PluginService.InstalledPlugin) -> NSImageView {
        let icon = NSImageView(image: NSImage(systemSymbolName: "puzzlepiece.extension", accessibilityDescription: nil) ?? NSImage())
        icon.symbolConfiguration = SettingsTypography.pluginPlaceholderSymbol
        icon.contentTintColor = SettingsTheme.secondaryText
        icon.imageScaling = .scaleProportionallyUpOrDown
        PluginIconLoader.resolveImage(raw: plugin.metadata.iconUrl, pluginFolder: plugin.entryURL.deletingLastPathComponent()) { [weak icon] image in
            if let image { icon?.image = PluginIconLoader.rounded(image, side: 32) }
        }
        return icon
    }

    private func pluginSwitch(_ plugin: PluginService.InstalledPlugin) -> NSSwitch {
        let toggle = smallSwitch()
        toggle.state = plugin.metadata.enabled ? .on : .off
        toggle.target = self
        toggle.action = #selector(togglePlugin(_:))
        toggle.identifier = NSUserInterfaceItemIdentifier(plugin.entryURL.path)
        toggle.setAccessibilityLabel("启用 \(plugin.metadata.title ?? plugin.id)")
        toggle.setContentHuggingPriority(.required, for: .horizontal)
        toggle.setContentCompressionResistancePriority(.required, for: .horizontal)
        return toggle
    }

    private func authorView(_ metadata: PluginMetadata) -> NSView? {
        guard let name = metadata.author?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
        let icon = NSImage(systemSymbolName: "person", accessibilityDescription: nil)?
            .withSymbolConfiguration(SettingsTypography.authorSymbol)
        let font = SettingsTypography.pluginMetadata
        let color = SettingsTheme.pluginMetadataText
        guard let address = metadata.authorUrl, let url = URL(string: address),
              ["https", "http"].contains(url.scheme?.lowercased() ?? ""), url.host != nil else {
            return metadataView(name, symbol: "person")
        }

        let link = DottedAuthorButton(title: name, target: self, action: #selector(openSupport(_:)))
        link.isBordered = false
        link.image = icon
        link.imagePosition = .imageLeading
        link.contentTintColor = color
        link.lineBreakMode = .byTruncatingTail
        link.attributedTitle = NSAttributedString(string: name, attributes: [
            .font: font,
            .foregroundColor: color
        ])
        link.identifier = NSUserInterfaceItemIdentifier(address)
        link.toolTip = "打开 \(name) 的主页"
        link.setAccessibilityLabel(link.toolTip)
        link.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return link
    }

    private func metadataView(_ text: String, symbol: String) -> NSView {
        let label = SettingsLabel(text)
        label.font = SettingsTypography.pluginMetadata
        label.textColor = SettingsTheme.pluginMetadataText
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let image = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
        image.symbolConfiguration = SettingsTypography.metadataSymbol
        image.contentTintColor = SettingsTheme.pluginMetadataText
        image.setAccessibilityElement(false)
        let stack = NSStackView(views: [image, label])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = SettingsLayout.metadataIconGap
        return stack
    }

    @objc private func openSupport(_ sender: NSButton) {
        guard let address = sender.identifier?.rawValue, let url = URL(string: address) else { return }
        if !NSWorkspace.shared.open(url) { showPluginError("无法打开作者主页", detail: address) }
    }

    private func showPluginError(_ title: String, detail: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = detail
        if let window = view.window { alert.beginSheetModal(for: window) } else { alert.runModal() }
    }

    @objc private func showAddPluginMenu(_ sender: NSButton) {
        let menu = NSMenu()
        for (title, action) in [("新建插件…", #selector(newPlugin)),
                                ("从 GitHub 安装…", #selector(installGitHub)),
                                ("从本地目录安装…", #selector(installDirectory))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: sender.bounds.minX, y: sender.bounds.minY - 4), in: sender)
    }

    @objc private func newPlugin() { actions.newPlugin() }
    @objc private func installGitHub() { actions.installFromGitHub() }
    @objc private func installDirectory() { actions.installFromDirectory() }

    @objc private func openPluginDirectory() {
        try? FileManager.default.createDirectory(at: AppInfo.pluginDirectory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(AppInfo.pluginDirectory)
    }


    @objc private func refresh() {
        DispatchQueue.main.async {
            guard self.drag == nil else {
                self.refreshPending = true
                return
            }
            self.rebuild()
            self.view.layoutSubtreeIfNeeded()
            self.updateGrip(at: self.view.window?.mouseLocationOutsideOfEventStream)
        }
    }

    @objc private func pluginsChanged(_ notification: Notification) {
        guard (notification.object as AnyObject?) !== self else { return }
        refresh()
    }

    @objc private func togglePlugin(_ sender: NSSwitch) {
        guard let path = sender.identifier?.rawValue else { return }
        let succeeded = PluginMetadataStore.setEnabled(sender.state == .on, forEntry: URL(fileURLWithPath: path))
        if !succeeded {
            sender.state = sender.state == .on ? .off : .on
            showPluginError("无法保存插件启用状态", detail: path)
        } else {
            NotificationCenter.default.post(name: MenuBarController.pluginsDidChangeNotification, object: nil)
        }
    }
}



final class PermissionsSettingsViewController: SettingsPageViewController {
    private var finderExtensionAllowed: Bool?
    private var automationAllowed: Bool?
    private var fullDiskAccessAllowed: Bool?
    private var notificationsAllowed: Bool?
    private var refreshInProgress = false
    private var guide: NSPanel?
    private var guideTimer: Timer?

    deinit {
        NotificationCenter.default.removeObserver(self)
        guideTimer?.invalidate()
        guide?.close()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        NotificationCenter.default.addObserver(self, selector: #selector(refreshAfterReturning),
                                               name: NSApplication.didBecomeActiveNotification, object: nil)
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        recheck()
    }

    @objc private func refreshAfterReturning() {
        closeGuide()
        if view.window?.isVisible == true { recheck() }
    }

    override func buildContent() {
        let refresh = symbolButton("arrow.clockwise", label: "刷新权限状态", action: #selector(recheck))
        refresh.toolTip = refreshInProgress ? "正在检查授权状态" : "在系统设置中修改权限后，点击这里重新检查授权状态"
        refresh.isEnabled = !refreshInProgress
        addSection("系统权限", accessory: refresh)
        addPermission("Finder 扩展", reason: "在 Finder 右键菜单中显示 FinderWand 插件。",
                      allowed: finderExtensionAllowed, tooltip: "打开扩展设置", action: #selector(openExtensions))
        addPermission("辅助功能", reason: "用于触发 Finder 原生重命名，以及处理工具栏按钮的 ⌥ 点击。",
                      allowed: AXIsProcessTrusted(), tooltip: "打开辅助功能设置", action: #selector(openAccessibility))
        addPermission("输入监控", reason: "用于识别并拦截 Finder 工具栏按钮的 ⌥ 点击。",
                      allowed: CGPreflightListenEventAccess(), tooltip: "打开输入监控设置", action: #selector(openInputMonitoring))
        addPermission("通知", reason: "用于提醒插件安装结果、执行失败和可用更新。",
                      allowed: notificationsAllowed, tooltip: "打开通知设置", action: #selector(openNotifications))
        addPermission("自动化", reason: "用于读取 Finder 窗口与选中项。终端自动化需在系统设置中单独核对。",
                      allowed: automationAllowed, tooltip: "打开自动化设置", action: #selector(openAutomation))
        addPermission("完全磁盘访问", reason: "供需要访问 macOS 受保护目录的插件使用。",
                      allowed: fullDiskAccessAllowed, tooltip: "打开完全磁盘访问设置", action: #selector(openFullDiskAccess))
    }

    private func addPermission(_ title: String, reason: String, allowed: Bool?, tooltip: String, action: Selector) {
        let caption = allowed.map { $0 ? "已授权" : "去授权" } ?? (refreshInProgress ? "检查中…" : "去核对")
        let control = button(caption, action: action)
        if allowed == true {
            let tint = SettingsTheme.permissionGranted
            control.isBordered = false
            control.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil)
            control.imagePosition = .imageLeading
            control.symbolConfiguration = SettingsTypography.permissionGrantedSymbol
            control.contentTintColor = tint
            control.attributedTitle = NSAttributedString(string: caption, attributes: [
                .font: SettingsTypography.permissionGrantedTitle,
                .foregroundColor: tint
            ])
        } else if allowed == false {
            control.bezelColor = .controlAccentColor
        }
        control.toolTip = tooltip
        control.setAccessibilityLabel("\(title)，\(caption)")
        let trailingInset = allowed == true ? SettingsLayout.permissionGrantedTrailingInset : SettingsLayout.listRowInset
        addCard(title: title, subtitle: reason, control: control, controlTrailingInset: trailingInset)
    }

    @objc private func openExtensions() {
        closeGuide()
        if #available(macOS 15, *),
           let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension?extensionItems"),
           NSWorkspace.shared.open(url) {
            showExtensionGuide()
            return
        }
        FIFinderSyncController.showExtensionManagementInterface()
        showExtensionGuide()
    }

    private func showExtensionGuide() {
        let appName = Bundle.main.bundleURL.deletingPathExtension().lastPathComponent
        showGuide(for: "Finder 扩展", toggleInstruction: "在上方找到「Finder 扩展」，开启 \(appName)")
    }
    @objc private func openAccessibility() { openPrivacy("Privacy_Accessibility", guideTitle: "辅助功能") }
    @objc private func openInputMonitoring() { openPrivacy("Privacy_ListenEvent", guideTitle: "输入监控") }
    @objc private func openAutomation() { openPrivacy("Privacy_Automation") }
    @objc private func openFullDiskAccess() { openPrivacy("Privacy_AllFiles", guideTitle: "完全磁盘访问") }
    @objc private func recheck() {
        guard !refreshInProgress else { return }
        refreshInProgress = true
        rebuild()
        Task { [weak self] in
            async let notificationSettings = UNUserNotificationCenter.current().notificationSettings()
            let (finderExtension, automation, fullDiskAccess) = await Task.detached(priority: .userInitiated) {
                (SettingsPermissionChecks.finderExtension(), SettingsPermissionChecks.finderAutomation(),
                 SettingsPermissionChecks.fullDiskAccess())
            }.value
            let notificationStatus = await notificationSettings.authorizationStatus
            guard let self else { return }
            self.finderExtensionAllowed = finderExtension
            self.automationAllowed = automation
            self.fullDiskAccessAllowed = fullDiskAccess
            switch notificationStatus {
            case .authorized, .provisional, .ephemeral: self.notificationsAllowed = true
            case .denied, .notDetermined: self.notificationsAllowed = false
            @unknown default: self.notificationsAllowed = nil
            }
            self.refreshInProgress = false
            self.rebuild()
        }
    }
    @objc private func openNotifications() { open("x-apple.systempreferences:com.apple.Notifications-Settings.extension") }

    private func openPrivacy(_ anchor: String, guideTitle: String? = nil) {
        guard open("x-apple.systempreferences:com.apple.preference.security?\(anchor)"), let guideTitle else { return }
        showGuide(for: guideTitle)
    }

    @discardableResult
    private func open(_ value: String) -> Bool {
        closeGuide()
        if let url = URL(string: value), NSWorkspace.shared.open(url) { return true }
        let alert = NSAlert()
        alert.messageText = "无法打开系统设置"
        alert.informativeText = "请从苹果菜单手动打开系统设置，以检查对应权限。"
        if let window = view.window { alert.beginSheetModal(for: window) } else { alert.runModal() }
        return false
    }

    private func showGuide(for permission: String, toggleInstruction: String? = nil) {
        closeGuide()
        let usesDrag = toggleInstruction == nil
        let size = SettingsLayout.guideSize
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.becomesKeyOnlyIfNeeded = true
        panel.hasShadow = true
        panel.title = "开启\(permission)"
        panel.isOpaque = false
        panel.backgroundColor = .clear

        let surface = NSVisualEffectView()
        surface.appearance = SettingsTheme.sidebarAppearance
        surface.material = .popover
        surface.blendingMode = .behindWindow
        surface.state = .active
        surface.wantsLayer = true
        surface.layer?.cornerRadius = SettingsLayout.guideCornerRadius
        surface.layer?.masksToBounds = true
        surface.layer?.borderWidth = 1
        surface.layer?.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor
        panel.contentView = surface

        let close = NSButton(image: NSImage(systemSymbolName: "xmark", accessibilityDescription: "关闭引导") ?? NSImage(),
                             target: self, action: #selector(closeGuide))
        close.isBordered = false
        close.bezelStyle = .inline
        close.contentTintColor = .secondaryLabelColor
        close.alphaValue = 0.65
        close.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: SettingsLayout.guideCloseSymbolSize, weight: .medium)
        close.setAccessibilityLabel("关闭引导")
        close.translatesAutoresizingMaskIntoConstraints = false

        let appURL = Bundle.main.bundleURL
        let appName = appURL.deletingPathExtension().lastPathComponent
        let arrow = NSImageView(image: NSImage(systemSymbolName: "arrow.up.circle.fill", accessibilityDescription: nil) ?? NSImage())
        arrow.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 24, weight: .medium)
        arrow.contentTintColor = .systemBlue
        arrow.translatesAutoresizingMaskIntoConstraints = false
        let instruction = NSTextField(wrappingLabelWithString: toggleInstruction ?? "拖到上方列表，然后打开开关")
        instruction.isSelectable = false
        instruction.font = .systemFont(ofSize: 14, weight: .semibold)
        instruction.maximumNumberOfLines = 2
        instruction.lineBreakMode = .byWordWrapping
        if usesDrag { instruction.toolTip = "也可点击「\(permission)」列表下方的「＋」手动添加。" }
        instruction.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(close)
        surface.addSubview(arrow)
        surface.addSubview(instruction)
        let inset = SettingsLayout.guideContentInset
        let gap = SettingsLayout.guideRowGap
        let controlSize = SettingsLayout.guideControlSize
        let instructionTrailing: NSLayoutConstraint
        if usesDrag {
            let appPill = PermissionGuideAppTile(appURL: appURL, appName: appName)
            appPill.translatesAutoresizingMaskIntoConstraints = false
            appPill.setContentCompressionResistancePriority(.required, for: .horizontal)
            surface.addSubview(appPill)
            NSLayoutConstraint.activate([
                appPill.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -SettingsLayout.guidePillOuterInset),
                appPill.centerYAnchor.constraint(equalTo: surface.centerYAnchor),
                appPill.widthAnchor.constraint(equalToConstant: appPill.preferredWidth),
                appPill.heightAnchor.constraint(equalToConstant: SettingsLayout.guidePillHeight)
            ])
            instructionTrailing = instruction.trailingAnchor.constraint(equalTo: appPill.leadingAnchor, constant: -gap)
        } else {
            instructionTrailing = instruction.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -inset)
        }
        NSLayoutConstraint.activate([
            close.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: SettingsLayout.guideCloseLeadingInset),
            close.topAnchor.constraint(equalTo: surface.topAnchor, constant: SettingsLayout.guideCloseTopInset),
            close.widthAnchor.constraint(equalToConstant: SettingsLayout.guideCloseSize),
            close.heightAnchor.constraint(equalTo: close.widthAnchor),
            arrow.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: inset),
            arrow.centerYAnchor.constraint(equalTo: surface.centerYAnchor),
            arrow.widthAnchor.constraint(equalToConstant: controlSize),
            arrow.heightAnchor.constraint(equalTo: arrow.widthAnchor),
            instruction.leadingAnchor.constraint(equalTo: arrow.trailingAnchor, constant: gap),
            instructionTrailing,
            instruction.centerYAnchor.constraint(equalTo: surface.centerYAnchor)
        ])
        guide = panel

        // 系统设置冷启动时可能尚未出现窗口。引导只在系统设置位于前台且窗口可见时驻留。
        let deadline = ProcessInfo.processInfo.systemUptime + 5
        var hasAppeared = false
        guideTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self, weak panel] timer in
            guard let self, let panel else { timer.invalidate(); return }
            if self.placeGuide(panel) {
                if !panel.isVisible { panel.orderFrontRegardless() }
                hasAppeared = true
            } else if hasAppeared || ProcessInfo.processInfo.systemUptime >= deadline {
                self.closeGuide()
            }
        }
    }

    @objc private func closeGuide() {
        guideTimer?.invalidate()
        guideTimer = nil
        guide?.close()
        guide = nil
    }

    @discardableResult
    private func placeGuide(_ panel: NSPanel) -> Bool {
        guard let primary = NSScreen.screens.first,
              let settings = NSWorkspace.shared.frontmostApplication,
              settings.bundleIdentifier == "com.apple.systempreferences",
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
              let bounds = windows.compactMap({ window -> CGRect? in
                  guard (window[kCGWindowOwnerPID as String] as? Int32) == settings.processIdentifier,
                        (window[kCGWindowLayer as String] as? Int) == 0,
                        let dictionary = window[kCGWindowBounds as String] as? [String: CGFloat],
                        let rect = CGRect(dictionaryRepresentation: dictionary as CFDictionary),
                        rect.width >= 320, rect.height >= 300 else { return nil }
                  return rect
              }).first else { return false }
        let target = NSRect(x: bounds.minX, y: primary.frame.maxY - bounds.maxY,
                            width: bounds.width, height: bounds.height)
        let screen = NSScreen.screens.max { $0.frame.intersection(target).width * $0.frame.intersection(target).height
            < $1.frame.intersection(target).width * $1.frame.intersection(target).height } ?? primary
        let visible = screen.visibleFrame.insetBy(dx: SettingsLayout.guideScreenMargin, dy: SettingsLayout.guideScreenMargin)
        let host = target.intersection(visible)
        let height = panel.frame.height
        let trailing = min(host.maxX, target.maxX - SettingsLayout.guideTrailingInset)
        let listLeading = target.minX + SettingsLayout.guideListLeadingInset
        // 列表区域过窄时，向左借空间保留说明和拖拽胶囊。
        let leading = max(host.minX, min(listLeading, trailing - SettingsLayout.guideMinimumWidth))
        let width = SettingsLayout.guideWidth(availableWidth: trailing - leading)
        guard width >= SettingsLayout.guideMinimumWidth,
              host.height >= height + SettingsLayout.guideBottomInset else { return false }
        let frame = NSRect(x: leading, y: host.minY + SettingsLayout.guideBottomInset,
                           width: width, height: height).integral
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        return true
    }
}

private enum SettingsPermissionChecks {
    static func finderExtension() -> Bool? {
        guard let extensionURL = Bundle.main.builtInPlugInsURL?.appendingPathComponent("FinderWandSync.appex"),
              let identifier = Bundle(url: extensionURL)?.bundleIdentifier else { return nil }
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pluginkit")
        process.arguments = ["-m", "-A", "-D", "-v", "-p", "com.apple.FinderSync", "-i", identifier]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0, let result = String(data: data, encoding: .utf8) else { return nil }
        let expectedPath = extensionURL.resolvingSymlinksInPath().path
        for line in result.split(whereSeparator: { $0.isNewline }) {
            let columns = line.split(separator: Character(UnicodeScalar(9)))
            guard let entry = columns.first, let path = columns.last, columns.count >= 4,
                  URL(fileURLWithPath: String(path)).resolvingSymlinksInPath().path == expectedPath else { continue }
            switch entry.first {
            case "+": return true
            case "-": return false
            default: break
            }
        }
        // 没有当前副本的明确选择记录时，系统 API 的正向结果仍可用于确认启用。
        return FIFinderSyncController.isExtensionEnabled ? true : nil
    }

    static func finderAutomation() -> Bool? {
        guard NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first != nil else { return nil }
        let finder = NSAppleEventDescriptor(bundleIdentifier: "com.apple.finder")
        switch AEDeterminePermissionToAutomateTarget(finder.aeDesc, typeWildCard, typeWildCard, false) {
        case noErr: return true
        case OSStatus(errAEEventNotPermitted), OSStatus(errAEEventWouldRequireUserConsent): return false
        default: return nil
        }
    }

    static func fullDiskAccess() -> Bool? {
        // 仅尝试打开受完全磁盘访问保护的目录句柄，不枚举目录，也不访问 TCC 数据库。
        for component in ["Library/Safari", "Library/Mail"] {
            let path = NSHomeDirectory() + "/" + component
            if let directory = opendir(path) {
                closedir(directory)
                return true
            }
            if errno == EPERM { return false }
        }
        return nil
    }
}

private final class PermissionGuideAppTile: NSStackView, NSDraggingSource {
    private let appURL: URL
    private let icon: NSImage
    let preferredWidth: CGFloat

    init(appURL: URL, appName: String) {
        self.appURL = appURL
        icon = NSWorkspace.shared.icon(forFile: appURL.path)
        let label = NSTextField(labelWithString: appName)
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        let inset = SettingsLayout.guidePillInset
        preferredWidth = SettingsLayout.guidePillWidth(labelWidth: label.intrinsicContentSize.width)
        super.init(frame: .zero)
        let imageView = NSImageView(image: icon)
        imageView.imageScaling = .scaleProportionallyUpOrDown
        orientation = .horizontal
        alignment = .centerY
        spacing = SettingsLayout.guideAppGap
        edgeInsets = NSEdgeInsets(top: 0, left: inset, bottom: 0, right: inset)
        addArrangedSubview(imageView)
        addArrangedSubview(label)
        NSLayoutConstraint.activate([
            imageView.widthAnchor.constraint(equalToConstant: SettingsLayout.guideAppIconSize),
            imageView.heightAnchor.constraint(equalTo: imageView.widthAnchor)
        ])
        wantsLayer = true
        layer?.cornerRadius = SettingsLayout.guidePillRadius
        layer?.backgroundColor = NSColor.white.withAlphaComponent(0.10).cgColor
        layer?.borderColor = NSColor.white.withAlphaComponent(0.10).cgColor
        layer?.borderWidth = 1
        toolTip = "拖动 \(appName) 到系统设置权限列表"
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(toolTip)
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}

    override func mouseDragged(with event: NSEvent) {
        let item = NSDraggingItem(pasteboardWriter: appURL as NSURL)
        let pointer = convert(event.locationInWindow, from: nil)
        let size = SettingsLayout.guideAppIconSize
        item.setDraggingFrame(NSRect(x: pointer.x - size / 2, y: pointer.y - size / 2,
                                     width: size, height: size), contents: icon)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }
}

final class AdvancedSettingsViewController: SettingsPageViewController {
    private var logSize = "计算中…"

    override func viewWillAppear() {
        super.viewWillAppear()
        PluginService.shared.logStorageSize { [weak self] size in
            self?.logSize = ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
            self?.rebuild()
        }
    }

    override func buildContent() {
        addSection("运行日志")
        addCard(title: "日志目录",
                subtitle: "\(FWRunLog.defaultDirectory.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")) · 当前 \(logSize)",
                control: symbolButtons([("doc.text", "打开今日日志", #selector(openTodayLog)),
                                        ("folder", "打开日志目录", #selector(openLogDirectory)),
                                        ("trash", "清理日志…", #selector(clearLogs))]))
        addCard(title: "保留天数", subtitle: "超过保留期的完整日期日志会被删除。",
                control: popup(AppSettings.logRetentionDayOptions.map { "\($0) 天" },
                               values: AppSettings.logRetentionDayOptions,
                               selected: AppSettings.shared.logRetentionDays,
                               action: #selector(changeRetention(_:))))
        addCard(title: "单文件大小", subtitle: "达到上限后按序号写入下一段日志。",
                control: popup(AppSettings.logSegmentByteOptions.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) },
                               values: AppSettings.logSegmentByteOptions,
                               selected: AppSettings.shared.logSegmentBytes,
                               action: #selector(changeSegmentSize(_:))))
        addSectionFooter("日志可能包含路径、选中项和插件输出。FinderWand 不会自动上传日志。")

        addSection("维护")
        addCard(title: "设置文件", subtitle: AppSettings.fileURL.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"),
                control: symbolButton("folder", label: "在 Finder 中显示设置文件", action: #selector(revealSettings)))
        addCard(title: "恢复默认设置", subtitle: "恢复终端、插件目录、日志、更新和开机自动运行；不移动插件文件。",
                control: button("恢复默认设置…", action: #selector(resetSettings)))
    }

    private func popup(_ titles: [String], values: [Int], selected: Int, action: Selector) -> NSPopUpButton {
        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        for (title, value) in zip(titles, values) {
            popup.addItem(withTitle: title)
            popup.lastItem?.representedObject = value
            if value == selected { popup.select(popup.lastItem) }
        }
        popup.target = self
        popup.action = action
        popup.controlSize = SettingsLayout.buttonControlSize
        popup.bezelStyle = .rounded
        popup.widthAnchor.constraint(greaterThanOrEqualToConstant: SettingsLayout.pickerMinimumWidth).isActive = true
        return popup
    }

    @objc private func openTodayLog() {
        let url = FWRunLog.currentLogURL
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.open(url)
        } else {
            openLogDirectory()
        }
    }

    @objc private func openLogDirectory() {
        try? FileManager.default.createDirectory(at: FWRunLog.defaultDirectory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(FWRunLog.defaultDirectory)
    }

    @objc private func revealSettings() {
        NSWorkspace.shared.activateFileViewerSelecting([AppSettings.fileURL])
    }

    @objc private func changeRetention(_ sender: NSPopUpButton) {
        guard let value = sender.selectedItem?.representedObject as? Int, AppSettings.shared.setLogRetentionDays(value) else { return }
        PluginService.shared.applyLogRetention()
    }

    @objc private func changeSegmentSize(_ sender: NSPopUpButton) {
        guard let value = sender.selectedItem?.representedObject as? Int else { return }
        AppSettings.shared.setLogSegmentBytes(value)
    }

    @objc private func clearLogs() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "清理全部运行日志？"
        alert.informativeText = "日志文件会被永久删除。后续运行仍会生成新日志。"
        alert.addButton(withTitle: "清理日志")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        PluginService.shared.clearRunLogs { [weak self] _ in
            PluginService.shared.logStorageSize { [weak self] size in
                self?.logSize = ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
                self?.rebuild()
            }
        }
    }

    @objc private func resetSettings() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "恢复默认设置？"
        alert.informativeText = "FinderWand 会恢复终端、插件目录、工具栏 App 目录、日志、更新与开机自动运行设置。目录设置会在重启后生效，现有文件保留在原处。"
        alert.addButton(withTitle: "恢复默认")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard AppSettings.shared.resetUserSettings() else {
            let failure = NSAlert()
            failure.messageText = "无法恢复默认设置"
            failure.informativeText = "请检查设置文件是否可写。"
            failure.runModal()
            return
        }
        if !LoginItemManager.shared.isEnabled, let reason = LoginItemManager.shared.enable() {
            let failure = NSAlert()
            failure.messageText = "无法恢复开机自动运行"
            failure.informativeText = reason
            failure.runModal()
        }
        UpdateChecker.shared.restartAutomaticChecks()
        PluginService.shared.applyLogRetention()
        rebuild()
    }
}

private final class QuickStartRow: NSStackView {
    let header: NSButton
    private let body: NSView
    private let chevron = NSImageView()
    var isExpanded: Bool { !body.isHidden }

    init(title: String, detail: String, target: AnyObject, action: Selector) {
        header = NSButton(title: title, target: target, action: action)
        body = NSView()
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 0
        detachesHiddenViews = true

        let heading = NSView()
        header.isBordered = false
        header.attributedTitle = NSAttributedString(string: title, attributes: [
            .font: SettingsTypography.rowTitle,
            .foregroundColor: SettingsTheme.primaryText
        ])
        header.alignment = .left
        header.translatesAutoresizingMaskIntoConstraints = false
        chevron.contentTintColor = SettingsTheme.secondaryText
        chevron.symbolConfiguration = SettingsTypography.disclosureSymbol
        chevron.setAccessibilityElement(false)
        chevron.translatesAutoresizingMaskIntoConstraints = false
        heading.addSubview(header)
        heading.addSubview(chevron)
        addArrangedSubview(heading)

        let label = SettingsLabel(detail)
        label.font = SettingsTypography.description
        label.textColor = SettingsTheme.descriptionText
        label.usesSingleLineMode = false
        label.maximumNumberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.translatesAutoresizingMaskIntoConstraints = false
        body.addSubview(label)
        addArrangedSubview(body)
        NSLayoutConstraint.activate([
            heading.widthAnchor.constraint(equalTo: widthAnchor),
            heading.heightAnchor.constraint(equalToConstant: SettingsLayout.disclosureRowHeight),
            header.leadingAnchor.constraint(equalTo: heading.leadingAnchor, constant: SettingsLayout.listRowInset),
            header.trailingAnchor.constraint(equalTo: heading.trailingAnchor, constant: -SettingsLayout.listRowInset),
            header.topAnchor.constraint(equalTo: heading.topAnchor),
            header.bottomAnchor.constraint(equalTo: heading.bottomAnchor),
            chevron.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            chevron.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            chevron.widthAnchor.constraint(equalToConstant: SettingsLayout.disclosureIconWidth),
            body.widthAnchor.constraint(equalTo: widthAnchor),
            label.leadingAnchor.constraint(equalTo: body.leadingAnchor, constant: SettingsLayout.listRowInset),
            label.trailingAnchor.constraint(equalTo: body.trailingAnchor, constant: -SettingsLayout.listRowInset),
            label.topAnchor.constraint(equalTo: body.topAnchor),
            label.bottomAnchor.constraint(equalTo: body.bottomAnchor, constant: -SettingsLayout.listRowVerticalInset)
        ])
        setExpanded(false)
    }

    required init?(coder: NSCoder) { nil }

    func setExpanded(_ expanded: Bool) {
        guard expanded != isExpanded || chevron.image == nil else { return }
        body.isHidden = !expanded
        chevron.image = NSImage(systemSymbolName: expanded ? "chevron.down" : "chevron.right", accessibilityDescription: nil)
        header.setAccessibilityExpanded(expanded)
    }
}

final class HelpSettingsViewController: SettingsPageViewController {
    var onShowDiagnostics: (() -> Void)?
    private var quickStartRows: [QuickStartRow] = []

    override func buildContent() {
        addSection("快速上手")
        quickStartRows = Self.quickStart.enumerated().map { index, step in
            let row = QuickStartRow(title: step.0, detail: step.1, target: self, action: #selector(toggleQuickStart(_:)))
            row.header.tag = index
            addRow(row)
            return row
        }

        addSection("帮助")
        addCard(title: "FinderWand Wiki", subtitle: "查看安装、插件开发、Finder 工具栏和常见问题。",
                control: symbolButton("book", label: "打开 Wiki", action: #selector(openWiki)))
        addCard(title: "项目主页", subtitle: AppInfo.repositoryURL.absoluteString,
                control: symbolButton("arrow.up.right.square", label: "打开项目主页", action: #selector(openRepository)))

        addSection("反馈")
        addCard(title: "意见反馈", subtitle: "通过邮件发送建议。",
                control: symbolButton("envelope", label: "发送意见…", action: #selector(sendSuggestion)))
        let pending = FeedbackService.unreportedReports().count
        addCard(title: "问题反馈",
                subtitle: pending > 0 ? "准备包含 \(pending) 条诊断记录的邮件草稿。发送结果由邮件客户端显示。" : "通过邮件报告问题；暂无待附加的诊断记录。",
                control: symbolButton("envelope", label: "报告问题…", action: #selector(sendIssue)))
        addCard(title: "GitHub Issues", subtitle: "公开提交问题。请不要附带含隐私信息的日志。",
                control: symbolButton("plus.bubble", label: "新建 GitHub Issue", action: #selector(openIssues)))

        addCard(title: "崩溃与卡顿记录", subtitle: "\(pending) 条待反馈",
                control: symbolButton("list.bullet.rectangle", label: "查看诊断记录", action: #selector(showDiagnostics)))
    }

    @objc private func toggleQuickStart(_ sender: NSButton) {
        let selected = quickStartRows[sender.tag]
        let expand = !selected.isExpanded
        for row in quickStartRows { row.setExpanded(row === selected && expand) }
        view.needsLayout = true
    }

    @objc private func showDiagnostics() { onShowDiagnostics?() }

    @objc private func openWiki() { NSWorkspace.shared.open(AppInfo.repositoryURL.appendingPathComponent("wiki")) }
    @objc private func openRepository() { NSWorkspace.shared.open(AppInfo.repositoryURL) }
    @objc private func openIssues() { NSWorkspace.shared.open(AppInfo.repositoryURL.appendingPathComponent("issues/new")) }
    @objc private func sendSuggestion() { FeedbackService.sendSuggestion() }

    /// 内置简短帮助，覆盖首次使用最常见的几步；完整内容见 Wiki
    private static let quickStart: [(String, String)] = [
        ("1. 启用 Finder 扩展", "在「权限与扩展」中打开 Finder 扩展，右键菜单才会出现 FinderWand 的插件。"),
        ("2. 安装或新建插件", "在「插件」页从 GitHub、本地目录安装，或用内置模板新建。GitHub 来源默认停用，检查后再启用。"),
        ("3. 使用 Finder 工具栏", "在插件详情页生成按钮，按住 ⌘ 拖到 Finder 工具栏。按住 ⌥ 点击按钮可显示完整菜单。"),
        ("4. 排查问题", "在「高级」页打开今日运行日志；插件执行失败的原因与输出都记录在这里。")
    ]
    @objc private func sendIssue() {
        FeedbackService.sendIssue()
        rebuild()
    }
}

final class DiagnosticReportsSettingsViewController: SettingsPageViewController {
    override func buildContent() {
        let reports = FeedbackService.reports()
        let pending = Set(FeedbackService.unreportedReports().map(\.url))
        addSection("诊断记录（\(reports.count)）")
        if reports.isEmpty {
            addCard(title: "暂无记录", subtitle: "系统诊断报告中没有 FinderWand 的崩溃或卡顿记录。")
        }
        for report in reports {
            let kind = report.isHang ? "卡顿" : "崩溃"
            let status = pending.contains(report.url) ? "待反馈" : "历史记录"
            let date = report.date.formatted(date: .abbreviated, time: .shortened)
            let reveal = symbolButton("folder", label: "在 Finder 中显示诊断记录", action: #selector(revealReport(_:)))
            reveal.identifier = NSUserInterfaceItemIdentifier(report.url.path)
            addCard(title: "\(kind) · \(date) · \(status)", subtitle: report.url.lastPathComponent, control: reveal)
        }
    }

    @objc private func revealReport(_ sender: NSButton) {
        guard let path = sender.identifier?.rawValue else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
}

final class AboutSettingsViewController: SettingsPageViewController {
    private let onCheckUpdates: () -> Void

    init(onCheckUpdates: @escaping () -> Void) {
        self.onCheckUpdates = onCheckUpdates
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func buildContent() {
        addSection("版本")
        addCard(title: "当前版本", subtitle: AppInfo.displayVersion,
                control: button("检查更新", action: #selector(checkUpdates)))
        let automatic = smallSwitch()
        automatic.state = AppSettings.shared.automaticUpdateChecks ? .on : .off
        automatic.target = self
        automatic.action = #selector(toggleAutomaticUpdates(_:))
        let automaticDescription = SparkleUpdater.isConfigured
            ? "定期检查并提示新版本。开发构建不会自动检查。"
            : "发现新版本时发送通知。开发构建不会自动检查。"
        addCard(title: "自动检查更新", subtitle: automaticDescription, control: automatic)
        addCard(title: "检查频率", subtitle: "仅在自动检查开启时生效。", control: updateFrequencyPopup())
        let preview = smallSwitch()
        preview.state = AppSettings.shared.receivePreviewUpdates ? .on : .off
        preview.target = self
        preview.action = #selector(togglePreviewUpdates(_:))
        addCard(title: "接收预览版", subtitle: "正式版也会检查更新的预发布版本。", control: preview)
        if !SparkleUpdater.isConfigured {
            addLegacyUpdateOptions()
        }
        addCard(title: "发布说明", subtitle: AppInfo.releaseURL.absoluteString,
                control: symbolButton("arrow.up.right.square", label: "打开 Release", action: #selector(openRelease)))
        addSection("开源许可")
        addCard(title: "源代码", subtitle: AppInfo.repositoryURL.absoluteString,
                control: symbolButton("arrow.up.right.square", label: "打开 GitHub", action: #selector(openRepository)))
        for item in OpenSourceLicenses.items {
            addCard(title: item.name, subtitle: item.license) { NSWorkspace.shared.open(item.url) }
        }
    }

    private func addLegacyUpdateOptions() {
        let autoInstall = smallSwitch()
        autoInstall.state = AppSettings.shared.autoInstallUpdates ? .on : .off
        autoInstall.target = self
        autoInstall.action = #selector(toggleAutoInstall(_:))
        addCard(title: "自动下载并安装", subtitle: "发现新版本后自动下载，下载完成后由你确认重启。", control: autoInstall)
        if let skipped = AppSettings.shared.skippedUpdateVersion {
            addCard(title: "已跳过 v\(skipped)", subtitle: "自动检查不再提醒该版本。",
                    control: button("恢复提醒", action: #selector(clearSkipped)))
        }
    }

    @objc private func checkUpdates() { onCheckUpdates() }
    @objc private func toggleAutoInstall(_ sender: NSSwitch) {
        AppSettings.shared.setAutoInstallUpdates(sender.state == .on)
    }

    @objc private func clearSkipped() {
        AppSettings.shared.setSkippedUpdateVersion(nil)
        rebuild()
    }

    @objc private func toggleAutomaticUpdates(_ sender: NSSwitch) {
        AppSettings.shared.setAutomaticUpdateChecks(sender.state == .on)
        UpdateChecker.shared.restartAutomaticChecks()
    }

    @objc private func togglePreviewUpdates(_ sender: NSSwitch) {
        if AppSettings.shared.setReceivePreviewUpdates(sender.state == .on), SparkleUpdater.isConfigured {
            SparkleUpdater.shared.updateSchedule()
        }
    }

    private func updateFrequencyPopup() -> NSPopUpButton {
        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        for days in AppSettings.updateCheckDayOptions {
            popup.addItem(withTitle: days == 1 ? "每天" : "每 \(days) 天")
            popup.lastItem?.representedObject = days
            if days == AppSettings.shared.updateCheckIntervalDays { popup.select(popup.lastItem) }
        }
        popup.target = self
        popup.action = #selector(changeUpdateFrequency(_:))
        popup.bezelStyle = .rounded
        popup.controlSize = SettingsLayout.buttonControlSize
        popup.widthAnchor.constraint(greaterThanOrEqualToConstant: SettingsLayout.pickerMinimumWidth).isActive = true
        return popup
    }

    @objc private func changeUpdateFrequency(_ sender: NSPopUpButton) {
        guard let days = sender.selectedItem?.representedObject as? Int else { return }
        AppSettings.shared.setUpdateCheckIntervalDays(days)
        UpdateChecker.shared.restartAutomaticChecks()
    }

    @objc private func openRelease() { NSWorkspace.shared.open(AppInfo.releaseURL) }
    @objc private func openRepository() { NSWorkspace.shared.open(AppInfo.repositoryURL) }
}
