import Foundation

/// 工具栏从 Finder 采集到的原始路径集合。
struct FinderToolbarSample: Codable, Equatable {
    let currentDir: String
    let selected: [String]
    var windowID: Int? = nil
}

/// Finder Apple Event 与 Swift 上下文之间的无损 JSON 边界。
enum FinderToolbarContextBridge {
    /// JXA 直接返回 JSON，避免以换行分隔路径时损坏合法文件名。
    static let script = #"""
    ObjC.import("Foundation");

    function filePath(value) {
        if (!value) return null;
        const url = $.NSURL.URLWithString(String(value));
        return url ? ObjC.unwrap(url.path) : null;
    }

    function run() {
        const finder = Application("Finder");
        let currentDir = ObjC.unwrap($.NSHomeDirectory()) + "/Desktop";
        let windowID = null;

        try {
            const windows = finder.windows();
            if (windows.length > 0) {
                windowID = windows[0].id();
                const path = filePath(windows[0].target().url());
                if (path) currentDir = path;
            }
        } catch (_) {}

        const selected = [];
        try {
            finder.selection().forEach(function(item) {
                try {
                    const path = filePath(item.url());
                    if (path) selected.push(path);
                } catch (_) {}
            });
        } catch (_) {}

        return JSON.stringify({currentDir: currentDir, selected: selected, windowID: windowID});
    }
    """#

    static func decode(_ output: String) -> FinderToolbarSample? {
        let decoder = JSONDecoder()
        let candidates = [output] + output.components(separatedBy: .newlines).reversed()
        for candidate in candidates {
            guard let data = candidate.data(using: .utf8),
                  let sample = try? decoder.decode(FinderToolbarSample.self, from: data),
                  !sample.currentDir.isEmpty else { continue }
            return sample
        }
        return nil
    }
}
