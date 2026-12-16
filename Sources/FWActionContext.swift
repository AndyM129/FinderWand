import Foundation

/// 契约 v2 的动作期上下文解析（DESIGN.md 6.4）
///
/// 点击菜单项时，扩展在 action 中重新采集 `targetedURL()` / `selectedItemURLs()` 并随
/// action 请求回传；主 App 据此构造 `phase=action` 的新上下文与新上下文文件，
/// 不再把构建期快照当作动作输入。只有扩展明确标记读不到采集值时，才退回构建期快照。
enum FWActionContext {

    /// 构建期菜单来源：由主 App 按 `buildRequestId` 有界保存，不塞进每个 `StoredAction`。
    /// `context` 只在 `contextFallback=snapshot` 分支取用。
    struct Origin {
        let buildRequestId: String
        let context: FWContext
        /// 菜单构建时刻（扩展写 build 请求的时间），用于计算 `contextAgeMs`
        let builtAt: Date
    }

    enum Fallback {
        static let snapshot = "snapshot"
    }

    /// 从扩展 action 请求构造动作期上下文。
    /// - Parameter origin: 该菜单对应的构建期来源；丢失时无法走快照兜底。
    /// - Returns: nil 表示请求非法或「无重采样且无构建期快照」，主 App 应记日志并放弃该动作。
    static func resolve(actionRequest request: [String: Any],
                        origin: Origin?,
                        now: Date = Date()) -> FWContext? {
        guard
            let requestId = request[FWIPC.RequestKey.id] as? String,
            request[FWIPC.RequestKey.phase] as? String == FWIPC.Phase.action
        else { return nil }

        let resampled = request[FWIPC.RequestKey.resampled] as? Bool ?? false
        guard resampled else {
            guard let origin else { return nil }

            var snapshot = origin.context
            snapshot.phase = FWIPC.Phase.action
            snapshot.requestId = requestId
            snapshot.contextAgeMs = nil
            snapshot.contextFallback = Fallback.snapshot
            return snapshot
        }

        // action 中拿不到 FIMenuKind 与窗口目录，取构建期同一次菜单的语义项；
        // 重采样值（target / selected / appearance）一律以 action 请求为准。
        var merged = request
        if let origin {
            merged[FWIPC.RequestKey.menuKind] = origin.context.menuKind
            merged[FWIPC.RequestKey.entry] = origin.context.entry
            if let windowDir = origin.context.windowDir {
                merged[FWIPC.RequestKey.windowDir] = windowDir
            } else {
                merged.removeValue(forKey: FWIPC.RequestKey.windowDir)
            }
        }

        guard var context = FWContext(request: merged) else { return nil }
        context.phase = FWIPC.Phase.action
        context.requestId = requestId
        // 元信息层沿用构建期来源；宿主随后用菜单项所属的插件信息覆盖 plugin
        context.plugin = origin?.context.plugin
        context.app = origin?.context.app
        context.contextAgeMs = origin.map { ageMs(since: $0.builtAt, now: now) }
        context.contextFallback = nil
        return context
    }

    /// 工具栏入口没有扩展 action 请求：点击时已由 AppleScript 读到当前 Finder 窗口与选中项，
    /// 直接在该上下文之上标 `phase=action`，并按插件运行起点记 `contextAgeMs`。
    static func toolbar(context: FWContext,
                        builtAt: Date,
                        now: Date = Date()) -> FWContext {
        var value = context
        value.phase = FWIPC.Phase.action
        value.requestId = UUID().uuidString
        value.contextAgeMs = ageMs(since: builtAt, now: now)
        value.contextFallback = nil
        return value
    }

    private static func ageMs(since build: Date, now: Date) -> Int {
        Int(max(0, (now.timeIntervalSince(build) * 1000).rounded()))
    }
}
