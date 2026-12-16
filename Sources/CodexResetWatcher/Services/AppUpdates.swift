import Combine
import Foundation
import Sparkle

@MainActor
final class AppUpdates: NSObject, ObservableObject, SPUUpdaterDelegate {
    private static let releases = "https://github.com/devore07/codex-reset-watcher/releases"
    static let feed = releases + "/latest/download/appcast.xml"
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    @Published private(set) var canCheck = false
    @Published private(set) var automatic = false
    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)

    override init() {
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

    func updater(_ updater: SPUUpdater, shouldProceedWithUpdate item: SUAppcastItem, updateCheck: SPUUpdateCheck) throws {
        guard let version, item.channel == nil, !item.isDeltaUpdate,
            item.infoURL == nil, item.releaseNotesURL == nil,
            Self.accepts(current: version, offered: item.versionString, display: item.displayVersionString, url: item.fileURL)
        else {
            throw NSError(
                domain: "WatcherUpdates", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "The update does not match a newer stable release of Codex Reset Watcher."])
        }
    }

    static func accepts(current: String, offered: String, display: String, url: URL?) -> Bool {
        let stable = /(?:0|[1-9][0-9]{0,3})\.(?:0|[1-9][0-9]{0,3})\.(?:0|[1-9][0-9]{0,3})/
        return current.wholeMatch(of: stable) != nil && offered.wholeMatch(of: stable) != nil
            && offered == display && offered.compare(current, options: .numeric) == .orderedDescending
            && url?.absoluteString == "\(releases)/download/v\(offered)/Codex.Reset.Watcher.v\(offered).zip"
    }
}
