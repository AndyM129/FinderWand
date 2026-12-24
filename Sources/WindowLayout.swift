import Foundation

/// 点数或屏幕可用区域的比例。
enum WindowDimension: Equatable {
    case points(CGFloat)
    case fraction(CGFloat)

    init?(_ text: Substring) {
        let value = text.trimmingCharacters(in: .whitespaces)
        let fraction: Double
        if value.hasSuffix("%"), let percent = Double(value.dropLast()) {
            fraction = percent / 100
        } else if value.contains("/") {
            let parts = value.split(separator: "/", omittingEmptySubsequences: false)
            guard parts.count == 2, let numerator = Double(parts[0]),
                  let denominator = Double(parts[1]), denominator.isFinite, denominator > 0 else { return nil }
            fraction = numerator / denominator
        } else {
            guard let points = Double(value), points.isFinite, points >= 0 else { return nil }
            self = .points(points)
            return
        }
        guard fraction.isFinite, (0...1).contains(fraction) else { return nil }
        self = .fraction(fraction)
    }

    func resolve(in extent: CGFloat) -> CGFloat {
        switch self {
        case .points(let value): return value
        case .fraction(let value): return value * extent
        }
    }
}

struct WindowFrame: Equatable {
    let x: WindowDimension
    let y: WindowDimension
    let width: WindowDimension
    let height: WindowDimension

    init?(_ text: String) {
        let parts = text.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count == 4, let x = WindowDimension(parts[0]), let y = WindowDimension(parts[1]),
              let width = WindowDimension(parts[2]), let height = WindowDimension(parts[3]) else { return nil }
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    func resolve(in screen: CGRect) -> CGRect {
        CGRect(x: screen.minX + x.resolve(in: screen.width),
               y: screen.minY + y.resolve(in: screen.height),
               width: width.resolve(in: screen.width),
               height: height.resolve(in: screen.height))
    }
}

/// 坐标以主屏左上角为原点，y 轴向下。
struct WindowPlacement: Equatable {
    let finder: CGRect?
    let opened: CGRect?
}

enum WindowLayout: Equatable {
    enum Edge: String {
        case left, right, top, bottom
    }

    case split(Edge, WindowDimension)
    case frames(finder: WindowFrame?, opened: WindowFrame?)
    case center
    case invalid(String)

    init?(parameters: [String: String]) {
        let direction = parameters["split"]?.lowercased()
        let size = parameters["splitSize"]
        let hasFrames = parameters["finderFrame"] != nil || parameters["openWindowFrame"] != nil
        let hasSplit = direction != nil && direction != "false"
        if hasSplit || size != nil {
            guard !hasFrames else { self = .invalid("split 与窗口坐标不能同时使用"); return }
            if direction == "center", size == nil { self = .center; return }
            let edge: Edge?
            switch direction ?? "" {
            case "true", "vertical": edge = .bottom
            case "horizontal": edge = .right
            default: edge = direction.flatMap(Edge.init(rawValue:))
            }
            guard let edge, let dimension = WindowDimension(Substring(size ?? "50%")) else {
                self = .invalid("split 或 splitSize 格式无效")
                return
            }
            self = .split(edge, dimension)
        } else if hasFrames {
            let finder = parameters["finderFrame"].flatMap(WindowFrame.init)
            let opened = parameters["openWindowFrame"].flatMap(WindowFrame.init)
            guard (parameters["finderFrame"] == nil || finder != nil),
                  (parameters["openWindowFrame"] == nil || opened != nil) else {
                self = .invalid("finderFrame 或 openWindowFrame 格式无效")
                return
            }
            self = .frames(finder: finder, opened: opened)
        } else {
            return nil
        }
    }

    var movesFinder: Bool {
        switch self {
        case .split: return true
        case .frames(let finder, _): return finder != nil
        case .center, .invalid: return false
        }
    }

    func resolve(in screen: CGRect) -> WindowPlacement? {
        let placement: WindowPlacement
        switch self {
        case .invalid: return nil
        case .split(let edge, let dimension):
            let horizontal = edge == .left || edge == .right
            let extent = horizontal ? screen.width : screen.height
            let size = dimension.resolve(in: extent)
            guard size > 0, size < extent else { return nil }
            let startsAtOrigin = edge == .left || edge == .top
            let firstExtent = (startsAtOrigin ? size : extent - size).rounded(.down)
            let parts = screen.divided(atDistance: firstExtent, from: horizontal ? .minXEdge : .minYEdge)
            placement = WindowPlacement(finder: startsAtOrigin ? parts.remainder : parts.slice,
                                        opened: startsAtOrigin ? parts.slice : parts.remainder)
        case .frames(let finder, let opened):
            placement = WindowPlacement(finder: finder?.resolve(in: screen), opened: opened?.resolve(in: screen))
        case .center:
            var height = (screen.height * 0.8).rounded(.down)
            var width = (height * 1.5).rounded(.down)
            if width > screen.width {
                width = screen.width
                height = (width / 1.5).rounded(.down)
            }
            placement = WindowPlacement(finder: nil, opened: CGRect(
                x: screen.minX + ((screen.width - width) / 2).rounded(.down),
                y: screen.minY + ((screen.height - height) / 2).rounded(.down), width: width, height: height))
        }
        for rect in [placement.finder, placement.opened].compactMap({ $0 }) {
            guard rect.width >= 1, rect.height >= 1, screen.contains(rect) else { return nil }
        }
        return placement
    }
}
