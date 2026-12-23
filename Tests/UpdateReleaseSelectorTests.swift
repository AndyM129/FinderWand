import XCTest

final class UpdateReleaseSelectorTests: XCTestCase {

    func testStableBuildSelectsNewerStableRelease() throws {
        let release = makeRelease(tag: "v2.0.0", prerelease: false)
        let selected = UpdateReleaseSelector.select(
            from: release, currentVersion: "1.6.0", currentChannel: "stable", currentTag: "v1.6.0"
        )
        XCTAssertEqual(selected?["tag_name"] as? String, "v2.0.0")
    }

    func testBetaBuildSelectsStableReleaseWithSameMarketingVersion() throws {
        let releases = [
            makeRelease(tag: "v2.0.0", prerelease: false),
            makeRelease(tag: "v2.0.0-beta-abc-20261217", prerelease: true)
        ]
        let selected = UpdateReleaseSelector.select(
            from: releases,
            currentVersion: "2.0.0",
            currentChannel: "beta",
            currentTag: "v2.0.0-beta-abc-20261217"
        )
        XCTAssertEqual(selected?["tag_name"] as? String, "v2.0.0")
    }

    func testBetaBuildDoesNotDowngradeToOlderPrerelease() throws {
        let currentTag = "v2.0.0-beta-new-20261217"
        let releases = [
            makeRelease(tag: currentTag, prerelease: true),
            makeRelease(tag: "v2.0.0-beta-old-20261216", prerelease: true)
        ]
        let selected = UpdateReleaseSelector.select(
            from: releases, currentVersion: "2.0.0", currentChannel: "beta", currentTag: currentTag
        )
        XCTAssertNil(selected)
    }

    func testStableBuildIgnoresPreviewWhenDisabled() {
        let releases = [makeRelease(tag: "v2.1.0-beta-abc-20261221", prerelease: true)]
        let selected = UpdateReleaseSelector.select(
            from: releases, currentVersion: "2.0.0", currentChannel: "stable", currentTag: "v2.0.0"
        )
        XCTAssertNil(selected)
    }

    func testStableBuildCanSelectPreviewWhenEnabled() {
        let releases = [makeRelease(tag: "v2.1.0-beta-abc-20261221", prerelease: true)]
        let selected = UpdateReleaseSelector.select(
            from: releases,
            currentVersion: "2.0.0",
            currentChannel: "stable",
            currentTag: "v2.0.0",
            includesPreviews: true
        )
        XCTAssertEqual(selected?["tag_name"] as? String, "v2.1.0-beta-abc-20261221")
    }

    func testPreviewSelectionUsesLatestPublishedRelease() {
        var older = makeRelease(tag: "v2.2.0-beta-a547a63-20261223161346", prerelease: true)
        older["published_at"] = "2026-12-23T08:15:25Z"
        var newer = makeRelease(tag: "v2.2.0-beta-29fe5e9-20261223173317", prerelease: true)
        newer["published_at"] = "2026-12-23T09:35:28Z"
        let selected = UpdateReleaseSelector.select(
            from: [older, newer],
            currentVersion: "2.1.0",
            currentChannel: "dev",
            currentTag: nil,
            includesPreviews: true
        )
        XCTAssertEqual(selected?["tag_name"] as? String, "v2.2.0-beta-29fe5e9-20261223173317")
    }

    private func makeRelease(tag: String, prerelease: Bool) -> [String: Any] {
        ["tag_name": tag, "prerelease": prerelease, "draft": false]
    }
}
