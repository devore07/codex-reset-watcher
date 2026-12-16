import AppKit
import ClaudeUsageCore
import SwiftUI
import XCTest

@testable import CodexResetWatcher

/// Offscreen previews for layout inspection. Verify bundled marks and glass materials in the packaged app.
@MainActor
func saveMenuImage<V: View>(_ view: V, name: String) throws {
    guard let output = ProcessInfo.processInfo.environment["CODEX_UI_TEST_OUTPUT"] else { return }
    let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
    let frame = NSRect(origin: .zero, size: host.fittingSize)
    let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.appearance = NSApplication.shared.appearance
    window.contentView = host
    host.frame = frame
    host.layoutSubtreeIfNeeded()
    let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    window.effectiveAppearance.performAsCurrentDrawingAppearance {
        host.cacheDisplay(in: host.bounds, to: bitmap)
    }
    let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    try png.write(to: URL(fileURLWithPath: output).appendingPathComponent("\(name).png"))
}

final class ClaudeLayoutTests: XCTestCase {
    @MainActor
    func testMenuWithBothProvidersAndFourResetsHasBoundedIntrinsicHeight() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("claude-layout-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data(#"{"tokens":{"access_token":"synthetic-test-value","account_id":"fixture"}}"#.utf8).write(
            to: root.appendingPathComponent("auth.json"))
        let now = Date()
        let reset = now.addingTimeInterval(3600).timeIntervalSince1970
        let expiry = ISO8601DateFormatter().string(from: now.addingTimeInterval(86_400))
        let client = CodexAPIClient(
            codexHome: root,
            perform: { request in
                let object: [String: Any]
                if request.url!.path.hasSuffix("/usage") {
                    object = [
                        "rate_limit": [
                            "allowed": true, "primary_window": ["used_percent": 40, "limit_window_seconds": 604_800, "reset_at": reset],
                        ]
                    ]
                } else {
                    object = [
                        "available_count": 4,
                        "credits": (1...4).map { ["id": "fixture-\($0)", "status": "available", "expires_at": expiry] },
                    ]
                }
                return (
                    try JSONSerialization.data(withJSONObject: object),
                    HTTPURLResponse(
                        url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
                )
            })
        let codex = ResetCreditsStore(
            client: client,
            snapshotPersistence: AccountSnapshotPersistence(fileURL: root.appendingPathComponent("snapshots.json"), salt: "test"))
        await codex.refresh()
        XCTAssertEqual(codex.availableCount, 4)
        let manager = ClaudeConnectionManager(directory: root.appendingPathComponent("bridge"))
        let helper = root.appendingPathComponent("helper")
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: helper)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: helper.path)
        try manager.connect(configurationDirectory: root.appendingPathComponent("config"), bundledHelper: helper, version: "2.1.251")
        let input: [String: Any] = [
            "rate_limits": [
                "five_hour": ["used_percentage": 25, "resets_at": reset],
                "seven_day": ["used_percentage": 80, "resets_at": reset + 86_400],
            ]
        ]
        try manager.record(statusLine: JSONSerialization.data(withJSONObject: input), now: now)
        let original = try manager.readReport(now: now)
        let withFable = ClaudeUsageReport(
            receivedAt: now, fiveHour: original.fiveHour, sevenDay: original.sevenDay,
            fableWeekly: [ClaudeFableWindow(model: .fable, window: ClaudeUsageWindow(usedPercentage: 40, resetsAt: reset + 172_800))])
        try JSONEncoder().encode(withFable).write(to: manager.reportURL, options: .atomic)
        let claude = ClaudeUsageStore(manager: manager)
        claude.reload(at: now)
        XCTAssertEqual(claude.report?.fableWeekly.count, 1)
        let suite = "menu-terminal-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(MenuBarProvider.alternate.rawValue, forKey: MenuBarProvider.key)
        let app = NSApplication.shared
        let originalAppearance = app.appearance
        defer { app.appearance = originalAppearance }
        let appearances: [(CodexAppearanceMode, NSAppearance.Name?)] = [
            (.auto, nil), (.light, .aqua), (.dark, .darkAqua),
            (.light, .accessibilityHighContrastAqua), (.dark, .accessibilityHighContrastDarkAqua),
        ]
        for (mode, appearanceName) in appearances {
            app.appearance = appearanceName.flatMap { NSAppearance(named: $0) }
            // Offscreen windows cannot reproduce the system contrast setting.
            let export = appearanceName == .aqua || appearanceName == .darkAqua
            let compact = MenuBarStatusView(
                store: codex, claudeStore: claude, mainWindowController: MainWindowController(),
                appearanceModeRawValue: .constant(mode.rawValue), menuViewModeRawValue: .constant("compact")
            ).defaultAppStorage(defaults).preferredColorScheme(mode.colorScheme)
            let compactSize = NSHostingView(rootView: compact).fittingSize
            XCTAssertEqual(compactSize.width, CodexStyle.Size.compactMenuWidth, accuracy: 1)
            XCTAssertLessThanOrEqual(compactSize.height, 560, "Compact menu including reset timing must hug its content")
            if export { try saveMenuImage(compact, name: "compact-menu-\(mode.rawValue)") }
            let view = MenuBarStatusView(
                store: codex, claudeStore: claude, mainWindowController: MainWindowController(),
                appearanceModeRawValue: .constant(mode.rawValue), menuViewModeRawValue: .constant("detailed")
            )
            .defaultAppStorage(defaults)
            .preferredColorScheme(mode.colorScheme)
            let hosting = NSHostingView(rootView: view)
            let size = hosting.fittingSize
            XCTAssertEqual(size.width, CodexStyle.Size.multiProviderMenuWidth, accuracy: 1)
            XCTAssertLessThanOrEqual(size.height, 800, "Combined menu is too tall: \(size)")
            if export { try saveMenuImage(view, name: "claude-menu-\(mode.rawValue)") }
        }
    }

    @MainActor
    func testMenuDashboardSelectionClearsClaudeAndCachedAccount() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("menu-selection-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let codex = ResetCreditsStore(
            client: CodexAPIClient(codexHome: directory),
            snapshotPersistence: AccountSnapshotPersistence(fileURL: directory.appendingPathComponent("snapshots.json"), salt: "test"))
        let claude = ClaudeUsageStore(manager: ClaudeConnectionManager(directory: directory))
        codex.selectedAccount = .cached(AccountSnapshotID(rawValue: "fixture"))
        claude.showingClaude = true
        let menu = MenuBarStatusView(
            store: codex, claudeStore: claude, mainWindowController: MainWindowController(),
            appearanceModeRawValue: .constant("auto"), menuViewModeRawValue: .constant("compact"))
        menu.selectDashboard()
        XCTAssertEqual(codex.selectedAccount, .active)
        XCTAssertFalse(claude.showingClaude)
    }
}

extension ClaudeDesktopTests {
    @MainActor
    func testMenuOverflowAndFailedRefreshKeepFooterReachable() async throws {
        let credentials = try database()
        let root = credentials.database.deletingLastPathComponent()
        let offline = root.appendingPathComponent("offline")
        let singleFable = root.appendingPathComponent("single-fable")
        let now = Date()
        let expiry = ISO8601DateFormatter().string(from: now.addingTimeInterval(86_400))
        try Data(#"{"tokens":{"access_token":"synthetic-test-value","account_id":"fixture"}}"#.utf8).write(
            to: root.appendingPathComponent("auth.json"))

        @Sendable func response(_ request: URLRequest, json: [String: Any]) throws -> (Data, URLResponse) {
            if FileManager.default.fileExists(atPath: offline.path),
                request.url!.path.hasSuffix("/usage") || !FileManager.default.fileExists(atPath: singleFable.path)
            {
                throw URLError(.notConnectedToInternet)
            }
            return (
                try JSONSerialization.data(withJSONObject: json),
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
            )
        }
        let codex = ResetCreditsStore(
            client: CodexAPIClient(
                codexHome: root,
                perform: { request in
                    if request.url!.path.hasSuffix("/usage") {
                        return try response(
                            request,
                            json: [
                                "rate_limit": [
                                    "allowed": false,
                                    "primary_window": [
                                        "limit_window_seconds": 18_000, "used_percent": 80, "reset_at": now.timeIntervalSince1970 - 60,
                                    ],
                                    "secondary_window": [
                                        "limit_window_seconds": 604_800, "used_percent": 50, "reset_at": now.timeIntervalSince1970 + 3600,
                                    ],
                                ]
                            ])
                    }
                    return try response(
                        request,
                        json: [
                            "available_count": 6,
                            "credits": (1...6).map { ["id": "fixture-\($0)", "status": "available", "expires_at": expiry] },
                        ])
                }),
            snapshotPersistence: AccountSnapshotPersistence(fileURL: root.appendingPathComponent("snapshots.json"), salt: "test"))
        let claude = ClaudeUsageStore(manager: ClaudeConnectionManager(directory: root.appendingPathComponent("watcher")))
        claude.desktopClient = ClaudeDesktopClient(
            credentials: credentials,
            perform: { request in
                if request.url?.query == nil {
                    let count = FileManager.default.fileExists(atPath: singleFable.path) ? 1 : 3
                    let limits: [[String: Any]] = ClaudeFableWindow.Model.allCases.prefix(count).map {
                        ["kind": "weekly_scoped", "scope": ["model": ["display_name": $0.rawValue]], "percent": 35]
                    }
                    return try response(
                        request,
                        json: [
                            "five_hour": ["utilization": 25, "resets_at": expiry],
                            "seven_day": ["utilization": 70, "resets_at": expiry], "limits": limits,
                        ])
                }
                let grants: [[String: Any]] = (1...6).map { index in
                    let end = ISO8601DateFormatter().string(from: now.addingTimeInterval(86_400 + Double(index * 600)))
                    return ["resets_left": 3, "ends_at": end, "clears": ["five_hour", "seven_day"]]
                }
                return try response(request, json: ["cedar_ember": ["eligible": true, "grants": grants]])
            })
        await codex.refresh()
        await claude.connectDesktop()
        XCTAssertTrue(codex.isBlocked)
        XCTAssertEqual(codex.usageWindows.count, 2)
        XCTAssertEqual(codex.availableCount, 6)
        XCTAssertEqual(claude.report?.fableWeekly.count, 3)
        XCTAssertEqual(claude.limitResetCards.count, 6)
        let suite = "menu-overflow-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        func checkLayout(_ state: String, providers: [MenuBarProvider] = MenuBarProvider.allCases) throws {
            for provider in providers {
                defaults.set(provider.rawValue, forKey: MenuBarProvider.key)
                for height: CGFloat in [600, 640, 750, 800, 880, 1_000] {
                    for mode in MenuViewMode.allCases {
                        let menu = MenuBarStatusView(
                            store: codex, claudeStore: claude, mainWindowController: MainWindowController(),
                            appearanceModeRawValue: .constant("auto"), menuViewModeRawValue: .constant(mode.rawValue),
                            screenHeight: height
                        ).defaultAppStorage(defaults)
                        let name = "\(provider.rawValue)-\(mode.rawValue)-\(height)-\(state)"
                        let size = NSHostingView(rootView: menu).fittingSize
                        XCTAssertLessThanOrEqual(size.height, height - 20, name)
                        if provider == .alternate, height == 640 || height == 1_000 {
                            try saveMenuImage(menu, name: "overflow-\(name)")
                        }
                    }
                }
            }
        }

        XCTAssertEqual(codex.detail(for: .active).codexMenuTitle(at: now), "Codex blocked")
        try checkLayout("live")

        try Data().write(to: offline)
        await codex.refresh()
        await claude.refreshDesktop(force: true)
        XCTAssertNotNil(codex.usageErrorMessage)
        XCTAssertNotNil(codex.creditsErrorMessage)
        XCTAssertNotNil(claude.errorMessage)
        XCTAssertEqual(codex.detail(for: .active).codexMenuTitle(at: now), "Codex was blocked")
        try checkLayout("offline")

        // One inline Fable row takes more space than the action for multiple scoped limits.
        try FileManager.default.removeItem(at: offline)
        try Data().write(to: singleFable)
        await claude.refreshDesktop(force: true)
        XCTAssertEqual(claude.report?.fableWeekly.count, 1)
        try Data().write(to: offline)
        await codex.refresh()
        XCTAssertEqual(codex.liveState, .partial)
        XCTAssertEqual(codex.availableCount, 6)
        try checkLayout("partial", providers: [.alternate])
    }
}
