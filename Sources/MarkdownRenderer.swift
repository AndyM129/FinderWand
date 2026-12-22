import AppKit
import Markdown

/// 把 Markdown 渲染为只读富文本。解析由 swift-markdown（cmark-gfm）完成，这里只负责按设置页主题排版。
/// 支持标题、段落、强调、行内代码、代码块、引用、有序 / 无序 / 任务列表、链接、表格与分隔线。
/// 图片只显示替代文字，不加载远程资源。
enum MarkdownRenderer {
    static func render(_ markdown: String) -> NSAttributedString {
        var builder = AttributedMarkdownBuilder()
        builder.visit(Document(parsing: markdown))
        builder.trimTrailingNewlines()
        return builder.result
    }
}

private struct AttributedMarkdownBuilder: MarkupWalker {
    private(set) var result = NSMutableAttributedString()
    private var font = SettingsTypography.documentBody
    private var color = SettingsTheme.sidebarText
    private var link: URL?
    private var indent: CGFloat = 0
    private var paragraphBefore: CGFloat = 0

    private let bodyFont = SettingsTypography.documentBody
    private let codeFont = SettingsTypography.code

    // MARK: - 块级元素

    mutating func visitHeading(_ heading: Heading) {
        let headings = SettingsTypography.documentHeadings
        let saved = (font, color)
        font = headings[min(heading.level, headings.count) - 1]
        color = SettingsTheme.primaryText
        paragraphBefore = result.length == 0 ? 0 : SettingsLayout.documentHeadingGap
        descendInto(heading)
        endBlock()
        (font, color) = saved
    }

    mutating func visitParagraph(_ paragraph: Paragraph) {
        descendInto(paragraph)
        endBlock()
    }

    mutating func visitCodeBlock(_ codeBlock: CodeBlock) {
        let code = codeBlock.code.hasSuffix("\n") ? String(codeBlock.code.dropLast()) : codeBlock.code
        result.append(NSAttributedString(string: code, attributes: [
            .font: codeFont,
            .foregroundColor: SettingsTheme.primaryText,
            .backgroundColor: SettingsTheme.mainBackground,
            .paragraphStyle: paragraphStyle(spacingAfter: SettingsLayout.documentBlockGap)
        ]))
        result.append(NSAttributedString(string: "\n"))
    }

    mutating func visitBlockQuote(_ blockQuote: BlockQuote) {
        let saved = (color, indent)
        color = SettingsTheme.secondaryText
        indent += SettingsLayout.documentQuoteInset
        descendInto(blockQuote)
        (color, indent) = saved
    }

    mutating func visitUnorderedList(_ unorderedList: UnorderedList) {
        renderList(unorderedList, ordered: false, start: 1)
    }

    mutating func visitOrderedList(_ orderedList: OrderedList) {
        renderList(orderedList, ordered: true, start: Int(orderedList.startIndex))
    }

    private mutating func renderList(_ list: some ListItemContainer, ordered: Bool, start: Int) {
        let savedIndent = indent
        indent += SettingsLayout.documentListInset
        for (offset, child) in list.children.enumerated() {
            guard let item = child as? ListItem else { continue }
            let marker: String
            if let checkbox = item.checkbox {
                marker = checkbox == .checked ? "☑" : "☐"
            } else {
                marker = ordered ? "\(start + offset)." : "•"
            }
            appendRun("\(marker)\t", attributes: inlineAttributes())
            descendInto(item)
        }
        indent = savedIndent
    }

    mutating func visitTable(_ table: Markdown.Table) {
        appendTableRow(table.head.cells.map(\.plainText), header: true)
        for row in table.body.rows {
            appendTableRow(row.cells.map(\.plainText), header: false)
        }
        result.append(NSAttributedString(string: "\n"))
    }

    private mutating func appendTableRow(_ cells: [String], header: Bool) {
        let rowFont = header ? SettingsTypography.documentTableHeader : bodyFont
        result.append(NSAttributedString(string: cells.joined(separator: "  │  ") + "\n", attributes: [
            .font: rowFont,
            .foregroundColor: header ? SettingsTheme.primaryText : SettingsTheme.sidebarText,
            .paragraphStyle: paragraphStyle(spacingAfter: SettingsLayout.documentTableRowGap)
        ]))
    }

    mutating func visitThematicBreak(_ thematicBreak: ThematicBreak) {
        result.append(NSAttributedString(string: "\u{2014}\u{2014}\u{2014}\n", attributes: [
            .font: bodyFont,
            .foregroundColor: SettingsTheme.secondaryText,
            .paragraphStyle: paragraphStyle(spacingAfter: SettingsLayout.documentBlockGap)
        ]))
    }

    // MARK: - 行内元素

    mutating func visitText(_ text: Markdown.Text) {
        appendRun(text.string, attributes: inlineAttributes())
    }

    mutating func visitStrong(_ strong: Strong) {
        let saved = font
        font = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
        descendInto(strong)
        font = saved
    }

    mutating func visitEmphasis(_ emphasis: Emphasis) {
        let saved = font
        font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
        descendInto(emphasis)
        font = saved
    }

    mutating func visitStrikethrough(_ strikethrough: Strikethrough) {
        let start = result.length
        descendInto(strikethrough)
        result.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue,
                            range: NSRange(location: start, length: result.length - start))
    }

    mutating func visitInlineCode(_ inlineCode: InlineCode) {
        var attributes = inlineAttributes()
        attributes[.font] = codeFont
        attributes[.foregroundColor] = SettingsTheme.primaryText
        attributes[.backgroundColor] = SettingsTheme.mainBackground
        appendRun(inlineCode.code, attributes: attributes)
    }

    mutating func visitLink(_ link: Markdown.Link) {
        let saved = (self.link, color)
        self.link = link.destination.flatMap(URL.init(string:))
        color = .linkColor
        descendInto(link)
        (self.link, color) = saved
    }

    mutating func visitImage(_ image: Markdown.Image) {
        let alt = image.plainText.isEmpty ? "图片" : image.plainText
        appendRun("[\(alt)]", attributes: inlineAttributes())
    }

    mutating func visitSoftBreak(_ softBreak: SoftBreak) {
        appendRun(" ", attributes: inlineAttributes())
    }

    mutating func visitLineBreak(_ lineBreak: LineBreak) {
        appendRun("\n", attributes: inlineAttributes())
    }

    mutating func visitHTMLBlock(_ html: HTMLBlock) {}
    mutating func visitInlineHTML(_ inlineHTML: InlineHTML) {}

    // MARK: - 工具

    private func inlineAttributes() -> [NSAttributedString.Key: Any] {
        var attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraphStyle(spacingAfter: SettingsLayout.documentParagraphGap)
        ]
        if let link { attributes[.link] = link }
        return attributes
    }

    private func paragraphStyle(spacingAfter: CGFloat) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.paragraphSpacing = spacingAfter
        style.paragraphSpacingBefore = paragraphBefore
        style.lineSpacing = SettingsLayout.documentLineGap
        style.firstLineHeadIndent = max(indent - SettingsLayout.documentListInset, 0)
        style.headIndent = indent
        style.tabStops = [NSTextTab(textAlignment: .left, location: indent)]
        return style
    }

    private mutating func appendRun(_ string: String, attributes: [NSAttributedString.Key: Any]) {
        result.append(NSAttributedString(string: string, attributes: attributes))
    }

    private mutating func endBlock() {
        result.append(NSAttributedString(string: "\n", attributes: inlineAttributes()))
        paragraphBefore = 0
    }

    mutating func trimTrailingNewlines() {
        while result.string.hasSuffix("\n") {
            result.deleteCharacters(in: NSRange(location: result.length - 1, length: 1))
        }
    }
}
