import ClaudeUsageCore
import Foundation

/// A read-only, in-memory view of the two active providers. No account or error text crosses the port.
@MainActor
enum StreamDeckBridge {
    struct Reading: Codable {
        let remaining: Int?
        let reset: TimeInterval?
        let stale: Bool
        var blocked = false
        var noLimit = false
    }

    static func snapshot(
        windows: [UsageLimitDisplay], capturedAt: Date?, failed: Bool, blocked: Bool,
        report: ClaudeUsageReport?, claudeFailed: Bool, now: Date
    ) -> [String: Reading] {
        let weekly = windows.first { $0.kind == .weekly }?.window
        let reset =
            weekly?.resetDate ?? weekly?.resetAfterSeconds.map { now.addingTimeInterval(Double($0)) }
        let old = UsageFreshness.isOld(capturedAt: capturedAt, hasError: failed, now: now)
        func claude(_ window: ClaudeUsageWindow?, noLimit: Bool = false) -> Reading {
            let expired = window?.hasExpired(at: now) == true
            return Reading(
                remaining: expired ? nil : window?.remainingPercentage.map { Int($0.rounded(.down)) },
                reset: window?.resetsAt, stale: claudeFailed || report?.isOld(at: now) == true,
                noLimit: noLimit)
        }
        return [
            "claude5": claude(report?.fiveHour, noLimit: report?.noFiveHourLimit == true),
            "claude7": claude(report?.sevenDay),
            "codex7": Reading(
                remaining: weekly?.hasExpired(at: now) == true ? nil : weekly?.remainingPercent,
                reset: reset?.timeIntervalSince1970, stale: old, blocked: blocked),
        ]
    }

    private static var port: CFMessagePort?
    private static var read: (() -> Data?)?

    static func start(codex: ResetCreditsStore, claude: ClaudeUsageStore) {
        let plugin = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
            "Library/Application Support/com.elgato.StreamDeck/Plugins/com.devore07.watcher.sdPlugin/manifest.json"
        )
        guard port == nil, FileManager.default.fileExists(atPath: plugin.path) else { return }
        let name = "com.devore07.watcher.usage.v1.\(getuid())" as CFString
        let callback: CFMessagePortCallBack = { _, message, _, _ in
            guard message == 1 else { return nil }
            guard let data = MainActor.assumeIsolated({ StreamDeckBridge.read?() }) else { return nil }
            return Unmanaged.passRetained(data as CFData)
        }
        guard let local = CFMessagePortCreateLocal(nil, name, callback, nil, nil),
            let source = CFMessagePortCreateRunLoopSource(nil, local, 0)
        else { return }
        read = {
            let values = snapshot(
                windows: codex.usageWindows, capturedAt: codex.usageCapturedAt,
                failed: codex.usageErrorMessage != nil, blocked: codex.isBlocked,
                report: claude.connected ? claude.report : nil,
                claudeFailed: claude.errorMessage != nil || claude.configurationChanged, now: Date())
            return try? JSONEncoder().encode(values)
        }
        port = local
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }
}
