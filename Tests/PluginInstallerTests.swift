import XCTest

final class PluginInstallerTests: XCTestCase {

    private var root: URL!
    private var plugins: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FinderWandPluginInstallerTests-\(UUID().uuidString)", isDirectory: true)
        plugins = root.appendingPathComponent("plugins", isDirectory: true)
        try FileManager.default.createDirectory(at: plugins, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testBackupReplacementInstallsNewPluginAndArchivesOldPlugin() throws {
        let old = try makePlugin(in: plugins, name: "Demo", marker: "old")
        let stagedRoot = root.appendingPathComponent("staged", isDirectory: true)
        try FileManager.default.createDirectory(at: stagedRoot, withIntermediateDirectories: true)
        let staged = try makePlugin(in: stagedRoot, name: "Demo", marker: "new")
        var archivedSource: URL?
        var archivedDestination: URL?

        let result = PluginInstaller.backupThenReplace(
            stagedURL: staged,
            id: "Demo",
            pluginDirectory: plugins,
            archive: { source, destination in
                archivedSource = source
                archivedDestination = destination
                try Data("backup".utf8).write(to: destination)
            }
        )

        XCTAssertEqual(result, .success)
        XCTAssertEqual(try marker(at: old), "new")
        XCTAssertEqual(archivedSource?.lastPathComponent, "Demo")
        XCTAssertEqual(archivedDestination?.pathExtension, "zip")
        XCTAssertTrue(FileManager.default.fileExists(atPath: try XCTUnwrap(archivedDestination).path))
    }

    func testCandidateStagingFailureLeavesOldPluginLive() throws {
        let old = try makePlugin(in: plugins, name: "Demo", marker: "old")
        let stagedRoot = root.appendingPathComponent("staged", isDirectory: true)
        try FileManager.default.createDirectory(at: stagedRoot, withIntermediateDirectories: true)
        let staged = try makePlugin(in: stagedRoot, name: "Demo", marker: "new")

        let result = PluginInstaller.backupThenReplace(
            stagedURL: staged,
            id: "Demo",
            pluginDirectory: plugins,
            archive: { _, destination in try Data("backup".utf8).write(to: destination) },
            stageCandidate: { _, _ in throw CocoaError(.fileWriteUnknown) }
        )

        guard case .failure(let message) = result else {
            return XCTFail("Expected replacement failure")
        }
        XCTAssertTrue(message.contains("准备新插件失败"))
        XCTAssertEqual(try marker(at: old), "old")
        XCTAssertFalse(FileManager.default.fileExists(atPath: staged.path))
    }

    func testBackupFailureRestoresOldPluginAndRemovesNewPlugin() throws {
        let old = try makePlugin(in: plugins, name: "Demo", marker: "old")
        let stagedRoot = root.appendingPathComponent("staged", isDirectory: true)
        try FileManager.default.createDirectory(at: stagedRoot, withIntermediateDirectories: true)
        let staged = try makePlugin(in: stagedRoot, name: "Demo", marker: "new")

        let result = PluginInstaller.backupThenReplace(
            stagedURL: staged,
            id: "Demo",
            pluginDirectory: plugins,
            archive: { _, _ in throw CocoaError(.fileWriteNoPermission) }
        )

        guard case .failure(let message) = result else {
            return XCTFail("Expected backup failure")
        }
        XCTAssertTrue(message.contains("备份失败"))
        XCTAssertEqual(try marker(at: old), "old")
        XCTAssertFalse(FileManager.default.fileExists(atPath: staged.path))
    }

    func testExchangeFailureLeavesOldPluginLive() throws {
        let old = try makePlugin(in: plugins, name: "Demo", marker: "old")
        let stagedRoot = root.appendingPathComponent("staged", isDirectory: true)
        try FileManager.default.createDirectory(at: stagedRoot, withIntermediateDirectories: true)
        let staged = try makePlugin(in: stagedRoot, name: "Demo", marker: "new")
        let result = PluginInstaller.backupThenReplace(
            stagedURL: staged,
            id: "Demo",
            pluginDirectory: plugins,
            archive: { _, destination in try Data("backup".utf8).write(to: destination) },
            exchange: { _, _ in throw CocoaError(.fileWriteUnknown) }
        )

        guard case .failure(let message) = result else {
            return XCTFail("Expected exchange failure")
        }
        XCTAssertTrue(message.contains("提交新插件失败"))
        XCTAssertEqual(try marker(at: old), "old")
        XCTAssertFalse(FileManager.default.fileExists(atPath: staged.path))
        XCTAssertFalse(try FileManager.default.contentsOfDirectory(atPath: plugins.path)
            .contains { $0.hasPrefix("Demo-bak") })
    }

    func testArbitraryGitHubSourceIsDisabledBeforeInstallation() throws {
        let plugin = try makePlugin(in: root, name: "Remote", marker: "unused")
        let entry = plugin.appendingPathComponent("main.sh")
        try "#!/bin/bash\n# ---\n# schema: 2\n# enabled: true\n# ---\n"
            .write(to: entry, atomically: true, encoding: .utf8)
        let source = PluginInstaller.Source.github(owner: "someone", repo: "plugin")

        let error = PluginInstaller.applySourcePolicy(source, toEntry: entry)

        XCTAssertNil(error)
        XCTAssertFalse(PluginMetadataStore.parse(entryURL: entry).enabled)
        XCTAssertEqual(source.displayName, "GitHub: someone/plugin")
        XCTAssertTrue(source.installsDisabled)
    }

    private func makePlugin(in parent: URL, name: String, marker: String) throws -> URL {
        let plugin = parent.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: plugin, withIntermediateDirectories: true)
        try marker.write(to: plugin.appendingPathComponent("marker.txt"), atomically: true, encoding: .utf8)
        return plugin
    }

    private func marker(at plugin: URL) throws -> String {
        try String(contentsOf: plugin.appendingPathComponent("marker.txt"), encoding: .utf8)
    }
}
