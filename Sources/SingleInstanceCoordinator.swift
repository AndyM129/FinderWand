import AppKit
import Darwin

/// 保证同一 Bundle ID 同时只有一个宿主 App 实例。
enum SingleInstanceCoordinator {

    struct Candidate: Equatable {
        let processIdentifier: pid_t
        let launchDate: Date?
    }

    /// 启动时间较晚的实例胜出；启动早期缺少时间的实例优先，再用 PID 保证所有进程得出相同结论。
    static func winningProcessIdentifier(in candidates: [Candidate]) -> pid_t? {
        candidates.max { lhs, rhs in
            // 当前进程在 AppKit 事件循环开始前可能没有 launchDate，此时它正处于启动阶段，
            // 应视为比已有实例更新；若多个实例同时启动，则由 PID 决出唯一胜者。
            let lhsDate = lhs.launchDate ?? .distantFuture
            let rhsDate = rhs.launchDate ?? .distantFuture
            if lhsDate != rhsDate {
                return lhsDate < rhsDate
            }
            return lhs.processIdentifier < rhs.processIdentifier
        }?.processIdentifier
    }

    /// 让最新启动的实例替换同 Bundle ID 的旧实例。
    ///
    /// 返回 `false` 表示当前进程不是胜者，或旧实例无法终止；调用方应在创建菜单栏项前退出。
    static func prepareForLaunch(gracefulTimeout: TimeInterval = 2,
                                 forcedTimeout: TimeInterval = 1) -> Bool {
        guard let bundleIdentifier = Bundle.main.bundleIdentifier else {
            return true
        }

        // NSRunningApplication.current 在 NSApplication.shared 创建前可能返回 PID -1，
        // 此处必须直接读取当前进程的真实 PID，才能可靠地从同 Bundle ID 实例中排除自身。
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let applications = NSRunningApplication
            .runningApplications(withBundleIdentifier: bundleIdentifier)
            .filter { !$0.isTerminated }

        var candidates = applications.map {
            Candidate(processIdentifier: $0.processIdentifier, launchDate: $0.launchDate)
        }
        if !candidates.contains(where: { $0.processIdentifier == currentPID }) {
            candidates.append(Candidate(processIdentifier: currentPID, launchDate: nil))
        }
        guard winningProcessIdentifier(in: candidates) == currentPID else {
            return false
        }

        let previousPIDs = applications
            .map(\.processIdentifier)
            .filter { $0 != currentPID }
        guard !previousPIDs.isEmpty else {
            return true
        }

        // 启动守卫运行在 AppKit 事件循环之前，直接向已确认的旧 PID 发信号，
        // 避免依赖 AppKit 终止事件的投递与状态刷新。
        previousPIDs.forEach { _ = kill($0, SIGTERM) }
        if waitUntilTerminated(previousPIDs, timeout: gracefulTimeout) {
            return true
        }

        previousPIDs.filter(isProcessRunning).forEach { _ = kill($0, SIGKILL) }
        return waitUntilTerminated(previousPIDs, timeout: forcedTimeout)
    }

    private static func waitUntilTerminated(_ processIdentifiers: [pid_t],
                                            timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if processIdentifiers.allSatisfy({ !isProcessRunning($0) }) {
                return true
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        return processIdentifiers.allSatisfy { !isProcessRunning($0) }
    }

    /// 启动守卫运行在 AppKit 事件循环之前，不能依赖 NSRunningApplication 状态刷新。
    private static func isProcessRunning(_ processIdentifier: pid_t) -> Bool {
        if kill(processIdentifier, 0) == 0 {
            return true
        }
        return errno != ESRCH
    }
}
