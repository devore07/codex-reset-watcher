import XCTest
@testable import CodexResetWatcher

final class DecodeTests: XCTestCase {
    func testResetCreditsDecodeAllowsMissingIDsAndDerivesCount() throws {
        let json = """
        {
          "credits": [
            {
              "id": 123,
              "status": "AVAILABLE",
              "expires_at": "2026-07-11T21:13:00Z",
              "title": "One free rate limit reset"
            },
            {
              "status": "available",
              "expires_at": "2026-07-12T21:13:00Z"
            },
            {
              "id": "credit-2",
              "reset_type": "rate_limit",
              "status": "redeemed"
            }
          ]
        }
        """.data(using: .utf8)!

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let response = try decoder.decode(ResetCreditsResponse.self, from: json)

        XCTAssertEqual(response.credits.map(\.id), ["123", "", "credit-2"])
        XCTAssertEqual(response.credits.first?.resetType, "unknown")
        XCTAssertEqual(response.availableCount, 2)
        XCTAssertTrue(response.credits.first?.isAvailable == true)
    }

    func testNumericFieldsDecodeFromStringsAndDoubles() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase

        let usageJSON = """
        {
          "rate_limit": {
            "primary_window": {
              "used_percent": "71",
              "limit_window_seconds": 18000.0,
              "reset_after_seconds": "3600",
              "reset_at": "1800000000000"
            }
          },
          "rate_limit_reset_credits": {
            "available_count": 2.0
          }
        }
        """.data(using: .utf8)!

        let usage = try decoder.decode(CodexUsageResponse.self, from: usageJSON)
        let window = try XCTUnwrap(usage.rateLimit?.primaryWindow)
        XCTAssertEqual(window.usedPercent, 71)
        XCTAssertEqual(window.limitWindowSeconds, 18_000)
        XCTAssertEqual(window.resetAfterSeconds, 3_600)
        XCTAssertEqual(window.resetAt, 1_800_000_000_000)
        XCTAssertEqual(usage.rateLimitResetCredits?.availableCount, 2)

        let snakeCaseCredits = #"{"available_count":"3","credits":[]}"#.data(using: .utf8)!
        let camelCaseCredits = #"{"availableCount":4.0,"credits":[]}"#.data(using: .utf8)!

        XCTAssertEqual(try decoder.decode(ResetCreditsResponse.self, from: snakeCaseCredits).availableCount, 3)
        XCTAssertEqual(try decoder.decode(ResetCreditsResponse.self, from: camelCaseCredits).availableCount, 4)
    }

    func testOutOfRangeAndFractionalFlexibleIntegersDecodeAsMissing() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase

        let usageJSON = """
        {
          "rate_limit": {
            "primary_window": {
              "used_percent": "1e100",
              "limit_window_seconds": 2.5,
              "reset_after_seconds": 9223372036854775808,
              "reset_at": "not-a-number"
            }
          },
          "rate_limit_reset_credits": {
            "available_count": 1e100
          }
        }
        """.data(using: .utf8)!

        let usage = try decoder.decode(CodexUsageResponse.self, from: usageJSON)
        let window = try XCTUnwrap(usage.rateLimit?.primaryWindow)
        XCTAssertNil(window.usedPercent)
        XCTAssertNil(window.limitWindowSeconds)
        XCTAssertNil(window.resetAfterSeconds)
        XCTAssertNil(window.resetAt)
        XCTAssertNil(usage.rateLimitResetCredits?.availableCount)

        let creditsJSON = #"{"available_count":2.5,"credits":[]}"#.data(using: .utf8)!
        XCTAssertEqual(try decoder.decode(ResetCreditsResponse.self, from: creditsJSON).availableCount, 0)
    }

    func testHostileIntegerDomainsAreSanitizedBeforeArithmetic() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let json = """
        {
          "rate_limit": {
            "primary_window": {
              "used_percent": -9223372036854775808,
              "limit_window_seconds": -1,
              "reset_after_seconds": -9223372036854775808
            },
            "secondary_window": {
              "used_percent": 9223372036854775807,
              "limit_window_seconds": 9223372036854775807,
              "reset_after_seconds": 9223372036854775807
            }
          },
          "rate_limit_reset_credits": {
            "available_count": 9223372036854775807
          }
        }
        """.data(using: .utf8)!

        let usage = try decoder.decode(CodexUsageResponse.self, from: json)
        let primary = try XCTUnwrap(usage.rateLimit?.primaryWindow)
        let secondary = try XCTUnwrap(usage.rateLimit?.secondaryWindow)

        XCTAssertEqual(primary.usedPercent, 0)
        XCTAssertEqual(primary.remainingPercent, 100)
        XCTAssertNil(primary.limitWindowSeconds)
        XCTAssertNil(primary.resetAfterSeconds)
        XCTAssertEqual(secondary.usedPercent, 100)
        XCTAssertEqual(secondary.remainingPercent, 0)
        XCTAssertNil(secondary.limitWindowSeconds)
        XCTAssertNil(secondary.resetAfterSeconds)
        XCTAssertEqual(usage.rateLimitResetCredits?.availableCount, ResetCreditsResponse.maximumDisplayCount)

        let negativeCount = #"{"available_count":-9223372036854775808,"credits":[]}"#.data(using: .utf8)!
        XCTAssertEqual(try decoder.decode(ResetCreditsResponse.self, from: negativeCount).availableCount, 0)
    }

    func testUsageResetAtAcceptsSecondsAndMilliseconds() {
        let seconds = UsageLimitWindow(
            usedPercent: 10,
            limitWindowSeconds: 18_000,
            resetAfterSeconds: 3_600,
            resetAt: 1_800_000_000
        )
        let milliseconds = UsageLimitWindow(
            usedPercent: 10,
            limitWindowSeconds: 18_000,
            resetAfterSeconds: 3_600,
            resetAt: 1_800_000_000_000
        )

        XCTAssertEqual(seconds.resetDate, milliseconds.resetDate)
    }

    func testUsageResetAtRejectsImplausibleEpochs() {
        let absurd = UsageLimitWindow(
            usedPercent: 10,
            limitWindowSeconds: 18_000,
            resetAfterSeconds: nil,
            resetAt: 1e100
        )
        let microseconds = UsageLimitWindow(
            usedPercent: 10,
            limitWindowSeconds: 18_000,
            resetAfterSeconds: nil,
            resetAt: 1_800_000_000_000_000
        )
        let tooOld = UsageLimitWindow(
            usedPercent: 10,
            limitWindowSeconds: 18_000,
            resetAfterSeconds: nil,
            resetAt: 1
        )

        XCTAssertNil(absurd.resetDate)
        XCTAssertNil(microseconds.resetDate)
        XCTAssertNil(tooOld.resetDate)
    }

    func testAccountDisplayLabelDoesNotLeakRawAccountSuffix() {
        let identity = CodexAccountIdentity(accountId: "acct_sensitive_1234567890", email: nil, name: nil)

        XCTAssertEqual(identity.displayLabel, "Codex account")
    }

    @MainActor
    func testWeekdayCompactIncludesDayOfWeek() throws {
        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.timeZone = .current
        components.year = 2026
        components.month = 7
        components.day = 17
        components.hour = 19
        components.minute = 38

        let date = try XCTUnwrap(components.date)
        XCTAssertEqual(
            DateFormatting.weekdayCompact(date),
            localizedDate(date, template: "EEE MMM d j:mm")
        )
    }

    @MainActor
    func testWeekdayDateAndTimeOnlySplitMenuDates() throws {
        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.timeZone = .current
        components.year = 2026
        components.month = 7
        components.day = 17
        components.hour = 19
        components.minute = 38

        let date = try XCTUnwrap(components.date)
        XCTAssertEqual(DateFormatting.weekdayDate(date), localizedDate(date, template: "EEE MMMd"))
        XCTAssertEqual(DateFormatting.timeOnly(date), localizedDate(date, template: "jm"))
    }

    @MainActor
    func testZeroDurationDisplaysAsNow() {
        XCTAssertEqual(DateFormatting.duration(seconds: 0), "now")
        XCTAssertEqual(DateFormatting.duration(seconds: -30), "now")
    }

    func testBase64URLDecodesUnpaddedPayload() {
        let decoded = Data(base64URLString: "eyJhY2NvdW50IjoiYWNjdF8xMjMifQ")

        XCTAssertEqual(String(data: decoded ?? Data(), encoding: .utf8), #"{"account":"acct_123"}"#)
    }

    func testBase64URLInvalidPayloadReturnsNil() {
        XCTAssertNil(Data(base64URLString: "***"))
    }
}

final class CodexAPIClientTests: XCTestCase {
    func testUnrecognizedCreditsCannotConfirmZero() async throws {
        for json in [
            #"{"available_count":null}"#, #"{"available_count":-1}"#, #"{"available_count":2.5}"#,
            #"{"credits":null}"#, #"{"credits":[{},null,4]}"#, #"{"credits":[{"status":"other"}]}"#,
        ] {
            let client = try makeClient { _ in
                (Data(json.utf8), testHTTPResponse(status: 200, contentType: "application/json"))
            }
            do {
                _ = try await client.fetchResetCredits()
                XCTFail("Accepted invalid credits: \(json)")
            } catch CodexAPIError.emptyResponse {}
        }

        for (json, count) in [
            (#"{"available_count":0}"#, 0), (#"{"credits":[]}"#, 0),
            (#"{"credits":[{"status":"redeemed"}]}"#, 0),
            (#"{"available_count":2,"credits":"malformed"}"#, 2),
            (#"{"available_count":null,"credits":[null,{"status":"available"}]}"#, 1),
        ] {
            let client = try makeClient { _ in
                (Data(json.utf8), testHTTPResponse(status: 200, contentType: "application/json"))
            }
            let response = try await client.fetchResetCredits()
            XCTAssertEqual(response.availableCount, count, json)
        }
    }

    func testUsageRequiresMeaningfulFieldsAndRoundsRemainingDown() async throws {
        for json in [#"{"rate_limit":{}}"#, #"{"rate_limit":{"primary_window":{"unexpected":42}}}"#] {
            let client = try makeClient { _ in
                (Data(json.utf8), testHTTPResponse(status: 200, contentType: "application/json"))
            }
            do {
                _ = try await client.fetchUsage()
                XCTFail("Accepted empty usage: \(json)")
            } catch CodexAPIError.emptyResponse {}
        }

        let client = try makeClient { _ in
            let json = #"{"rate_limit":{"primary_window":{"used_percent":40.1},"secondary_window":{"used_percent":"99.9"}}}"#
            return (Data(json.utf8), testHTTPResponse(status: 200, contentType: "application/json"))
        }
        let response = try await client.fetchUsage()
        XCTAssertEqual(response.rateLimit?.primaryWindow?.remainingPercent, 59)
        XCTAssertEqual(response.rateLimit?.secondaryWindow?.remainingPercent, 0)
    }

    @MainActor
    func testEmptyUsageKeepsPreviousCaptureAndAcceptsFreshCredits() async throws {
        let captured = Date(timeIntervalSince1970: 1_800_000_000)
        var now = captured
        let requests = EndpointRequests()
        let client = try makeClient { request in
            let endpoint = request.url!.lastPathComponent
            let attempt = await requests.record(endpoint)
            let body: String
            if endpoint == "usage" {
                body =
                    attempt == 1
                    ? #"{"rate_limit":{"primary_window":{"used_percent":27,"limit_window_seconds":604800}}}"#
                    : #"{"rate_limit":{}}"#
            } else {
                body = #"{"available_count":\#(attempt)}"#
            }
            return (Data(body.utf8), testHTTPResponse(status: 200, contentType: "application/json"))
        }
        let store = ResetCreditsStore(client: client, snapshotPersistence: try makeTemporaryPersistence(), now: { now })
        await store.refresh()
        now.addTimeInterval(60)
        await store.refresh()

        XCTAssertEqual(store.liveState, .partial)
        XCTAssertEqual(store.usageWindows.first?.remainingPercent, 73)
        XCTAssertEqual(store.usageCapturedAt, captured)
        XCTAssertEqual(store.snapshots.first?.usageCapturedAt, captured)
        XCTAssertEqual(store.resetCountState, .known(2))
        XCTAssertTrue(store.detail().usageHasError)
        XCTAssertEqual(store.nudge.tier, .unavailable)
    }

    @MainActor
    func testConflictingDatesNeverOverrideCountOrReachNotifications() async throws {
        for count in [0, 1] {
            let client = try makeClient { request in
                let expiry = Date().addingTimeInterval(60).ISO8601Format()
                let body =
                    request.url?.lastPathComponent == "usage"
                    ? #"{"rate_limit":{"primary_window":{"used_percent":50}},"rate_limit_reset_credits":{"available_count":9}}"#
                    : #"{"available_count":\#(count),"credits":[{"status":"available","expires_at":"\#(expiry)"},{"status":"available"}]}"#
                return (Data(body.utf8), testHTTPResponse(status: 200, contentType: "application/json"))
            }
            let store = ResetCreditsStore(client: client, snapshotPersistence: try makeTemporaryPersistence())
            await store.refresh()
            XCTAssertEqual(store.liveState, .partial)
            XCTAssertEqual(store.resetCountState, .known(count))
            XCTAssertTrue(store.availableCreditDisplays.isEmpty)
            XCTAssertTrue(store.detail().resetRows().allSatisfy { $0.credit == nil })
            XCTAssertEqual(store.detail().totalResetCount, count)
            XCTAssertEqual(store.snapshots.first?.resetCount, count)
            XCTAssertEqual(store.snapshots.first?.resetExpiries, [])
        }
    }

    @MainActor
    func testCreditConflictsAreCheckedBeforeTheDisplayCap() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let dates = (1...22).map { now.addingTimeInterval(Double($0) * 3600) }
        let cases: [(Int?, Int)] = [(21, 21), (nil, 21), (21, 22)]
        for (reported, rows) in cases {
            var payload: [String: Any] = [
                "credits": dates.prefix(rows).reversed().map { ["status": "available", "expires_at": $0.ISO8601Format()] }
            ]
            payload["available_count"] = reported
            let data = try JSONSerialization.data(withJSONObject: payload)
            let client = try makeClient { request in
                let usage = Data(#"{"rate_limit":{"primary_window":{"used_percent":50}}}"#.utf8)
                let body = request.url?.lastPathComponent == "usage" ? usage : data
                return (body, testHTTPResponse(status: 200, contentType: "application/json"))
            }
            let store = ResetCreditsStore(client: client, snapshotPersistence: try makeTemporaryPersistence(), now: { now })
            await store.refresh()
            let conflict = rows == 22
            let expected = conflict ? [] : Array(dates.prefix(20))
            XCTAssertEqual(store.liveState, conflict ? .partial : .live)
            XCTAssertEqual(store.resetCountState, .known(20))
            XCTAssertEqual(store.detail().resetRows().compactMap { $0.credit?.expiresAt }, expected)
            XCTAssertEqual(store.availableCreditDisplays.compactMap(\.expiresAt), expected)
            XCTAssertEqual(store.snapshots.first?.resetExpiries, expected)
        }
    }

    @MainActor
    func testElapsedCreditAndOldUsageCannotDriveLiveAdvice() async throws {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let expiry = now.addingTimeInterval(60).ISO8601Format()
        let client = try makeClient { request in
            let body =
                request.url?.lastPathComponent == "usage"
                ? #"{"rate_limit":{"primary_window":{"used_percent":91,"limit_window_seconds":604800,"reset_after_seconds":604800}}}"#
                : #"{"available_count":1,"credits":[{"status":"available","expires_at":"\#(expiry)"}]}"#
            return (Data(body.utf8), testHTTPResponse(status: 200, contentType: "application/json"))
        }
        let store = ResetCreditsStore(client: client, snapshotPersistence: try makeTemporaryPersistence(), now: { now })
        await store.refresh()
        XCTAssertEqual(store.nudge.tier, .expiringReset)
        now.addTimeInterval(60)
        XCTAssertEqual(store.resetCountState, .unavailable)
        XCTAssertTrue(store.availableCredits.isEmpty)
        XCTAssertTrue(store.availableCreditDisplays.isEmpty)
        XCTAssertEqual(store.detail().resetRows().first?.credit?.expiresAt, now)
        XCTAssertEqual(store.nudge.tier, .unavailable)
        now.addTimeInterval(300)
        XCTAssertEqual(store.nudge.detail, "Last reading is old")
    }

    func testRetryAfterSupportsHTTPDateAndBoundsMalformedInput() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(CodexAPIClient.retryDate(after: "Fri, 15 Jan 2027 08:01:00 GMT", now: now), now.addingTimeInterval(60))
        XCTAssertEqual(CodexAPIClient.retryDate(after: "nonsense", now: now), now.addingTimeInterval(300))
        XCTAssertEqual(CodexAPIClient.retryDate(after: String(UInt.max), now: now), now.addingTimeInterval(86_400))
    }

    @MainActor
    func testRetryAfterIsPerEndpointAndRefreshDoesNotExtendIt() async throws {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let requests = EndpointRequests()
        let client = try makeClient { request in
            let endpoint = request.url!.lastPathComponent
            let isUsage = endpoint == "usage"
            if await requests.record(endpoint) == 1 {
                return (Data(), testHTTPResponse(status: 429, contentType: "application/json", retryAfter: isUsage ? "30" : "90"))
            }
            let body = isUsage ? #"{"rate_limit":{"primary_window":{"used_percent":25}}}"# : #"{"available_count":0}"#
            return (Data(body.utf8), testHTTPResponse(status: 200, contentType: "application/json"))
        }
        let store = ResetCreditsStore(client: client, snapshotPersistence: try makeTemporaryPersistence(), now: { now })
        await store.refresh()
        XCTAssertTrue(store.usageErrorMessage?.contains(now.addingTimeInterval(30).formatted(date: .abbreviated, time: .standard)) == true)
        now.addTimeInterval(10)
        await store.refresh()
        XCTAssertNil(store.lastChecked)
        let initial = await requests.counts
        XCTAssertEqual(initial, ["usage": 1, "rate-limit-reset-credits": 1])
        now.addTimeInterval(20)
        await store.refresh()
        XCTAssertEqual(store.liveState, .partial)
        XCTAssertEqual(store.usageCapturedAt, now)
        XCTAssertEqual(store.resetCountState, .unavailable)
        let partial = await requests.counts
        XCTAssertEqual(partial, ["usage": 2, "rate-limit-reset-credits": 1])
        now.addTimeInterval(60)
        await store.refresh()
        XCTAssertEqual(store.liveState, .live)
        XCTAssertEqual(store.resetCountState, .known(0))
        let final = await requests.counts
        XCTAssertEqual(final, ["usage": 3, "rate-limit-reset-credits": 2])
    }

    func testFetchUsageSetsAuthorizationAndAccountHeaders() async throws {
        let client = try makeClient(
            authJSON: makeAuthJSON(accessToken: "not-a-jwt", accountID: "acct_fallback")
        ) { request in
            guard request.value(forHTTPHeaderField: "Authorization") == "Bearer not-a-jwt",
                  request.value(forHTTPHeaderField: "ChatGPT-Account-Id") == "acct_fallback"
            else {
                throw TestError.unexpectedHeader
            }

            let body = #"{"plan_type":"pro","rate_limit":{"primary_window":{"used_percent":25}}}"#.data(using: .utf8)!
            return (body, testHTTPResponse(status: 200, contentType: "application/json"))
        }

        let response = try await client.fetchUsage()

        XCTAssertEqual(response.planType, "pro")
    }

    func testUntrustedEndpointFailsBeforeSendingRequest() async throws {
        var client = try makeClient { _ in
            throw TestError.unexpectedEndpoint
        }
        client.usageEndpoint = URL(string: "https://example.com/backend-api/wham/usage")!

        do {
            _ = try await client.fetchUsage()
            XCTFail("Expected untrustedEndpoint")
        } catch CodexAPIError.untrustedEndpoint {
        } catch {
            XCTFail("Expected untrustedEndpoint, got \(error)")
        }
    }

    func testTrustedEndpointRequiresExactCodexWhamPath() async throws {
        var client = try makeClient { _ in
            throw TestError.unexpectedEndpoint
        }
        client.usageEndpoint = URL(string: "https://chatgpt.com/not-the-codex-endpoint")!

        do {
            _ = try await client.fetchUsage()
            XCTFail("Expected untrustedEndpoint")
        } catch CodexAPIError.untrustedEndpoint {
        } catch {
            XCTFail("Expected untrustedEndpoint, got \(error)")
        }
    }

    func testTrustedEndpointRejectsQueryUserInfoFragmentAndPort() {
        let urls = [
            "https://chatgpt.com/backend-api/wham/usage?debug=1",
            "https://user:pass@chatgpt.com/backend-api/wham/usage",
            "https://chatgpt.com:443/backend-api/wham/usage",
            "https://chatgpt.com/backend-api/wham/usage#fragment",
            "http://chatgpt.com/backend-api/wham/usage"
        ]

        for url in urls {
            XCTAssertFalse(CodexAPIClient.isTrustedEndpoint(URL(string: url)!), url)
        }

        XCTAssertTrue(CodexAPIClient.isTrustedEndpoint(URL(string: "https://chatgpt.com/backend-api/wham/usage")!))
        XCTAssertTrue(CodexAPIClient.isTrustedEndpoint(URL(string: "https://chatgpt.com/backend-api/wham/rate-limit-reset-credits")!))
    }

    func testEmptySuccessfulResponseHasClearError() async throws {
        let client = try makeClient { _ in
            (Data(), testHTTPResponse(status: 200, contentType: "application/json"))
        }

        do {
            _ = try await client.fetchUsage()
            XCTFail("Expected emptyResponse")
        } catch CodexAPIError.emptyResponse {
        }
    }

    func testSemanticallyEmptyJSONResponseHasClearError() async throws {
        let client = try makeClient { _ in
            (Data(#"{"error":"warming up"}"#.utf8), testHTTPResponse(status: 200, contentType: "application/json"))
        }

        do {
            _ = try await client.fetchUsage()
            XCTFail("Expected emptyResponse")
        } catch CodexAPIError.emptyResponse {
        }
    }

    func testEmptyAccessTokenIsRejectedBeforeNetworkRequest() async throws {
        let client = try makeClient(
            authJSON: #"{"tokens":{"access_token":"   "}}"#
        ) { _ in
            throw TestError.unexpectedEndpoint
        }

        do {
            _ = try client.loadAuthContext()
            XCTFail("Expected invalidAuth")
        } catch CodexAPIError.invalidAuth {
        }
    }

    func testMalformedPrimaryWindowDoesNotDiscardValidSecondaryWindow() throws {
        let body = Data(#"{"rate_limit":{"primary_window":"bad","secondary_window":{"used_percent":20,"limit_window_seconds":604800}}}"#.utf8)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let response = try decoder.decode(CodexUsageResponse.self, from: body)

        XCTAssertNil(response.rateLimit?.primaryWindow)
        XCTAssertEqual(response.rateLimit?.secondaryWindow?.remainingPercent, 80)
        XCTAssertTrue(response.hasRecognizedPayload)
    }

    func testHTMLSuccessfulResponseHasClearError() async throws {
        let client = try makeClient { _ in
            ("<html></html>".data(using: .utf8)!, testHTTPResponse(status: 200, contentType: "text/html"))
        }

        do {
            _ = try await client.fetchUsage()
            XCTFail("Expected unexpectedContentType")
        } catch CodexAPIError.unexpectedContentType(let contentType) {
            XCTAssertEqual(contentType, "text/html")
        }
    }

    func testRateLimitResponseHasClearError() async throws {
        let client = try makeClient { _ in
            (Data("{}".utf8), testHTTPResponse(status: 429, contentType: "application/json", retryAfter: "30"))
        }

        do {
            _ = try await client.fetchUsage()
            XCTFail("Expected rateLimited")
        } catch CodexAPIError.rateLimited(let retryAfter) {
            XCTAssertEqual(retryAfter, "30")
        }
    }

    @MainActor
    func testStoreUsesServerCountAndActiveDetailShowsAvailableCreditsOnly() async throws {
        let now = Date()
        let client = try makeClient { request in
            switch request.url?.path {
            case "/backend-api/wham/rate-limit-reset-credits":
                let body = """
                {
                  "available_count": 2,
                  "credits": [
                    {
                      "id": "credit-1",
                      "status": "available",
                      "expires_at": "\(now.addingTimeInterval(86_400).ISO8601Format())"
                    },
                    {
                      "status": "available",
                      "expires_at": "\(now.addingTimeInterval(172_800).ISO8601Format())"
                    },
                    {
                      "id": "credit-used",
                      "status": "redeemed",
                      "expires_at": "2026-07-13T21:13:00Z"
                    }
                  ]
                }
                """.data(using: .utf8)!
                return (body, testHTTPResponse(status: 200, contentType: "application/json"))

            case "/backend-api/wham/usage":
                let body = #"{"plan_type":"pro","rate_limit":{"primary_window":{"used_percent":25}}}"#.data(using: .utf8)!
                return (body, testHTTPResponse(status: 200, contentType: "application/json"))

            default:
                throw TestError.unexpectedEndpoint
            }
        }
        let store = ResetCreditsStore(client: client, snapshotPersistence: try makeTemporaryPersistence())

        await store.refresh()

        XCTAssertEqual(store.credits.count, 3)
        XCTAssertEqual(store.availableCredits.count, 2)
        XCTAssertEqual(store.availableCount, 2)
        XCTAssertEqual(store.availableCreditDisplays.map(\.id), ["credit-1", "active-available-reset-1"])
        XCTAssertEqual(store.detail(for: .active).credits.count, 2)
        XCTAssertTrue(store.detail(for: .active).credits.allSatisfy(\.isAvailable))
    }

    @MainActor
    func testMenuBarTitleShowsSelectedUsageWindowResetCueWhenUsageIsLoaded() async throws {
        let fiveHourResetAt = Int(Date().addingTimeInterval(3600).timeIntervalSince1970)
        let weeklyResetAt = Int(Date().addingTimeInterval(259_200).timeIntervalSince1970)
        let client = try makeClient { request in
            switch request.url?.path {
            case "/backend-api/wham/rate-limit-reset-credits":
                let body = #"{"available_count":1,"credits":[]}"#.data(using: .utf8)!
                return (body, testHTTPResponse(status: 200, contentType: "application/json"))

            case "/backend-api/wham/usage":
                let body = """
                {
                  "email": "builder@example.com",
                  "plan_type": "pro",
                  "rate_limit": {
                    "primary_window": {
                      "used_percent": 71,
                      "limit_window_seconds": 18000,
                      "reset_after_seconds": 3600,
                      "reset_at": \(fiveHourResetAt)
                    },
                    "secondary_window": {
                      "used_percent": 37,
                      "limit_window_seconds": 604800,
                      "reset_after_seconds": 259200,
                      "reset_at": \(weeklyResetAt)
                    }
                  }
                }
                """.data(using: .utf8)!
                return (body, testHTTPResponse(status: 200, contentType: "application/json"))

            default:
                throw TestError.unexpectedEndpoint
            }
        }
        let store = ResetCreditsStore(client: client, snapshotPersistence: try makeTemporaryPersistence())

        await store.refresh()

        XCTAssertEqual(
            store.menuBarTitle,
            "63% | \(DateFormatting.weekdayName(Date(timeIntervalSince1970: TimeInterval(weeklyResetAt))))"
        )
        XCTAssertEqual(store.accountDisplayLabel, "builder@example.com")
    }

    @MainActor
    func testUsageWindowClassificationPrefersDurationWhenEndpointOrderIsSwapped() async throws {
        let fiveHourResetAt = Int(Date().addingTimeInterval(3600).timeIntervalSince1970)
        let weeklyResetAt = Int(Date().addingTimeInterval(259_200).timeIntervalSince1970)
        let client = try makeClient { request in
            switch request.url?.path {
            case "/backend-api/wham/rate-limit-reset-credits":
                let body = #"{"available_count":0,"credits":[]}"#.data(using: .utf8)!
                return (body, testHTTPResponse(status: 200, contentType: "application/json"))

            case "/backend-api/wham/usage":
                let body = """
                {
                  "plan_type": "pro",
                  "rate_limit": {
                    "primary_window": {
                      "used_percent": 37,
                      "limit_window_seconds": 604800,
                      "reset_after_seconds": 259200,
                      "reset_at": \(weeklyResetAt)
                    },
                    "secondary_window": {
                      "used_percent": 71,
                      "limit_window_seconds": 18000,
                      "reset_after_seconds": 3600,
                      "reset_at": \(fiveHourResetAt)
                    }
                  }
                }
                """.data(using: .utf8)!
                return (body, testHTTPResponse(status: 200, contentType: "application/json"))

            default:
                throw TestError.unexpectedEndpoint
            }
        }
        let store = ResetCreditsStore(client: client, snapshotPersistence: try makeTemporaryPersistence())

        await store.refresh()

        XCTAssertEqual(store.usageWindows.first(where: { $0.kind == .weekly })?.id, "weekly")
        XCTAssertEqual(store.usageWindows.first(where: { $0.kind == .fiveHour })?.id, "five-hour")
        XCTAssertEqual(
            store.menuBarTitle,
            "63% | \(DateFormatting.weekdayName(Date(timeIntervalSince1970: TimeInterval(weeklyResetAt))))"
        )
    }

    @MainActor
    func testMenuBarTitleUsesWeeklyPercentageWhenFiveHourWindowIsMissing() async throws {
        let weeklyResetAt = Int(Date().addingTimeInterval(604_800).timeIntervalSince1970)
        let client = try makeClient { request in
            switch request.url?.path {
            case "/backend-api/wham/rate-limit-reset-credits":
                let body = #"{"available_count":3,"credits":[]}"#.data(using: .utf8)!
                return (body, testHTTPResponse(status: 200, contentType: "application/json"))

            case "/backend-api/wham/usage":
                let body = #"{"rate_limit":{"primary_window":{"used_percent":0,"limit_window_seconds":604800,"reset_after_seconds":604800,"reset_at":\#(weeklyResetAt)}}}"#.data(using: .utf8)!
                return (body, testHTTPResponse(status: 200, contentType: "application/json"))

            default:
                throw TestError.unexpectedEndpoint
            }
        }
        let store = ResetCreditsStore(client: client, snapshotPersistence: try makeTemporaryPersistence())

        await store.refresh()

        XCTAssertNil(store.usageWindows.first(where: { $0.kind == .fiveHour }))
        XCTAssertEqual(
            store.menuBarTitle,
            "100% | \(DateFormatting.weekdayName(Date(timeIntervalSince1970: TimeInterval(weeklyResetAt))))"
        )
        XCTAssertFalse(store.menuBarTitle.contains("reset"))
    }

    @MainActor
    func testMenuBarTitleUsesUnknownPercentageWhenNoKnownWindowExists() async throws {
        let client = try makeClient { request in
            switch request.url?.path {
            case "/backend-api/wham/rate-limit-reset-credits":
                let body = #"{"available_count":3,"credits":[]}"#.data(using: .utf8)!
                return (body, testHTTPResponse(status: 200, contentType: "application/json"))

            case "/backend-api/wham/usage":
                let body = #"{"rate_limit":{"primary_window":{"used_percent":20,"reset_after_seconds":3600}}}"#.data(using: .utf8)!
                return (body, testHTTPResponse(status: 200, contentType: "application/json"))

            default:
                throw TestError.unexpectedEndpoint
            }
        }
        let store = ResetCreditsStore(client: client, snapshotPersistence: try makeTemporaryPersistence())

        await store.refresh()

        XCTAssertEqual(store.menuBarTitle, "--% | week")
    }

    @MainActor
    func testUsageWindowClassificationDoesNotInventKnownWindowsWithoutDuration() async throws {
        let client = try makeClient { request in
            switch request.url?.path {
            case "/backend-api/wham/rate-limit-reset-credits":
                let body = #"{"available_count":0,"credits":[]}"#.data(using: .utf8)!
                return (body, testHTTPResponse(status: 200, contentType: "application/json"))

            case "/backend-api/wham/usage":
                let body = """
                {
                  "plan_type": "pro",
                  "rate_limit": {
                    "primary_window": {
                      "used_percent": 20,
                      "reset_after_seconds": 3600
                    },
                    "secondary_window": {
                      "used_percent": 40,
                      "reset_after_seconds": 7200
                    }
                  }
                }
                """.data(using: .utf8)!
                return (body, testHTTPResponse(status: 200, contentType: "application/json"))

            default:
                throw TestError.unexpectedEndpoint
            }
        }
        let store = ResetCreditsStore(client: client, snapshotPersistence: try makeTemporaryPersistence())

        await store.refresh()

        XCTAssertEqual(store.usageWindows.map(\.kind), [.generic, .generic])
        XCTAssertEqual(store.usageWindows.map(\.id), ["primary", "secondary"])
        XCTAssertNil(store.usageWindows.first(where: { $0.kind == .weekly }))
        XCTAssertNil(store.usageWindows.first(where: { $0.kind == .fiveHour }))
    }

    @MainActor
    func testDuplicateWindowDurationKeepsOneKnownWindow() async throws {
        let client = try makeClient { request in
            switch request.url?.path {
            case "/backend-api/wham/rate-limit-reset-credits":
                let body = #"{"available_count":0,"credits":[]}"#.data(using: .utf8)!
                return (body, testHTTPResponse(status: 200, contentType: "application/json"))

            case "/backend-api/wham/usage":
                let body = """
                {
                  "plan_type": "pro",
                  "rate_limit": {
                    "primary_window": {
                      "used_percent": 20,
                      "limit_window_seconds": 18000,
                      "reset_after_seconds": 3600
                    },
                    "secondary_window": {
                      "used_percent": 40,
                      "limit_window_seconds": 18000,
                      "reset_after_seconds": 7200
                    }
                  }
                }
                """.data(using: .utf8)!
                return (body, testHTTPResponse(status: 200, contentType: "application/json"))

            default:
                throw TestError.unexpectedEndpoint
            }
        }
        let store = ResetCreditsStore(client: client, snapshotPersistence: try makeTemporaryPersistence())

        await store.refresh()

        XCTAssertEqual(store.usageWindows.map(\.kind), [.fiveHour, .generic])
        XCTAssertEqual(store.usageWindows.map(\.id), ["five-hour", "secondary"])
        XCTAssertEqual(store.usageWindows.first(where: { $0.kind == .fiveHour })?.remainingPercent, 80)
        XCTAssertEqual(store.menuBarTitle, "--% | week")
    }

    @MainActor
    func testLimitReachedResponseDrivesBlockedNudge() async throws {
        let client = try makeClient { request in
            switch request.url?.path {
            case "/backend-api/wham/rate-limit-reset-credits":
                let body = #"{"available_count":1,"credits":[]}"#.data(using: .utf8)!
                return (body, testHTTPResponse(status: 200, contentType: "application/json"))

            case "/backend-api/wham/usage":
                let body = """
                {
                  "plan_type": "pro",
                  "rate_limit": {
                    "allowed": false,
                    "primary_window": {
                      "used_percent": 20,
                      "limit_window_seconds": 18000,
                      "reset_after_seconds": 3600
                    },
                    "secondary_window": {
                      "used_percent": 40,
                      "limit_window_seconds": 604800,
                      "reset_after_seconds": 259200
                    }
                  }
                }
                """.data(using: .utf8)!
                return (body, testHTTPResponse(status: 200, contentType: "application/json"))

            default:
                throw TestError.unexpectedEndpoint
            }
        }
        let store = ResetCreditsStore(client: client, snapshotPersistence: try makeTemporaryPersistence())

        await store.refresh()

        XCTAssertTrue(store.usageWindows.allSatisfy { !$0.limitReached })
        XCTAssertTrue(store.detail().isBlocked)
        XCTAssertEqual(store.nudge.tier, .blocked)
        XCTAssertEqual(store.nudge.title, "Blocked now")
        XCTAssertEqual(store.statusSymbolName, "exclamationmark.octagon")
    }

    @MainActor
    func testBlockedResponseWithoutWindowsStillSurfacesBlockedState() async throws {
        let client = try makeClient { request in
            switch request.url?.path {
            case "/backend-api/wham/rate-limit-reset-credits":
                return (
                    Data(#"{"available_count":1,"credits":[]}"#.utf8),
                    testHTTPResponse(status: 200, contentType: "application/json")
                )
            case "/backend-api/wham/usage":
                return (
                    Data(#"{"plan_type":"pro","rate_limit":{"allowed":false,"limit_reached":true}}"#.utf8),
                    testHTTPResponse(status: 200, contentType: "application/json")
                )
            default:
                throw TestError.unexpectedEndpoint
            }
        }
        let store = ResetCreditsStore(client: client, snapshotPersistence: try makeTemporaryPersistence())

        await store.refresh()

        XCTAssertEqual(store.usageWindows.count, 1)
        XCTAssertEqual(store.usageWindows.first?.kind, .generic)
        XCTAssertTrue(store.usageWindows.first?.limitReached == true)
        XCTAssertEqual(store.nudge.tier, .blocked)
        XCTAssertEqual(store.snapshots.first?.usageWindows.first?.limitReached, true)
    }

    private func makeClient(
        authJSON: String? = nil,
        perform: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse)
    ) throws -> CodexAPIClient {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let authJSON = authJSON ?? makeAuthJSON(accessToken: "not-a-jwt", accountID: "acct_test")
        try authJSON.write(to: directory.appendingPathComponent("auth.json"), atomically: true, encoding: .utf8)

        var client = CodexAPIClient()
        client.codexHome = directory
        client.perform = perform
        return client
    }

    private func makeTemporaryPersistence() throws -> AccountSnapshotPersistence {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        XCTAssertTrue(directory.path.hasPrefix(FileManager.default.temporaryDirectory.path))
        return AccountSnapshotPersistence(
            fileURL: directory.appendingPathComponent("account-snapshots.json"),
            salt: "decode-tests-salt"
        )
    }

}

private actor EndpointRequests {
    private(set) var counts: [String: Int] = [:]
    func record(_ endpoint: String) -> Int {
        counts[endpoint, default: 0] += 1
        return counts[endpoint, default: 0]
    }
}

private enum TestError: Error {
    case unexpectedHeader
    case unexpectedEndpoint
}

private func makeAuthJSON(accessToken: String, accountID: String?) -> String {
    if let accountID {
        return #"{"tokens":{"access_token":"\#(accessToken)","account_id":"\#(accountID)"}}"#
    }
    return #"{"tokens":{"access_token":"\#(accessToken)"}}"#
}

private func localTimestamp(year: Int, month: Int, day: Int, hour: Int, minute: Int) -> Int {
    var components = DateComponents()
    components.calendar = Calendar(identifier: .gregorian)
    components.timeZone = .current
    components.year = year
    components.month = month
    components.day = day
    components.hour = hour
    components.minute = minute
    return Int(components.date!.timeIntervalSince1970)
}

private func localizedDate(_ date: Date, template: String) -> String {
    let formatter = DateFormatter()
    formatter.locale = .autoupdatingCurrent
    formatter.calendar = .autoupdatingCurrent
    formatter.timeZone = .autoupdatingCurrent
    formatter.setLocalizedDateFormatFromTemplate(template)
    return formatter.string(from: date)
        .replacingOccurrences(of: "\u{202F}", with: " ")
        .replacingOccurrences(of: "\u{00A0}", with: " ")
}

private func testHTTPResponse(
    status: Int,
    contentType: String,
    retryAfter: String? = nil
) -> HTTPURLResponse {
    var headers = ["Content-Type": contentType]
    if let retryAfter {
        headers["Retry-After"] = retryAfter
    }
    return HTTPURLResponse(
        url: URL(string: "https://chatgpt.com/backend-api/wham/usage")!,
        statusCode: status,
        httpVersion: nil,
        headerFields: headers
    )!
}
