import Foundation

/// 从 GitHub Releases 响应中选择当前构建可安装的更新。
enum UpdateReleaseSelector {

    static func select(
        from object: Any,
        currentVersion: String,
        currentChannel: String,
        currentTag: String?,
        includesPreviews: Bool = false
    ) -> [String: Any]? {
        let listed: [[String: Any]]
        if let release = object as? [String: Any] {
            listed = [release]
        } else if let list = object as? [[String: Any]] {
            listed = list
        } else {
            return nil
        }
        // Releases API 按 tag 创建时间排序，补发的旧提交预览版可能排在更新的预览版前面。
        // 按发布时间（ISO 8601，可直接按字符串比较）倒序重排，缺少该字段时保持原顺序。
        let releases = listed.enumerated().sorted { lhs, rhs in
            let left = lhs.element["published_at"] as? String ?? ""
            let right = rhs.element["published_at"] as? String ?? ""
            return left == right ? lhs.offset < rhs.offset : left > right
        }.map(\.element)

        for release in releases where release["draft"] as? Bool != true {
            if release["prerelease"] as? Bool == true, currentChannel != "beta", !includesPreviews { continue }
            guard let tag = release["tag_name"] as? String else { continue }
            let version = normalizeVersion(tag)

            if isVersion(version, newerThan: currentVersion) { return release }
            guard currentChannel == "beta", version == currentVersion else { continue }

            // Releases API 按发布时间倒序。遇到当前 RC 后，其后的同版本 RC 都更旧。
            if tag == currentTag { return nil }
            if release["prerelease"] as? Bool != true { return release }
            return release
        }

        return nil
    }

    static func normalizeVersion(_ tag: String) -> String {
        var value = tag
        if value.hasPrefix("v") { value.removeFirst() }
        if let dashIndex = value.firstIndex(of: "-") {
            value = String(value[..<dashIndex])
        }
        return value
    }

    static func isVersion(_ a: String, newerThan b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }

        for index in 0 ..< max(pa.count, pb.count) {
            let x = index < pa.count ? pa[index] : 0
            let y = index < pb.count ? pb[index] : 0
            if x != y { return x > y }
        }
        return false
    }
}
