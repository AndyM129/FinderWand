import AppKit

/// 设置窗口使用的深灰配色。底色、表面、交互状态与文字层级各自命名，便于独立调整。
/// 原生控件的强调色、链接色与系统材质沿用 AppKit，以随系统偏好变化。
enum SettingsTheme {
    // 毛玻璃只叠一层半透明染色，正文和卡片使用实色以保持文字可读性。
    static let sidebarAppearance = NSAppearance(named: .darkAqua)
    static let sidebarMaterial: NSVisualEffectView.Material = .sidebar
    static let sidebarBlending: NSVisualEffectView.BlendingMode = .behindWindow
    static let sidebarTint = NSColor(srgbRed: 0.145, green: 0.145, blue: 0.145, alpha: 0.54)
    static let mainBackground = NSColor(srgbRed: 0.094, green: 0.094, blue: 0.094, alpha: 1)
    static let cardBackground = NSColor(srgbRed: 0.141, green: 0.141, blue: 0.141, alpha: 1)
    static let windowDivider = NSColor(srgbRed: 0.16, green: 0.16, blue: 0.16, alpha: 1)
    static let sidebarSelection = NSColor(srgbRed: 0.22, green: 0.22, blue: 0.22, alpha: 1)
    static let sidebarHover = NSColor(srgbRed: 0.188, green: 0.188, blue: 0.188, alpha: 1)
    // 边栏开关和历史导航共用常态色，禁用态由 AppKit 自动弱化。
    static let titlebarButtonTint = NSColor(calibratedWhite: 0.60, alpha: 1)

    // 分隔线和输入框表面当前亮度相同，分别维护各自的用途。
    static let pathFieldBackground = NSColor(calibratedWhite: 1, alpha: 0.045)
    static let divider = NSColor(calibratedWhite: 1, alpha: 0.045)
    static let primaryText = NSColor(calibratedWhite: 0.94, alpha: 1)
    static let sectionText = NSColor(srgbRed: 0.69, green: 0.69, blue: 0.69, alpha: 1)
    static let descriptionText = NSColor(srgbRed: 0.65, green: 0.65, blue: 0.65, alpha: 1)
    static let sidebarText = NSColor(calibratedWhite: 0.84, alpha: 1)
    static let secondaryText = NSColor(calibratedWhite: 0.57, alpha: 1)
    static let pluginMetadataText = NSColor(srgbRed: 0.54, green: 0.54, blue: 0.54, alpha: 1)
    static let pluginReorderSurface = NSColor(calibratedWhite: 0.18, alpha: 1)
    static let authorUnderline = pluginMetadataText.withAlphaComponent(0.34)
    // 已授权状态共用成功色，图标和文字在深色卡片上保持一致。
    static let permissionGranted = NSColor.systemGreen

    static let codeKeyword = NSColor.systemPink
    static let codeVariable = NSColor.systemTeal
    static let codeString = NSColor.systemGreen
}

/// 自绘文字按信息层级选择角色。原生按钮和开关的字体由 AppKit 根据控制尺寸决定。
enum SettingsTypography {
    static let pageTitle = NSFont.systemFont(ofSize: 27, weight: .bold)
    static let brandTitle = NSFont.systemFont(ofSize: 22, weight: .bold)
    static let sectionTitle = NSFont.systemFont(ofSize: 13, weight: .semibold)
    static let rowTitle = NSFont.systemFont(ofSize: 14, weight: .semibold)
    static let description = NSFont.systemFont(ofSize: 12, weight: .regular)
    static let caption = NSFont.systemFont(ofSize: 12)
    static let metadata = NSFont.systemFont(ofSize: 11, weight: .medium)

    /// 版本号优先沿用元信息字号，整行放不下时按侧栏可用宽度缩小。
    static func sidebarVersion(for text: String) -> NSFont {
        let availableWidth = SettingsLayout.sidebarWidth - 2 * SettingsLayout.sidebarVersionInset - 4
        let textWidth = (text as NSString).size(withAttributes: [.font: metadata]).width
        guard textWidth > availableWidth else { return metadata }
        return .systemFont(ofSize: floor(metadata.pointSize * availableWidth / textWidth), weight: .medium)
    }
    static let pluginMetadata = NSFont.systemFont(ofSize: 11, weight: .regular)
    static let pathValue = NSFont.systemFont(ofSize: 13)
    static let permissionGrantedTitle = NSFont.systemFont(ofSize: 13, weight: .semibold)
    static let detailKey = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    static let code = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)

    // 插件说明文档独立于设置项文字，可单独调整正文和标题层级。
    static let documentBody = NSFont.systemFont(ofSize: 13)
    static let documentTableHeader = NSFont.systemFont(ofSize: 13, weight: .semibold)
    static let documentHeadings = [20, 17, 15, 14, 13, 13].map { NSFont.systemFont(ofSize: CGFloat($0), weight: .semibold) }

    // SF Symbols 的点数是图形尺寸，点击区域由布局层单独定义。
    static let titlebarSymbol = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
    static let sidebarSymbol = NSImage.SymbolConfiguration(pointSize: 16, weight: .medium)
    static let rowActionSymbol = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
    static let permissionGrantedSymbol = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
    static let pluginPlaceholderSymbol = NSImage.SymbolConfiguration(pointSize: 18, weight: .medium)
    static let pluginHeaderPlaceholderSymbol = NSImage.SymbolConfiguration(pointSize: 22, weight: .medium)
    static let pluginHeaderActionSymbol = NSImage.SymbolConfiguration(pointSize: 15, weight: .regular)
    static let authorSymbol = NSImage.SymbolConfiguration(pointSize: 11, weight: .regular)
    static let metadataSymbol = NSImage.SymbolConfiguration(pointSize: 10, weight: .regular)
    static let pluginReorderSymbol = NSImage.SymbolConfiguration(pointSize: 9, weight: .semibold)
    static let disclosureSymbol = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
}

/// 基础间距以 4 pt 为一格。紧凑控件可用半格，细线和文字光学间距按实际绘制需要取值。
/// 页面应引用下方的语义尺寸，只有新增组件规格时才直接使用基础栅格。
private enum SettingsGrid {
    static let unit: CGFloat = 4
    static let half = unit / 2
    static func span(_ count: CGFloat) -> CGFloat { count * unit }
}

/// 设置窗口采用固定侧栏与弹性正文两列。标题和列表共用正文边线，
/// 分区标题、行文字、页脚和右侧操作共用列表内边线。
enum SettingsLayout {
    // 窗口与标题栏。原生窗口按钮由 AppKit 排布，回退值仅在系统坐标暂不可用时使用。
    static let initialWindowSize = NSSize(width: SettingsGrid.span(240), height: SettingsGrid.span(160))
    static let minimumWindowSize = NSSize(width: SettingsGrid.span(195), height: SettingsGrid.span(135))
    static let sidebarWidth = SettingsGrid.span(64)
    static let titlebarFallbackCenter = SettingsGrid.span(4) + SettingsGrid.half
    static let titlebarButtonSize = SettingsGrid.span(5) + SettingsGrid.half
    static let titlebarButtonGap = SettingsGrid.span(2)
    static let titlebarHistoryWidth = titlebarButtonSize * 2 + titlebarButtonGap
    static let titlebarTrailingInset = SettingsGrid.unit + SettingsGrid.half
    // 开关以系统窗口按钮的右缘为起点。回退位置用于系统按钮暂不可见时。
    static let sidebarToggleGap = SettingsGrid.span(4)
    static let sidebarToggleFallbackLeading = SettingsGrid.span(21)
    static let titlebarBrandClearance = SettingsGrid.span(4)
    static let sidebarBrandTop = SettingsGrid.span(16)
    static let sidebarBrandInset = SettingsGrid.span(3)
    static let sidebarBrandGap = SettingsGrid.span(2) + SettingsGrid.half
    static let sidebarBrandIconSize = SettingsGrid.span(13)
    static let sidebarBrandIconRadius = SettingsGrid.span(3)
    static let sidebarNavigationTop = SettingsGrid.span(8)
    static let sidebarNavigationLeading = SettingsGrid.span(4) + SettingsGrid.half
    static let sidebarNavigationTrailing = SettingsGrid.span(3) + SettingsGrid.half
    static let sidebarItemGap = SettingsGrid.unit
    static let sidebarItemHeight = SettingsGrid.span(10) + SettingsGrid.half
    static let sidebarItemRadius = SettingsGrid.span(2) + SettingsGrid.half
    static let sidebarItemIconSize = SettingsGrid.span(4) + SettingsGrid.half
    static let sidebarItemInset = SettingsGrid.span(3) + SettingsGrid.half
    static let sidebarItemLabelGap = SettingsGrid.span(3)
    static let sidebarVersionInset = SettingsGrid.span(4)
    static let sidebarVersionBottom = SettingsGrid.span(5)

    // 页头与列表。普通行预留一行标题和两行描述。路径行额外容纳输入框与操作。
    static let headerTopInset = SettingsGrid.span(8)
    static let headerIconSize = SettingsGrid.span(8)
    static let headerIconGap = SettingsGrid.span(3)
    static let headerAccessoryGap = SettingsGrid.span(4)
    static let headerFadeHeight = SettingsGrid.span(10)
    static let contentBottomInset = SettingsGrid.span(8) + SettingsGrid.half
    static let contentHorizontalInset = SettingsGrid.span(8) + SettingsGrid.half
    static let sectionGap = SettingsGrid.span(6)
    static let sectionHeaderHeight = SettingsGrid.span(7)
    static let sectionAccessoryGap = SettingsGrid.span(2)
    static let sectionFooterGap = SettingsGrid.span(2)
    static let cardRadius = SettingsGrid.span(4)
    static let listRowInset = SettingsGrid.span(4) + SettingsGrid.half
    static let listRowHeight = SettingsGrid.span(17) + SettingsGrid.half
    static let listRowVerticalInset = SettingsGrid.span(3)
    static let listRowIconSize = SettingsGrid.span(8)
    static let listRowIconGap = SettingsGrid.span(3)
    // 把手的命中区域放在原有左侧留白内，图标位置保持不变。
    static let pluginReorderHandleHeight = SettingsGrid.span(8)
    static let pluginReorderCornerRadius = SettingsGrid.span(2)
    static let listControlGap = SettingsGrid.span(4)
    // 无边框状态向内收一格，让图标和文字整体对准权限操作列。
    static let permissionGrantedTrailingInset = listRowInset + SettingsGrid.unit
    static let rowMetadataGap = SettingsGrid.unit + SettingsGrid.half
    static let rowDescriptionLines = 2
    /// 标题和描述之间按文字基线视觉留白，也用于侧栏应用名与副标题。
    static let textLineGap: CGFloat = 3
    /// 1 pt 细线和点状下划线是绘制尺寸，独立于排版栅格。
    static let separatorThickness: CGFloat = 1
    static let authorDotSize: CGFloat = 1
    static let authorDotPitch: CGFloat = 2.8
    static let pluginMetadataGap = SettingsGrid.span(2)
    static let metadataIconGap: CGFloat = 3

    // 操作、输入框与折叠行。原生控件保留系统尺寸等级，只约束分配给控件的布局空间。
    static let switchControlSize: NSControl.ControlSize = .small
    static let buttonControlSize: NSControl.ControlSize = .regular
    static let symbolButtonSize = SettingsGrid.span(7)
    static let symbolButtonGap = SettingsGrid.unit
    static let pickerMinimumWidth = SettingsGrid.span(27) + SettingsGrid.half
    static let terminalPickerMinimumWidth = SettingsGrid.span(33)
    static let pathRowHeight = SettingsGrid.span(28)
    static let pathPendingStatusHeight = SettingsGrid.span(5)
    static let pathFieldHeight = SettingsGrid.span(8)
    static let pathFieldRadius = SettingsGrid.span(2)
    static let pathFieldTextInset = SettingsGrid.span(2) + SettingsGrid.half
    static let pathRevealInset = SettingsGrid.unit
    static let pathActionGap = SettingsGrid.span(2)
    static let pathTextGap = SettingsGrid.unit
    static let pathFieldTopGap = SettingsGrid.span(2)
    static let disclosureRowHeight = SettingsGrid.span(12)
    static let disclosureIconWidth = SettingsGrid.span(3)

    // 插件详情有紧凑工具条与可伸展的键值行。键值行让长文案自然换行。
    // 插件图标按 2× 渲染，显示尺寸由窗口页头控制。
    static let pluginHeaderIconRasterSize = headerIconSize * 2
    static let pluginHeaderActionSize = SettingsGrid.span(6) + SettingsGrid.half
    static let pluginHeaderActionGap = SettingsGrid.span(2) + SettingsGrid.half
    static let pluginHeaderTabsGap = SettingsGrid.span(4)
    static let pluginSummaryToTabs = SettingsGrid.span(5) + SettingsGrid.half
    static let pluginTabsToContent = SettingsGrid.span(4)
    static let pluginSummaryGap = SettingsGrid.span(2)
    static let pluginSummaryBadgeTop = SettingsGrid.span(3)
    static let pluginDescriptionMaxWidth = SettingsGrid.span(155)
    static let badgeHeight = SettingsGrid.span(5)
    static let badgeRadius = SettingsGrid.span(2)
    static let badgeInset = SettingsGrid.span(2)
    static let badgeGap = SettingsGrid.unit + SettingsGrid.half
    static let badgeLineGap = SettingsGrid.unit + SettingsGrid.half
    static let editorToolbarHeight = SettingsGrid.span(7)
    static let editorActionGap = SettingsGrid.span(2)
    static let editorStatusGap = SettingsGrid.span(3)
    static let editorMinimumHeight = SettingsGrid.span(30)
    static let editorTextInset = NSSize(width: listRowInset, height: SettingsGrid.span(4))
    static let editorMenuGap = SettingsGrid.unit
    static let detailKeyWidth = SettingsGrid.span(30)
    static let detailKeyGap = SettingsGrid.span(3)
    static let detailValueVerticalInset = SettingsGrid.span(2)
    static let detailRowMinimumHeight = SettingsGrid.span(10)

    // 插件说明文档的段落节奏与缩进。
    static let documentHeadingGap = SettingsGrid.span(2) + SettingsGrid.half
    static let documentBlockGap = SettingsGrid.span(2) + SettingsGrid.half
    static let documentParagraphGap = SettingsGrid.span(2)
    static let documentTableRowGap = SettingsGrid.unit
    static let documentLineGap = SettingsGrid.half
    static let documentQuoteInset = SettingsGrid.span(3) + SettingsGrid.half
    static let documentListInset = SettingsGrid.span(4) + SettingsGrid.half

    // 权限引导贴在系统设置窗口底部，保持视频中的横向提示条形态。
    static let guideSize = NSSize(width: SettingsGrid.span(120), height: SettingsGrid.span(18))
    static let guideMinimumWidth = SettingsGrid.span(86)
    static let guideContentInset = SettingsGrid.span(4)
    static let guideRowGap = SettingsGrid.span(3)
    static let guideControlSize = SettingsGrid.span(6)
    static let guideCloseSize = SettingsGrid.span(4)
    static let guideCloseSymbolSize = SettingsGrid.span(2) + SettingsGrid.half
    static let guideCloseTopInset = SettingsGrid.span(1)
    static let guideCloseLeadingInset = SettingsGrid.span(2)
    static let guidePillInset = SettingsGrid.span(3)
    static let guidePillOuterInset = SettingsGrid.span(4)
    // 系统设置的侧栏与列表外边距，按当前窗口实测位置取整到栅格。
    static let guideListLeadingInset = SettingsGrid.span(61)
    static let guideTrailingInset = SettingsGrid.span(5)
    static let guideAppIconSize = SettingsGrid.span(6)
    static let guideAppGap = SettingsGrid.span(2)
    static let guidePillHeight = guideSize.height - 2 * guidePillOuterInset
    static let guidePillRadius = SettingsGrid.span(3)
    static let guideCornerRadius = SettingsGrid.span(4)
    static let guideScreenMargin = SettingsGrid.span(3)
    static let guideBottomInset = SettingsGrid.span(3)

    static func guidePillWidth(labelWidth: CGFloat) -> CGFloat {
        let width = labelWidth + guideAppIconSize + guideAppGap + 2 * guidePillInset
        return SettingsGrid.span(ceil(width / SettingsGrid.unit))
    }

    static func guideWidth(availableWidth: CGFloat) -> CGFloat {
        SettingsGrid.span(floor(availableWidth / SettingsGrid.unit))
    }
}

/// 边栏与标题栏历史按钮共用一次布局过渡。
enum SettingsMotion {
    static let pluginReorderDuration: TimeInterval = 0.2
    static let sidebarDuration: TimeInterval = 0.25
    static let sidebarTiming = CAMediaTimingFunction(name: .easeInEaseOut)
}
