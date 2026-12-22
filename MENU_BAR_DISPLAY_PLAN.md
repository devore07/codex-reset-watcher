# Menu Bar Display Plan

## Current Weekly Provider Rotation

Codex currently returns the weekly usage window but not the former 5-hour
window. Until that changes:

- The menu bar alternates Codex and connected Claude every 10 seconds, starting
  with Codex. It stays on Codex when Claude is disconnected.
- Settings > Menu bar can hold Codex or Claude instead of alternating,
  which also hides the other provider in the dropdown.
- Use the OpenAI knot for Codex and the Claude starburst for Claude. Default
  labels include the service name and reset day, as in `Codex 57% | Sunday`.
- **Show only the icon and percentage left** keeps the icon and `57%` in
  the menu bar. Keep the old-reading marker and full tooltip. Use `--%` for
  missing or expired readings. This choice is independent of provider selection.
- Claude uses only its overall weekly window. Old/failed observations append `*`
  to the percentage; the tooltip explains that marker and gives exact reset and
  receipt times. Full labels show `Claude --% | updating` after a reset.
- Rotation is presentation only; it never triggers network refreshes.
- Full labels use `57% | week` when timing is missing and `--% | week` when
  the weekly reading is unavailable.
- Banked reset counts never replace the usage title.
- The dropdown has no Week/5h selector; Display settings contains Appearance.
- The weekly limit row is the highlighted menu-bar source.

Keep the decoder tolerant of 5-hour payloads. Keep 5-hour snapshot fields and
nudge logic intact so older snapshots remain readable and the feature can
return without a data migration.

## Restore When 5h Returns

Restore the selector only after the live endpoint reliably returns a recognized
5-hour window again. The prior design contract was:

- Add a persisted `Menu bar` segmented control with `Week` and `5h` options.
- `Week` title: remaining percentage plus weekly reset weekday, such as
  `57% | Sunday`.
- `5h` title: remaining percentage plus 5-hour reset time, such as
  `80% | 9:50 PM`.
- Highlight the usage row selected for the menu bar title.
- Keep reset counts, account labels, and status sentences out of the title.
- If the selected window is temporarily missing, do not substitute reset-credit
  data. Show an honest placeholder for that metric.

Before release, test both endpoint orders, a missing selected window, missing
reset timing, blocked windows, app relaunch persistence, and the real macOS menu
bar rendering. Update `README.md`, `AGENTS.md`, `DESIGN_SYSTEM.md`,
`PROJECT_STATUS.md`, and `CHANGELOG.md` when the selector returns.
