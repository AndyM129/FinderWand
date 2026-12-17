import AppKit

/// FinderWand 菜单项图标的统一尺寸与渲染入口。
enum MenuItemImage {
    static let pointSize: CGFloat = 16

    /// 按系统菜单尺寸生成 SF Symbol，保留符号自身宽高比。
    static func symbol(named name: String, accessibilityDescription: String?, color: NSColor? = nil) -> NSImage? {
        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: accessibilityDescription) else {
            return nil
        }

        var configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)
        if let color {
            configuration = configuration.applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        }
        let image = base.withSymbolConfiguration(configuration) ?? base
        let longestSide = max(image.size.width, image.size.height)
        if longestSide > pointSize {
            let scale = pointSize / longestSide
            image.size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        }
        return image
    }
}
