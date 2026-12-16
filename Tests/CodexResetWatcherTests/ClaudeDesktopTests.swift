import AppKit
import ClaudeUsageCore
import CommonCrypto
import CryptoKit
import Foundation
import SQLite3
import SwiftUI
import XCTest

@testable import CodexResetWatcher

final class ClaudeDesktopTests: XCTestCase {
    private let organization = "11111111-2222-3333-4444-555555555555"
    private let body = Data(
        #"{"five_hour":{"utilization":27.5,"resets_at":"2026-09-07T01:00:00.123Z"},"seven_day":{"utilization":61,"resets_at":"2026-09-10T12:00:00Z"},"ignored":"synthetic-private-field"}"#
            .utf8)

    func testFableScopedUsageIsIndependentAndMinimized() throws {
        let data = Data(
            #"{"five_hour":{"utilization":10},"seven_day":{"utilization":20,"resets_at":"2026-09-10T12:00:00Z"},"limits":[null,42,{"kind":"weekly_scoped","scope":{"model":{"display_name":"Fable","private_id":"do-not-store"}},"percent":37.5,"resets_at":"2026-09-11T14:00:00.123Z"},{"kind":"weekly_scoped","scope":{"model":{"display_name":"Sonnet"}},"percent":90},{"kind":"daily","scope":{"model":{"display_name":"Fable"}},"percent":99}]}"#
                .utf8)
        let report = try ClaudeDesktopClient.decode(data)
        XCTAssertEqual(report.fableWeekly.count, 1)
        XCTAssertEqual(report.fableWeekly.first?.window.remainingPercentage, 62.5)
        XCTAssertNotEqual(report.fableWeekly.first?.window.resetDate, report.sevenDay?.resetDate)
        XCTAssertFalse(report.isPartial)
        let persisted = String(decoding: try JSONEncoder().encode(report), as: UTF8.self)
        XCTAssertFalse(persisted.contains("do-not-store"))
        XCTAssertFalse(persisted.contains("Sonnet"))
        XCTAssertFalse(persisted.contains("scope"))
    }

    func testMissingMalformedAndDuplicateFableLimits() throws {
        let without = try ClaudeDesktopClient.decode(body)
        XCTAssertTrue(without.fableWeekly.isEmpty)
        XCTAssertFalse(without.isPartial)
        for percent in ["-1", "101", "true", "null", "\"50\""] {
            let data = Data(
                ("{\"five_hour\":{\"utilization\":10},\"seven_day\":{\"utilization\":20},\"limits\":[{\"kind\":\"weekly_scoped\",\"scope\":{\"model\":{\"display_name\":\"Fable\"}},\"percent\":\(percent)}]}")
                    .utf8)
            let report = try ClaudeDesktopClient.decode(data)
            XCTAssertNil(report.fableWeekly.first?.window.usedPercentage)
            XCTAssertEqual(report.sevenDay?.remainingPercentage, 80)
            XCTAssertTrue(report.isPartial)
        }
        let duplicates = try ClaudeDesktopClient.decode(
            Data(
                #"{"five_hour":{"utilization":10},"limits":[{"kind":"weekly_scoped","scope":{"model":{"display_name":"Fable"}},"percent":20},{"kind":"weekly_scoped","scope":{"model":{"display_name":"fable"}},"percent":30}]}"#
                    .utf8))
        XCTAssertEqual(duplicates.fableWeekly.count, 1)
        XCTAssertNil(duplicates.fableWeekly.first?.window.usedPercentage)
        let missingReset = try ClaudeDesktopClient.decode(
            Data(
                #"{"seven_day":{"utilization":20,"resets_at":"2026-09-10T12:00:00Z"},"limits":[{"kind":"weekly_scoped","scope":{"model":{"display_name":"Fable"}},"percent":0}]}"#
                    .utf8))
        XCTAssertEqual(missingReset.fableWeekly.first?.window.remainingPercentage, 100)
        XCTAssertNil(missingReset.fableWeekly.first?.window.resetDate)
        let expired = try ClaudeDesktopClient.decode(
            Data(
                #"{"limits":[{"kind":"weekly_scoped","scope":{"model":{"display_name":"Fable 5.1"}},"percent":100,"resets_at":"2026-01-01T00:00:00Z"}]}"#
                    .utf8))
        XCTAssertTrue(expired.hasUsage)
        XCTAssertTrue(expired.isPartial)
        XCTAssertTrue(expired.fableWeekly[0].window.hasExpired(at: Date(timeIntervalSince1970: 1_800_000_000)))
        XCTAssertEqual(expired.fableWeekly[0].model, .fiveOne)
    }

    func database(session: String = "synthetic-session", extra: String = "") throws -> ClaudeDesktopCredentials {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("desktop tests \(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("Cookies")
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        let sql = """
            CREATE TABLE meta(key TEXT, value TEXT); INSERT INTO meta VALUES('version','24');
            CREATE TABLE cookies(name TEXT, host_key TEXT, encrypted_value BLOB, value TEXT,
            expires_utc INTEGER, is_persistent INTEGER, path TEXT, top_frame_site_key TEXT);
            INSERT INTO cookies VALUES('sessionKey','.claude.ai',X'','\(session)',0,0,'/','');
            INSERT INTO cookies VALUES('lastActiveOrg','.claude.ai',X'','\(organization)',0,0,'/','');
            \(extra)
            """
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
        return ClaudeDesktopCredentials(
            database: url,
            password: { _ in
                XCTFail("Plaintext fixture must not access Keychain")
                return Data()
            })
    }

    func testResponseConversionAndMinimization() throws {
        let report = try ClaudeDesktopClient.decode(body)
        XCTAssertEqual(report.fiveHour?.remainingPercentage, 72.5)
        XCTAssertEqual(report.sevenDay?.remainingPercentage, 39)
        XCTAssertNotNil(report.fiveHour?.resetDate)
        XCTAssertNotNil(report.sevenDay?.resetDate)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(report), as: UTF8.self).contains("synthetic-private-field"))
        let partial = try ClaudeDesktopClient.decode(
            Data(#"{"five_hour":{"utilization":false},"seven_day":{"utilization":20,"resets_at":"9999-01-01T00:00:00Z"}}"#.utf8))
        XCTAssertNil(partial.fiveHour?.usedPercentage)
        XCTAssertEqual(partial.sevenDay?.remainingPercentage, 80)
        XCTAssertNil(partial.sevenDay?.resetDate)
        for invalid in ["{}", "[]", "null", "", #"{"five_hour":{"utilization":101}}"#, #"{"seven_day":{"utilization":-1}}"#] {
            XCTAssertThrowsError(try ClaudeDesktopClient.decode(Data(invalid.utf8)))
        }
    }

    func testCookieScopeExpiryAndHeaderValidation() throws {
        let auth = try database(extra: "INSERT INTO cookies VALUES('sessionKey','.unrelated.test',X'','ignored',0,0,'/','');").load()
        XCTAssertEqual(auth.sessionKey, "synthetic-session")
        XCTAssertEqual(auth.organization, UUID(uuidString: organization))
        XCTAssertThrowsError(try database(session: "bad;header").load())
        XCTAssertThrowsError(try database(extra: "UPDATE cookies SET expires_utc=1,is_persistent=1 WHERE name='sessionKey';").load())
        XCTAssertThrowsError(try database(extra: "INSERT INTO cookies SELECT * FROM cookies WHERE name='sessionKey';").load())
        XCTAssertThrowsError(try database(extra: "UPDATE meta SET value='25';").load())
    }

    func testBackgroundKeychainReadsCannotPromptAndRestoreInteraction() throws {
        func interactionAllowed() -> Bool {
            var allowed = DarwinBoolean(false)
            XCTAssertEqual(SecKeychainGetUserInteractionAllowed(&allowed), errSecSuccess)
            return allowed.boolValue
        }
        let previous = interactionAllowed()
        try ClaudeDesktopCredentials.withoutKeychainPrompts {
            XCTAssertFalse(interactionAllowed())
            XCTAssertThrowsError(
                try ClaudeDesktopCredentials.withoutKeychainPrompts { throw ClaudeDesktopError.keychainAccess })
            XCTAssertFalse(interactionAllowed(), "The caller still has prompts disabled")
        }
        XCTAssertEqual(interactionAllowed(), previous)
        XCTAssertThrowsError(
            try ClaudeDesktopCredentials.withoutKeychainPrompts { throw ClaudeDesktopError.keychainAccess })
        XCTAssertEqual(interactionAllowed(), previous)
    }

    func testEncryptedCookieChecksHostAndVersion() throws {
        let key = try ClaudeDesktopCredentials.deriveKey(Data("test-password".utf8))
        let plain = Data(SHA256.hash(data: Data(".claude.ai".utf8))) + Data("synthetic-session".utf8)
        var encrypted = Data(count: plain.count + 16)
        let capacity = encrypted.count
        var count = 0
        let status = encrypted.withUnsafeMutableBytes { output in
            plain.withUnsafeBytes { input in
                key.withUnsafeBytes { keyBytes in
                    CCCrypt(
                        CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
                        keyBytes.baseAddress, key.count, [UInt8](repeating: 32, count: 16), input.baseAddress,
                        plain.count, output.baseAddress, capacity, &count)
                }
            }
        }
        XCTAssertEqual(status, CCCryptorStatus(kCCSuccess))
        encrypted.count = count
        let payload = Data("v10".utf8) + encrypted
        XCTAssertEqual(try ClaudeDesktopCredentials.decrypt(payload, key: key, host: ".claude.ai", version: 24), "synthetic-session")
        XCTAssertThrowsError(try ClaudeDesktopCredentials.decrypt(payload, key: key, host: "claude.ai", version: 24))
        XCTAssertThrowsError(try ClaudeDesktopCredentials.decrypt(Data("v20".utf8) + encrypted, key: key, host: ".claude.ai", version: 24))
        XCTAssertThrowsError(try ClaudeDesktopCredentials.decrypt(Data("v10broken".utf8), key: key, host: ".claude.ai", version: 24))
        let hex = payload.map { String(format: "%02x", $0) }.joined()
        var credentials = try database(extra: "UPDATE cookies SET encrypted_value=X'\(hex)',value='' WHERE name='sessionKey';")
        credentials.password = { _ in Data("test-password".utf8) }
        XCTAssertEqual(try credentials.load().sessionKey, "synthetic-session")
    }

    func testFiveHourIsHiddenOnlyWhenClaudeConfirmsNoSessionLimit() throws {
        func report(_ five: String, _ limits: String) throws -> ClaudeUsageReport {
            try ClaudeDesktopClient.decode(Data("{\(five)\"seven_day\":{\"utilization\":20},\"limits\":\(limits)}".utf8))
        }
        let weekly = #"{"kind":"weekly_all","percent":20}"#
        for five in ["", #""five_hour":null,"#] {
            let verified = try report(five, "[\(weekly)]")
            XCTAssertTrue(verified.noFiveHourLimit)
            XCTAssertFalse(verified.isPartial)
        }
        let cases = [
            ("", "null"), ("", "[]"), ("", "[null,\(weekly)]"), ("", #"[{"kind":"weekly_scoped"}]"#),
            ("", "[{\"kind\":\"session\",\"percent\":0},\(weekly)]"),
            (#""five_hour":{"utilization":false},"#, "[\(weekly)]"), (#""five_hour":{"utilization":10},"#, "[\(weekly)]"),
        ]
        for (five, limits) in cases {
            XCTAssertFalse(try report(five, limits).noFiveHourLimit, "\(five) \(limits)")
        }
        XCTAssertFalse(ClaudeUsageReport(receivedAt: Date(), fiveHour: nil, sevenDay: nil).noFiveHourLimit)
    }

    func testLimitResetsAreMinimizedAndUnknownIsNotZero() throws {
        func decode(_ status: String) -> [ClaudeLimitReset]? {
            ClaudeLimitReset.decode(Data("{\"cedar_ember\":\(status)}".utf8))
        }
        let resets = try XCTUnwrap(
            decode(
                #"{"eligible":true,"grants":[{"id":"do-not-store","resets_left":2,"ends_at":"2026-12-10T12:00:00Z","clears":["five_hour","seven_day"]},{"resets_left":1,"ends_at":"2026-12-01T12:00:00.5Z","clears":["five_hour"]},{"resets_left":1,"clears":["seven_day"]},{"resets_left":1,"clears":["five_hour"],"gives_back_weekly":true},{"resets_left":0,"clears":["seven_day"]},{"resets_left":1,"clears":["seven_day"],"paused":true}]}"#
            ))
        XCTAssertEqual(resets.map(\.kind), [.fiveHour, .full, .weekly, .fable])
        XCTAssertEqual(resets.map(\.count), [1, 2, 1, 1])
        XCTAssertNil(resets[2].expiresAt)
        XCTAssertFalse(String(describing: resets).contains("do-not-store"))
        let grant = #"{"resets_left":1,"ends_at":"2026-12-10T12:00:00Z","clears":["five_hour"],"gives_back_weekly":true}"#
        let merged = decode("{\"eligible\":true,\"grants\":[\(grant),\(grant),\(grant)]}")
        XCTAssertEqual(merged?.count, 1)
        XCTAssertEqual(merged?.first?.count, 3)
        XCTAssertEqual(decode(#"{"eligible":true,"grants":[]}"#), [])
        XCTAssertEqual(decode(#"{"eligible":false,"ineligible_reason":"no_grant"}"#), [])
        for unknown in [
            "null", "{}", #"{"eligible":true}"#, #"{"eligible":false,"ineligible_reason":"unavailable"}"#,
            #"{"eligible":true,"grants":[{"resets_left":-1,"clears":[]}]}"#, #"{"eligible":true,"grants":[{"clears":[]}]}"#,
        ] {
            XCTAssertNil(decode(unknown), unknown)
        }
        XCTAssertNil(ClaudeLimitReset.decode(Data("{}".utf8)))
    }

    @MainActor
    func testDesktopMenuAndReportAgeAtTheEndOfThePollGracePeriod() throws {
        let received = Date(timeIntervalSince1970: 1_800_000_000)
        let report = try ClaudeDesktopClient.decode(Data(#"{"seven_day":{"utilization":88}}"#.utf8), now: received)
        for age in [299.0, 300, 330, 359, 360] {
            let now = received.addingTimeInterval(age)
            XCTAssertEqual(report.isOld(at: now), age >= 360)
            let title = WeeklyMenuBarPresentation.claude(report: report, hasError: false, now: now).title
            XCTAssertEqual(title.contains("*"), age >= 360)
        }
    }

    @MainActor
    func testResetCheckIsReadOnlyThrottledAndCannotHideUsage() async throws {
        let credentials = try database()
        let manager = ClaudeConnectionManager(directory: credentials.database.deletingLastPathComponent().appendingPathComponent("watcher"))
        let start = Date()
        var clock = start
        let store = ClaudeUsageStore(manager: manager, desktopNow: { clock })
        let body = body
        let resetsURL = ClaudeDesktopClient.resetsEndpoint(organization: UUID(uuidString: organization)!)
        XCTAssertEqual(
            resetsURL.absoluteString, "https://claude.ai/api/organizations/\(organization)/usage?cedar_ember=1&skip_spend=1")
        let counter = ResetRequestCounter()
        @Sendable func respond(_ request: URLRequest, _ resetStatus: Int) async -> (Data, URLResponse) {
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertNil(request.httpBody)
            let isReset = request.url == resetsURL
            if isReset { await counter.increment() }
            let grants = Data(
                #"{"cedar_ember":{"eligible":true,"grants":[{"resets_left":1,"ends_at":"2099-01-01T00:00:00Z","clears":["seven_day"]},{"resets_left":1,"ends_at":"2020-01-01T00:00:00Z","clears":["seven_day"]}]}}"#
                    .utf8)
            return (
                isReset ? grants : body,
                HTTPURLResponse(
                    url: request.url!, statusCode: isReset ? resetStatus : 200, httpVersion: nil,
                    headerFields: ["Content-Type": "application/json"])!
            )
        }
        store.desktopClient = ClaudeDesktopClient(credentials: credentials, perform: { await respond($0, 200) })
        await store.connectDesktop()
        XCTAssertEqual(store.availableLimitResets?.count, 1, "Expired resets are not shown")
        XCTAssertEqual(store.limitResetCards.map(\.title), ["Weekly"])
        XCTAssertEqual(store.limitResetCountLabel, "1 available")
        XCTAssertEqual(store.limitResetCheckedLabel, "Resets checked \(DateFormatting.timeOnly(start))")
        XCTAssertEqual(store.nudge?.tier, .unavailable, "The fixture's weekly reset time has passed")
        await store.refreshDesktop(force: true)
        let count = await counter.value
        XCTAssertEqual(count, 1)
        XCTAssertEqual(store.availableLimitResets?.count, 1)
        store.disconnect()
        XCTAssertNil(store.availableLimitResets)
        XCTAssertNil(store.limitResetCheckedLabel)
        store.desktopClient = ClaudeDesktopClient(credentials: credentials, perform: { await respond($0, 500) })
        await store.connectDesktop()
        XCTAssertEqual(store.limitResetCheckedLabel, "Reset check failed")
        XCTAssertNil(store.availableLimitResets)
        XCTAssertNotNil(store.report)
        store.disconnect()
        store.desktopClient = ClaudeDesktopClient(credentials: credentials, perform: { await respond($0, 429) })
        await store.connectDesktop()
        XCTAssertNotNil(store.report)
        XCTAssertNil(store.errorMessage)
        XCTAssertNil(store.availableLimitResets)
        XCTAssertEqual(store.limitResetCountLabel, "Count unavailable")
        XCTAssertTrue(store.limitResetCards.isEmpty)
        XCTAssertEqual(store.limitResetCheckedLabel, "Checks paused until \(DateFormatting.timeOnly(start.addingTimeInterval(900)))")

        clock = start.addingTimeInterval(899)
        store.desktopClient.perform = { _ in
            XCTFail("The reset endpoint's rate limit applies to every Claude check, including manual refresh")
            throw ClaudeDesktopError.rateLimited
        }
        await store.refreshDesktop(force: true)
        let resumed = ResetRequestCounter()
        store.desktopClient.perform = { request in
            await resumed.increment()
            return await respond(request, 200)
        }
        clock = start.addingTimeInterval(900)
        await store.refreshDesktop()
        let requests = await resumed.value
        XCTAssertEqual(requests, 1, "Only the primary usage check should resume after 15 minutes")
        XCTAssertEqual(store.limitResetCheckedLabel, "Reset check failed")
        XCTAssertNil(store.availableLimitResets)
        clock = start.addingTimeInterval(1800)
        await store.refreshDesktop()
        XCTAssertEqual(store.limitResetCheckedLabel, "Resets checked \(DateFormatting.timeOnly(clock))")
        XCTAssertEqual(store.availableLimitResets?.count, 1)
    }

    @MainActor
    func testMenusWithResetCardsForBothProvidersStayBounded() async throws {
        let credentials = try database()
        let root = credentials.database.deletingLastPathComponent()
        try Data(#"{"tokens":{"access_token":"synthetic-test-value","account_id":"fixture"}}"#.utf8).write(
            to: root.appendingPathComponent("auth.json"))
        let expiry = ISO8601DateFormatter().string(from: Date().addingTimeInterval(86_000))
        let reset = Date().addingTimeInterval(3600).timeIntervalSince1970
        let codex = ResetCreditsStore(
            client: CodexAPIClient(
                codexHome: root,
                perform: { request in
                    if request.url!.path.hasSuffix("/usage") {
                        return Self.reply(
                            request,
                            "{\"rate_limit\":{\"allowed\":true,\"primary_window\":{\"used_percent\":40,\"limit_window_seconds\":604800,\"reset_at\":\(reset)}}}"
                        )
                    }
                    let credits = (1...4).map { "{\"id\":\"f-\($0)\",\"status\":\"available\",\"expires_at\":\"\(expiry)\"}" }
                    return Self.reply(request, "{\"available_count\":4,\"credits\":[\(credits.joined(separator: ","))]}")
                }),
            snapshotPersistence: AccountSnapshotPersistence(fileURL: root.appendingPathComponent("snapshots.json"), salt: "test"))
        await codex.refresh()
        XCTAssertEqual(codex.availableCount, 4)
        let claude = ClaudeUsageStore(manager: ClaudeConnectionManager(directory: root.appendingPathComponent("watcher")))
        claude.desktopClient = ClaudeDesktopClient(
            credentials: credentials,
            perform: { request in
                if request.url?.query == nil {
                    return Self.reply(
                        request,
                        #"{"seven_day":{"utilization":20,"resets_at":"2099-01-01T00:00:00Z"},"limits":[{"kind":"weekly_all"},{"kind":"weekly_scoped","scope":{"model":{"display_name":"Fable"}},"percent":10}]}"#
                    )
                }
                let grants = ["[\"seven_day\"]", "[\"five_hour\"]", "[\"five_hour\",\"seven_day\"]", "[]"].map {
                    "{\"resets_left\":3,\"ends_at\":\"\(expiry)\",\"clears\":\($0)}"
                }
                return Self.reply(request, "{\"cedar_ember\":{\"eligible\":true,\"grants\":[\(grants.joined(separator: ","))]}}")
            })
        await claude.connectDesktop()
        XCTAssertEqual(claude.limitResetCards.count, 4)
        XCTAssertEqual(claude.limitResetCount, 12)
        let received = try XCTUnwrap(claude.report).receiptDate
        claude.reload(at: received.addingTimeInterval(330))
        XCTAssertEqual(claude.nudge?.tier, .expiringReset, "Advice must not blank while the five-minute check is in flight")
        claude.reload(at: received.addingTimeInterval(360))
        XCTAssertEqual(claude.nudge?.tier, .unavailable)
        claude.reload(at: received)
        let suite = "menu-provider-test-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var heights: [String: CGFloat] = [:]
        for provider in MenuBarProvider.allCases {
            defaults.set(provider.rawValue, forKey: MenuBarProvider.key)
            let detailedWidth = provider == .alternate ? CodexStyle.Size.multiProviderMenuWidth : CodexStyle.Size.menuWidth
            for (mode, width, bound) in [
                ("compact", CodexStyle.Size.compactMenuWidth, 560.0), ("detailed", detailedWidth, 900.0)
            ] {
                let menu = MenuBarStatusView(
                    store: codex, claudeStore: claude, mainWindowController: MainWindowController(),
                    appearanceModeRawValue: .constant("auto"), menuViewModeRawValue: .constant(mode)
                ).defaultAppStorage(defaults)
                let name = "\(provider.rawValue)-\(mode)"
                let size = NSHostingView(rootView: menu).fittingSize
                heights[name] = size.height
                XCTAssertEqual(size.width, width, accuracy: 1, name)
                XCTAssertLessThanOrEqual(size.height, bound, name)
                try saveMenuImage(menu, name: "reset-cards-\(name)")
            }
        }
        // The fixture has fewer Codex limits, so hiding Claude must shrink Compact.
        XCTAssertLessThan(try XCTUnwrap(heights["codex-compact"]), try XCTUnwrap(heights["alternate-compact"]))
    }

    private static func reply(_ request: URLRequest, _ json: String) -> (Data, URLResponse) {
        (
            Data(json.utf8),
            HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        )
    }

    func testRequestsAreReadOnlyScopedAndRejectFailures() async throws {
        let credentials = try database()
        let body = body
        let expected = ClaudeDesktopClient.endpoint(organization: UUID(uuidString: organization)!)
        let client = ClaudeDesktopClient(
            credentials: credentials,
            perform: { request in
                XCTAssertEqual(request.url, expected)
                XCTAssertEqual(request.httpMethod, "GET")
                XCTAssertEqual(request.value(forHTTPHeaderField: "Cookie"), "sessionKey=synthetic-session")
                XCTAssertNil(request.httpBody)
                return (
                    body,
                    HTTPURLResponse(url: expected, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
                )
            })
        let result = try await client.fetch()
        XCTAssertEqual(result.report.sevenDay?.remainingPercentage, 39)
        for status in [302, 401, 403, 429, 500] {
            let failing = ClaudeDesktopClient(
                credentials: credentials,
                perform: { _ in
                    (
                        body,
                        HTTPURLResponse(
                            url: expected, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
                    )
                })
            do {
                _ = try await failing.fetch()
                XCTFail("Accepted failure")
            } catch { XCTAssertTrue(error is ClaudeDesktopError) }
        }
        let redirected = ClaudeDesktopClient(
            credentials: credentials,
            perform: { _ in
                (
                    body,
                    HTTPURLResponse(
                        url: URL(string: "https://example.com")!, statusCode: 200, httpVersion: nil,
                        headerFields: ["Content-Type": "application/json"])!
                )
            })
        do {
            _ = try await redirected.fetch()
            XCTFail("Accepted changed destination")
        } catch {}
    }

    func testAccountChangeDuringRequestIsRejected() async throws {
        let credentials = try database()
        let body = body
        let client = ClaudeDesktopClient(
            credentials: credentials,
            perform: { request in
                var db: OpaquePointer?
                guard sqlite3_open(credentials.database.path, &db) == SQLITE_OK else { throw ClaudeDesktopError.loginUnavailable }
                defer { sqlite3_close(db) }
                sqlite3_exec(db, "UPDATE cookies SET value='switched-session' WHERE name='sessionKey'", nil, nil, nil)
                return (
                    body,
                    HTTPURLResponse(
                        url: request.url!, statusCode: 200, httpVersion: nil,
                        headerFields: ["Content-Type": "application/json"])!
                )
            })
        do {
            _ = try await client.fetch()
            XCTFail("Accepted an earlier login's response")
        } catch { XCTAssertEqual(error as? ClaudeDesktopError, .accountChanged) }
    }

    @MainActor
    func testRateLimitBackoffAndInflightDisconnect() async throws {
        let credentials = try database()
        let manager = ClaudeConnectionManager(directory: credentials.database.deletingLastPathComponent().appendingPathComponent("watcher"))
        let store = ClaudeUsageStore(manager: manager)
        let body = body
        store.desktopClient = ClaudeDesktopClient(
            credentials: credentials,
            perform: { request in
                (
                    body,
                    HTTPURLResponse(
                        url: request.url!, statusCode: 200, httpVersion: nil,
                        headerFields: ["Content-Type": "application/json"])!
                )
            })
        await store.connectDesktop()
        store.desktopClient.perform = { _ in throw ClaudeDesktopError.rateLimited }
        await store.refreshDesktop(force: true)
        XCTAssertTrue(store.errorMessage?.contains("Try again after") == true)
        store.desktopClient.perform = { _ in
            XCTFail("Backoff must apply to manual refresh")
            throw ClaudeDesktopError.rateLimited
        }
        await store.refreshDesktop(force: true)
        store.disconnect()
        store.desktopClient.perform = { request in
            (
                body,
                HTTPURLResponse(
                    url: request.url!, statusCode: 200, httpVersion: nil,
                    headerFields: ["Content-Type": "application/json"])!
            )
        }
        await store.connectDesktop()
        let gate = DesktopRequestGate()
        store.desktopClient.perform = { request in
            await gate.wait()
            return (
                body,
                HTTPURLResponse(
                    url: request.url!, statusCode: 200, httpVersion: nil,
                    headerFields: ["Content-Type": "application/json"])!
            )
        }
        let refresh = Task { await store.refreshDesktop(force: true) }
        while !(await gate.started) { await Task.yield() }
        store.disconnect()
        await gate.release()
        await refresh.value
        XCTAssertFalse(store.connected)
        XCTAssertNil(store.report)
        XCTAssertFalse(FileManager.default.fileExists(atPath: manager.directory.appendingPathComponent("desktop-enabled").path))
    }

    @MainActor
    func testDesktopConnectionRestartFailureAndDisconnect() async throws {
        let credentials = try database()
        let directory = credentials.database.deletingLastPathComponent().appendingPathComponent("watcher")
        let manager = ClaudeConnectionManager(directory: directory)
        let store = ClaudeUsageStore(manager: manager)
        let body = body
        store.desktopClient = ClaudeDesktopClient(
            credentials: credentials,
            perform: { request in
                (
                    body,
                    HTTPURLResponse(
                        url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
                )
            })
        await store.connectDesktop()
        XCTAssertTrue(store.desktopEnabled)
        XCTAssertEqual(store.report?.fiveHour?.remainingPercentage, 72.5)
        XCTAssertFalse(FileManager.default.fileExists(atPath: manager.reportURL.path))
        let restarted = ClaudeUsageStore(manager: manager)
        XCTAssertTrue(restarted.desktopEnabled)
        XCTAssertNil(restarted.report)
        let original = store.report?.receivedAt
        store.desktopClient.perform = { _ in throw ClaudeDesktopError.serverUnavailable }
        await store.refreshDesktop(force: true)
        XCTAssertEqual(store.report?.receivedAt, original)
        XCTAssertNotNil(store.errorMessage)
        store.desktopClient.credentials = try database(session: "different-session")
        await store.refreshDesktop(force: true)
        XCTAssertNil(store.report, "Do not show another login's old report after a failed refresh")
        store.disconnect()
        XCTAssertFalse(store.desktopEnabled)
        XCTAssertFalse(store.connected)
        XCTAssertFalse(ClaudeUsageStore(manager: manager).desktopEnabled)
    }
}

private actor ResetRequestCounter {
    private(set) var value = 0
    func increment() { value += 1 }
}

private actor DesktopRequestGate {
    private var continuation: CheckedContinuation<Void, Never>?
    var started: Bool { continuation != nil }
    func wait() async { await withCheckedContinuation { continuation = $0 } }
    func release() {
        continuation?.resume()
        continuation = nil
    }
}
