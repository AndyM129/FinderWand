import AppKit

/// 横向排列标签，宽度不足时自动换行；高度随行数变化，供自动布局读取。
final class WrappingChipsView: NSView {
    private let chips: [NSView]
    private let spacing: CGFloat = 6
    private let lineSpacing: CGFloat = 6
    /// 高度约束由当前宽度推算；用约束而非 intrinsicContentSize，测量时也能拿到正确高度
    private var heightConstraint: NSLayoutConstraint?
    private var lastWidth: CGFloat = -1

    override var isFlipped: Bool { true }

    init(chips: [NSView]) {
        self.chips = chips
        super.init(frame: .zero)
        chips.forEach { chip in
            chip.translatesAutoresizingMaskIntoConstraints = true
            addSubview(chip)
        }
        let height = heightAnchor.constraint(equalToConstant: Self.lineHeight(chips))
        height.priority = .required
        height.isActive = true
        heightConstraint = height
    }

    required init?(coder: NSCoder) { nil }

    /// 单行时的高度，作为宽度未知前的初值
    private static func lineHeight(_ chips: [NSView]) -> CGFloat {
        chips.map { $0.fittingSize.height }.max() ?? 0
    }

    override func layout() {
        super.layout()
        guard abs(bounds.width - lastWidth) > 0.5 else { return }
        lastWidth = bounds.width
        let height = arrange(width: bounds.width)
        if let heightConstraint, abs(heightConstraint.constant - height) > 0.5 {
            heightConstraint.constant = height
            superview?.needsLayout = true
        }
    }

    /// 按给定宽度摆放标签并返回所需总高度。
    @discardableResult
    private func arrange(width: CGFloat) -> CGFloat {
        guard width > 0 else { return heightConstraint?.constant ?? 0 }
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        for chip in chips {
            let size = chip.fittingSize
            if x > 0, x + size.width > width {
                x = 0
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            chip.frame = NSRect(x: x, y: y, width: min(size.width, width), height: size.height)
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        return chips.isEmpty ? 0 : y + lineHeight
    }
}

/// 只读展示 `main.sh` 时的轻量 Shell 语法着色：注释、字符串、变量、关键字。
enum ShellHighlighter {
    private static let keywords = [
        "if", "then", "else", "elif", "fi", "for", "while", "until", "do", "done",
        "case", "esac", "in", "function", "return", "local", "export", "readonly", "exit", "shift"
    ]

    static func highlight(_ source: String, font: NSFont, baseColor: NSColor) -> NSAttributedString {
        let text = NSMutableAttributedString(string: source, attributes: [.font: font, .foregroundColor: baseColor])
        let whole = NSRange(location: 0, length: text.length)
        let keywordPattern = "\\b(" + keywords.joined(separator: "|") + ")\\b"
        apply(keywordPattern, color: NSColor.systemPink, to: text, in: whole)
        apply(#"\$\{[^}]*\}|\$[A-Za-z_][A-Za-z0-9_]*|\$[0-9@#?*!$-]"#, color: NSColor.systemTeal, to: text, in: whole)
        apply(#""(?:\\.|[^"\\])*"|'[^']*'"#, color: NSColor.systemGreen, to: text, in: whole)
        // 注释最后处理，覆盖注释内被误判的关键字与字符串；`#` 必须位于行首或空白之后，避免误伤 `$#`、`${#var}`。
        apply(#"(?m)(?:^|(?<=\s))#.*$"#, color: SettingsTheme.secondaryText, to: text, in: whole)
        return text
    }

    private static func apply(_ pattern: String, color: NSColor, to text: NSMutableAttributedString, in range: NSRange) {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return }
        for match in regex.matches(in: text.string, range: range) {
            text.addAttribute(.foregroundColor, value: color, range: match.range)
        }
    }
}
