enum FinderMenuChannel: CaseIterable {
    case distribution, development

    var hostID: String {
        switch self {
        case .distribution: return "io.github.andym129.finder-wand"
        case .development: return "io.github.andym129.dev.finder-wand"
        }
    }

    var extensionID: String { hostID + ".FinderSync" }

    var displayName: String {
        switch self {
        case .distribution: return "FinderWand"
        case .development: return "FinderWand-Dev"
        }
    }
}

enum FinderMenuRouting: Equatable {
    case hidden, launch, build

    /// 优先选有宿主的开发版，其次是有宿主的分发版。冷启动入口按分发版优先。
    static func resolve(channel: FinderMenuChannel,
                        runningHosts: Set<FinderMenuChannel>,
                        availableExtensions: Set<FinderMenuChannel>) -> Self {
        let active = runningHosts.intersection(availableExtensions)
        let owner: FinderMenuChannel?
        if active.contains(.development) {
            owner = .development
        } else if active.contains(.distribution) || availableExtensions.contains(.distribution) {
            owner = .distribution
        } else {
            owner = availableExtensions.contains(.development) ? .development : nil
        }
        guard owner == channel else { return .hidden }
        return active.contains(channel) ? .build : .launch
    }
}
