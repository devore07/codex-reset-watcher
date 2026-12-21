import Combine
import Foundation
import Sparkle

@MainActor
final class AppUpdates: NSObject, ObservableObject, SPUUpdaterDelegate {
    private static let releases = "https://github.com/devore07/codex-reset-watcher/releases"
    static let feed = releases + "/latest/download/appcast.xml"
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    let releaseSummary = Bundle.main.object(forInfoDictionaryKey: "WatcherReleaseSummary") as? String
    private let defaults: UserDefaults
    private static let checkKey = "lastVerifiedUpdateCheck"
    @Published private(set) var lastSuccessfulCheck: Date?
    @Published private(set) var canCheck = false
    @Published private(set) var automatic = false
    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        lastSuccessfulCheck = defaults.object(forKey: Self.checkKey) as? Date
        super.init()
        // An unpackaged SwiftPM executable has neither the update key nor an app to replace.
        guard version != nil, Bundle.main.bundleURL.pathExtension == "app" else { return }
        controller.startUpdater()
        controller.updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
        controller.updater.publisher(for: \.automaticallyChecksForUpdates).assign(to: &$automatic)
    }

    func check() {
        guard canCheck else { return }
        controller.checkForUpdates(nil)
    }

    func setAutomatic(_ enabled: Bool) {
        controller.updater.automaticallyChecksForUpdates = enabled
    }

    // Ignore any feed override left in user defaults.
    func feedURLString(for updater: SPUUpdater) -> String? { Self.feed }

    // Sparkle's scheduling timestamp also counts attempts. Only record verified release feeds.
    func updater(_ updater: SPUUpdater, didFinishLoading appcast: SUAppcast) {
        guard appcast.signingValidationStatus == .succeeded,
            appcast.items.contains(where: { Self.isRelease($0) })
        else { return }
        let checked = Date()
        defaults.set(checked, forKey: Self.checkKey)
        lastSuccessfulCheck = checked
    }

    private static func isRelease(_ item: SUAppcastItem) -> Bool {
        item.channel == nil && !item.isDeltaUpdate && item.infoURL == nil && item.releaseNotesURL == nil
            && isRelease(version: item.versionString, display: item.displayVersionString, url: item.fileURL)
    }

    func updater(_ updater: SPUUpdater, shouldProceedWithUpdate item: SUAppcastItem, updateCheck: SPUUpdateCheck) throws {
        guard let version, Self.isRelease(item), Self.isNewer(item.versionString, than: version) else {
            throw NSError(
                domain: "WatcherUpdates", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "The update does not match a newer stable release of Codex Reset Watcher."])
        }
    }

    private static let stable = /(?:0|[1-9][0-9]{0,3})\.(?:0|[1-9][0-9]{0,3})\.(?:0|[1-9][0-9]{0,3})/

    static func isRelease(version: String, display: String, url: URL?) -> Bool {
        version.wholeMatch(of: stable) != nil && version == display
            && url?.absoluteString == "\(releases)/download/v\(version)/Codex.Reset.Watcher.v\(version).zip"
    }

    static func isNewer(_ offered: String, than current: String) -> Bool {
        current.wholeMatch(of: stable) != nil && offered.compare(current, options: .numeric) == .orderedDescending
    }
}
