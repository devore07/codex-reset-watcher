/// Which provider the menu bar title and dropdown show.
enum MenuBarProvider: String, CaseIterable, Identifiable {
    case alternate, codex, claude

    static let key = "menuBarProvider"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .alternate: "Alternate"
        case .codex: "Codex only"
        case .claude: "Claude only"
        }
    }

    var includesCodex: Bool { self != .claude }
    var includesClaude: Bool { self != .codex }

    /// A held provider stays put, even when it has no reading to show.
    func showsClaude(turn: Bool, connected: Bool) -> Bool {
        switch self {
        case .alternate: turn && connected
        case .codex: false
        case .claude: true
        }
    }
}
