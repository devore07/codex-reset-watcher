# Design System

Codex Reset Watcher should feel like a compact macOS developer utility:
quiet, readable, and useful at a glance. The reset credits and expiry dates are
the visual priority.

## Source Of Truth

- Colors live in `Sources/CodexResetWatcher/Support/CodexPalette.swift`.
- Appearance mode storage lives in
  `Sources/CodexResetWatcher/Models/CodexAppearanceMode.swift`.
- Radius, spacing, size, typography, and shared view modifiers live in
  `Sources/CodexResetWatcher/Support/CodexStyle.swift`.
- Semantic state tones live in
  `Sources/CodexResetWatcher/Support/CodexTone.swift`.
- Reusable visual primitives live in
  `Sources/CodexResetWatcher/Views/CodexDesignComponents.swift`.
- Menu and desktop surfaces should use `codexPanel(...)` and `codexRow(...)`
  before adding view-local backgrounds, borders, shadows, or corner radii.

## Rules

- Use shared 16-point panel and 12-point row corners.
- Use the system's translucent window material and native Liquid Glass buttons
  on supported macOS versions. The window material applies from macOS 15;
  glass buttons require macOS 26. macOS 14 keeps opaque adaptive surfaces and
  earlier systems use bordered buttons. Build with Xcode 26 or newer.
- Keep root surfaces readable and adaptive to Light, Dark, and Auto modes.
  Custom palette colors must work when `NSApp.appearance` is forced as well as
  when macOS follows the system appearance.
- Keep white data cards, dark text, and hairline borders in Light mode; use dark
  gray cards in Dark mode. Usage cards stay opaque for predictable contrast.
  Reduce Transparency or Increase Contrast replaces the window/menu material
  with opaque adaptive backgrounds. System controls retain native accessibility.
- Route window surfaces and buttons through `codexWindowSurface()` and
  `codexButtonStyle(...)`. Let the menu popover supply its own system material;
  do not stack another blur/glass layer behind it or behind native pickers.
- Keep routine rows and cards light. Do not use smoky gray or dark tinted fills
  for normal, selected, or informational rows.
- Use one accent color for neutral emphasis. Reserve green, amber, orange, and
  red for actual availability or urgency state.
- Usage capacity bars use remaining percentage thresholds from the 2026 refresh:
  green at 60% or higher, amber from 25% through 59%, and red below 25%.
  A Codex account block overrides the meter color and appears in the provider
  heading. Only identify a particular limit as reached when known. Show old
  readings in a muted tone and hide elapsed percentages. Keep active fills
  at least 3:1 against the meter track in Light and Dark.
- Let icons, borders, badges, and meters carry state. Use colored row fills only
  for real warning or danger states.
- Do not add decorative gradients or extra background art to routine product
  UI. The checked-in app icon and header artwork are enough.
- Use the small checked-in header artwork as the app identity mark. Do not
  replace it with a dark terminal block or oversized banner.
- Preserve the menu row grid: fixed icon column, flexible content column,
  compact metric column, and wider date/detail column when needed.
- Keep the menu width roomy enough for fixed columns, reset dates, and the
  Light/Dark/Auto control. Do not shrink the menu to solve whitespace concerns
  until the real dropdown has been checked for clipping.
- The menu dropdown may be tall enough to breathe. Do not compress every row to
  keep all possible content above the fold; if the real popover feels jammed,
  prefer a wider menu and comfortable row heights before shrinking type.
- The menu-bar dropdown has a saved Compact / Detailed selector at its top.
  Compact is the default, 600 points wide, with remaining provider usage,
  reset countdowns and last-updated labels for each provider,
  banked Codex reset counts and up to four expiry dates. Further dates use an
  explicit Show all action that selects the active Dashboard. On shorter screens
  show fewer dates, starting with the earliest expiry. Group additional Fable
  windows under View all. Keep old, unavailable, missing and expired states visible.
  Its footer retains appearance, Refresh, Settings, Open and Quit. Detailed uses the existing
  provider rows, usage reset timing, account overview and advice at the wider size.
  Changing this selector must not resize or change the desktop window.
- The menu dropdown must hug its intrinsic content height. Never add a
  screen-sized frame, forced viewport, `ScrollView`, or `ViewThatFits` layer
  that creates empty space above or below its visible rows.
- Menu section order is `Display settings`, `Current limits`, then
  `Banked Resets Expiration`, followed by the usage nudge.
- `Current limits` groups Codex and optional Claude usage separately. When Claude
  is connected, use the wider `multiProviderMenuWidth` token, side-by-side provider
  groups, and two columns of reset cards. Preserve readable row heights and
  intrinsic content height; do not add menu scrolling to compensate for growth.
- Reset credits and advice are labeled Codex. Claude labels distinguish terminal
  observations from server checks, show receipt times, and replace expired
  percentages with an awaiting-update state. Claude setup offers
  either Desktop login polling or terminal Claude Code. Show the selected source
  explicitly. Desktop setup explains Keychain access and the internal endpoint;
  Refresh fetches server usage for Desktop and rereads observations for terminal.
  Source switching requires disconnecting first.
- Fable weekly is a separate Claude meter sourced from an explicitly labeled
  model-scoped server allowance. Never derive it from the overall weekly limit,
  plan name, or paid credit balance. Keep missing and expired timing explicit.
  Place the menu's Claude Details action beside receipt time to fit the third
  usage row without shrinking row heights or introducing scrolling.
- Cached snapshots and stale cleanup stay in the full desktop app, not the menu
  dropdown.
- Preserve count honesty: when a server count is higher than decoded display
  rows, render a calm unavailable/missing row instead of making the count and
  visible rows disagree.
- Preserve state honesty: loading, partial, signed-out, failed, and cached
  records need distinct copy and tone. Do not render an unknown count as `0` or
  a cached number as a current live limit.
- The active-account desktop Dashboard shows equal-width Codex and Claude
  columns in one shared scroll area. Codex loading/errors must not hide Claude.
  Keep reset credits/advice under Codex and label Claude’s source and receipt
  time. One footer refreshes both sources and controls appearance. Claude
  connection settings and cached Codex snapshots remain sidebar destinations.
  The desktop minimum width is 1180 points; default width is 1240 points.
- Keep the desktop multi-account sidebar native and lightweight: one icon, one
  account label line, and one cached/active/stale detail line. Put dense metrics
  in the detail pane, not the sidebar.
- Keep the menu bar weekly, alternating Codex and connected Claude every 10
  seconds. Show the provider mark, service name, remaining percentage and
  reset weekday by default. Missing timing uses `week` and passed resets show
  `--% | updating`. The shorter option shows only the mark and percentage,
  using `--%` for missing or expired readings. Keep `*` on old or failed
  readings and retain full tooltip and VoiceOver details in both formats.
  Keep reset counts and account labels out of the title.
  Reserve the wider reading's actual menu-font width only while rotating.
  Keep spacing characters out of VoiceOver and help text. Verify width in the
  native status item because it can ignore SwiftUI layout frames.
- Preserve the former 5-hour design in `MENU_BAR_DISPLAY_PLAN.md`; restore its
  selector and time cue only after the endpoint reliably returns that window.
- Menu rows should fit without horizontal clipping. If text gets tight, shorten
  copy before shrinking fonts.
- Prefer `LimitMeterView` for every usage/capacity bar so color thresholds,
  clamping, and accessibility labels stay consistent.
- General groups Show Dock icon and Launch at login. Reveal notification
  choices only when enabled. Updates shows the installed version, offline
  release summary and last verified check. Keep these controls in Settings.
  Dock visibility defaults on, applies immediately and persists across launches.
  Keep the menu bar and its Open, Settings and Quit actions usable in either mode.
  Keep these out of the appearance-only Display settings section. Surface denied
  notification permission and login approval/errors without silently claiming success.
- Use `DashboardUsageRow` for both providers. Line up the percentage left,
  meter, countdown and absolute reset time. Give Claude reset checks a separate
  timestamp from its usage receipt.
- Desktop reset rows must keep label/detail text and expiry dates in separate
  columns. Do not put the label and large expiry date in one flexible inline
  text row; it will overlap in the default utility-window width.
- The default desktop window should show active usage, reset expiries, the nudge,
  and footer controls without requiring a first-glance scroll for ordinary
  accounts with one to three banked resets.
- The desktop window default and minimum sizes should stay large enough for that
  ordinary one-to-three-reset state. If macOS restores an older undersized
  frame, the main window should expand to the design-system minimum instead of
  clipping the footer or nudge card.
- Reset expiry rows should always label the reset number and show weekday,
  date, and time.
- The menu dropdown and desktop window should share the same visual language.
  If a style changes in one, check the other before shipping.

## Visual QA

Before releasing a visual change:

```bash
swift test --scratch-path /tmp/codex-reset-watcher-test --jobs 1
CONFIGURATION=release ./script/package.sh
CONFIGURATION=release ./script/build_and_run.sh --verify
```

Then open the real macOS menu bar dropdown and check:

- the default title shows the weekly percentage and reset weekday
- the shorter option shows only the icon and percentage and persists after relaunch
- missing weekly data shows `--% | week` or just `--%` in the shorter format
- the dropdown hugs its content with no large blank bands above or below
- the section order matches the documented menu order
- both usage rows are visible without truncating the important reset timing
- reset rows fit without scrolling when one or two resets are banked
- the active segmented control is readable
- the nudge detail does not crowd the percentage/date columns
- cached snapshots do not appear in the menu dropdown
- light and dark system appearances still have enough contrast
- Reduce Transparency preserves opaque, readable menu/window backgrounds;
  Increase Contrast keeps the same information and controls available
- loading, partial endpoint failure, missing auth, blocked limits, and cached or
  stale snapshots remain understandable without relying on color alone
- with both overall windows, multiple Fable limits and extra resets, verify
  Refresh, Open and Quit stay on screen, including with an error visible
- confirm Show all opens the active Dashboard from Claude settings and a cached snapshot
- connected Claude with both overall windows, Fable, and four reset cards fits without clipping;
  also check partial, waiting, configuration-changed, and expired Claude states
