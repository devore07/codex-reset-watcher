import AppKit
import SwiftUI

struct WeeklyMenuBarLabel: View {
    @ObservedObject var store: ResetCreditsStore
    @ObservedObject var claudeStore: ClaudeUsageStore
    @State private var claudeTurn = false

    @AppStorage(MenuBarProvider.key) private var provider = MenuBarProvider.alternate
    @AppStorage(WeeklyMenuBarPresentation.percentageOnlyKey) private var percentageOnly = false

    private var claude: WeeklyMenuBarPresentation {
        .claude(
            report: claudeStore.report, hasError: claudeStore.errorMessage != nil || claudeStore.configurationChanged,
            now: claudeStore.now)
    }
    private var codex: WeeklyMenuBarPresentation { store.menuBarPresentation(at: claudeStore.now) }

    var body: some View {
        let rotating = provider == .alternate && claudeStore.connected
        let showingClaude = provider.showsClaude(turn: claudeTurn, connected: claudeStore.connected)
        let reading = showingClaude ? claude : codex
        let title = reading.label(percentageOnly: percentageOnly)
        let alternate = rotating ? (showingClaude ? codex : claude).label(percentageOnly: percentageOnly) : nil
        let help = reading.help + (rotating ? " Alternates providers every 10 seconds." : "")
        let symbol = showingClaude || percentageOnly ? "" : store.statusSymbolName
        HStack(spacing: 4) {
            Image(nsImage: showingClaude ? ProviderMark.claude : ProviderMark.codex)
                .renderingMode(.template)
            if symbol.hasPrefix("exclamationmark") {
                Image(systemName: symbol)
            }
            Text(Self.menuTitle(title, alternatingWith: alternate)).monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(reading.provider) weekly usage")
        .accessibilityValue(help)
        .help(help)
        .onAppear {
            store.start()
            claudeStore.start()
        }
        .task(id: rotating) {
            claudeTurn = false
            guard rotating else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(10)) } catch { return }
                claudeTurn.toggle()
            }
        }
    }

    // MenuBarExtra sizes the native item from plain text, ignoring SwiftUI frames and hidden views.
    // Pad only the shorter title to the same whole-point width. VoiceOver uses the unpadded help.
    static func menuTitle(_ title: String, alternatingWith alternate: String?) -> String {
        guard let alternate else { return title }
        let font = NSFont.menuBarFont(ofSize: 0)
        func width(_ text: String) -> CGFloat { (text as NSString).size(withAttributes: [.font: font]).width }
        let remaining = ceil(width(alternate)) - width(title)
        guard remaining >= 1 else { return title }
        let hairSpace = "\u{200A}"
        let advance = width(hairSpace)
        guard advance > 0 else { return title }
        return title + String(repeating: hairSpace, count: Int(remaining / advance))
    }
}
