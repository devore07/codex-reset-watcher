# Agent Notes

This repo is **Codex Reset Watcher**, not Codex Cockpit.

Codex Reset Watcher is a small, open-source, local-first macOS menu bar app for
Codex usage limits and reset credits. Keep changes scoped to that product.

## Current State

- Public GitHub repo: `https://github.com/jordan-edai/codex-reset-watcher`
- Canonical local path: `/Users/everydayai/Documents/!Codex Projects/Rate Refresher Project`
- Compatibility path: `/Users/everydayai/Documents/Rate Refresher Project`
- App bundle target version: `v0.11.5`; verify GitHub for publication status.
- Check `git log --oneline --decorate -5` for the current `main` commit.
- App bundle version is set in `script/build_and_run.sh`.

## Product Decisions

- The app must stay read-only.
- Do not redeem reset credits, reset usage, mutate account state, or add
  analytics.
- No OpenAI API key is required. The app uses the existing local Codex Desktop
  login at `~/.codex/auth.json`.
- The app currently calls internal Codex Desktop endpoints:
  - `https://chatgpt.com/backend-api/wham/usage`
  - `https://chatgpt.com/backend-api/wham/rate-limit-reset-credits`
- These endpoints can change without notice. Keep decoding tolerant and failure
  handling partial-data-friendly.
- The menu bar alternates Codex and connected Claude weekly usage every 10 seconds,
  using OpenAI knot/Claude starburst template images, service names, percentages
  and reset weekdays by default. Settings > Menu bar can show just the icon
  and weekly percentage. In that mode use `--%` for missing or expired
  readings and preserve full help and VoiceOver details.
  Stay on Codex when Claude is disconnected. Keep rotation independent of refresh.
  Settings > Menu bar can hold Codex or Claude instead of alternating; a held
  provider stays even without a reading. The dropdown hides the
  other provider; the desktop dashboard still shows both.
  Both providers' old/failed readings append `*`. Full labels show
  `--% | updating` after a reset.
  Never substitute banked reset counts, account labels, five-hour or Fable data.
- There is temporarily no menu-title metric selector while Codex does not return
  the former 5-hour window. Full labels use `week` for missing reset timing
  and `--% | week` for unavailable weekly usage. Do not use 5-hour,
  generic/unclassified, or reset-credit data as a current title fallback.
- Use an explicit SwiftUI `HStack` label for `MenuBarExtra`; a `Label` can
  collapse to icon-only in the real macOS menu bar even when the title string
  itself is correct.
- Display settings contain appearance only. Do not add a weekly/5-hour
  menu-title selector back until Codex reliably returns the 5-hour window. Read
  `MENU_BAR_DISPLAY_PLAN.md` before restoring it.
- Preserve the dormant 5-hour decoder, snapshot fields, and nudge logic. The
  5-hour window is expected to return, and its prior display design is recorded
  in `MENU_BAR_DISPLAY_PLAN.md`.
- Reset-credit rows in the dropdown should always label the date, for example
  `Reset 1 expires:`. The 5-hour and weekly usage rows should also label when
  those windows reset.
- Visual styling should flow through `CodexPalette` and `CodexStyle`. Prefer
  shared spacing, radius, type, row, and panel tokens over one-off view-local
  constants so the menu dropdown and desktop window stay visually aligned.
- Use `codexWindowSurface()` for translucent window material and
  `codexButtonStyle(...)` for native Liquid Glass buttons on macOS 26+, with
  availability fallbacks. Let the menu popover provide its system material;
  avoid opaque root/picker layers except for accessibility. Usage cards remain
  solid. Reduce Transparency and Increase Contrast use opaque root backgrounds.
- Appearance mode is shared by the menu dropdown and desktop window. Keep
  Light/Dark/Auto routed through `CodexAppearanceMode`, SwiftUI
  `preferredColorScheme`, and `NSApp.appearance` so custom palette colors
  actually switch in menu-bar popovers.
- Usage capacity bars use remaining-percentage thresholds from the 2026 design
  refresh: green at 60% or higher, amber from 25% through 59%, and red below
  25%. Blocked usage windows override percentage color with danger styling.
- Keep desktop reset rows responsive and column-based. Labels/details and large
  expiry dates should never share one flexible inline text row, because that
  caused overlap at the default utility-window width.
- Keep the main desktop window roomy enough by default. The window min/default
  size tokens live in `CodexStyle.Size`, and `MainWindowController` expands
  restored undersized frames so older saved window sizes do not clip the footer.
- Routine app surfaces should stay light. Avoid smoky gray, dark tinted row
  fills, and dark terminal-block branding for normal states; use icons, borders,
  badges, and meters for emphasis, and reserve colored fills for warning/danger.
- Read `DESIGN_SYSTEM.md` before making visual changes.
- The menu dropdown uses fixed icon, content, metric, and date columns. Preserve
  that rhythm when adding rows so labels do not bleed into popover edges.
- Keep the menu dropdown comfortably sized. Do not solve menu fit by stacking
  overly dense rows; widen the popover and use readable row heights when reset
  credits and footer actions are visible together.
- The menu dropdown must hug its intrinsic content height. Do not add a
  screen-sized frame, forced viewport, `ScrollView`, or `ViewThatFits` wrapper
  that stretches it beyond the height its visible rows require.
- Menu section order is fixed: `Display settings`, `Current limits`, then
  `Banked Resets Expiration`, followed by the usage nudges. Claude advice needs the
  Desktop source and counts only resets that restore the limit in question.
- Cached snapshots and their cleanup actions belong only in the full desktop
  app. Do not add them back to the menu dropdown.
- The active account label can come from the usage response email, local
  `id_token` email/name, or the generic `Codex account` fallback. Do not expose
  account-ID suffixes in user-facing labels.
- Multi-account support is snapshot-based. The active account refreshes live;
  other accounts are cached last-seen snapshots only.
- Do not describe cached snapshots as simultaneous live accounts. They are
  local records from previous active Codex Desktop logins.
- Snapshot persistence must stay minimized and derived-only. Do not store bearer
  tokens, refresh tokens, ID tokens, raw auth JSON, raw endpoint JSON, full
  account IDs, user IDs, cookies, API keys, or reset credit IDs.
- Account snapshot keys are salted hashes stored under Application Support.
- Refreshes must use one loaded auth context for identity, usage, and reset
  credits so account switches cannot mix data across accounts.
- When the auth context has a stable account ID, use that as the snapshot key.
  The usage endpoint can report an account identifier from a different namespace;
  do not reject otherwise-valid active usage data solely because those strings
  differ.
- Menu cached-snapshot rows should focus the existing main window and update the
  shared account selection. Do not call `openWindow(id: "main")` directly from
  those rows, because `WindowGroup` can create duplicate main windows.
- The menu-bar dropdown offers a saved Compact / Detailed switch at the top.
  Compact is the default 600-point popover with remaining usage, reset countdowns,
  last-updated labels and banked Codex reset counts/expirations; preserve unknown,
  blocked, old and expired states.
  Show at most four reset dates and an explicit action for more. Both layouts hug
  intrinsic content height without ScrollView. The desktop keeps its full layout.
- Settings (dropdown gear/Command-comma) contains opt-in local notifications and
  native launch at login. Never request notification permission or register a
  login item automatically. Alert only on fresh known overall usage or fresh
  upcoming credit expirations. Persist hashed event keys/expiry times only for
  deduplication; do not persist raw account or credit IDs. Native tests inject
  notification delivery and use isolated preferences, without changing OS permissions.
- Settings also has a saved Show Dock icon toggle, default on. Apply the native
  regular/accessory activation policy at launch and when the preference changes.
  Hiding the Dock icon must preserve menu-bar Open, Settings, and Quit actions;
  closing a window must not quit the watcher.
- The active desktop Dashboard shows Codex and Claude side by side; keep provider
  errors/loading independent and reset credits/advice under Codex. Cached snapshots
  remain separate from the live dashboard. Keep one shared Refresh and appearance
  footer, with Claude connection controls accessible from the sidebar.
- The desktop window intentionally uses a fixed two-pane sidebar/detail shell,
  not a native `NavigationSplitView`. The native split view's sidebar toggle can
  hide the account list in this compact utility window.
- User-facing copy should call non-active saved records `cached snapshots`, not
  linked accounts or profiles. They are local last-seen records only.
- Stale cached snapshots must be removable without clearing all cached
  snapshots. Keep `Clear stale` available from the desktop sidebar/footer, and
  keep the selected stale row action labeled `Forget stale`.
- Before claiming a two-real-account flow is verified on a user machine, manual
  QA must include signing into a second real Codex Desktop account and checking
  that the previous login appears only as a cached snapshot.
- Reset count should use server `available_count` when provided so malformed
  detail rows do not undercount banked resets.
- If `available_count` is higher than the usable expiry rows returned by Codex,
  show explicit missing-expiry rows rather than hiding the extra banked resets.
- Treat Codex `allowed: false` / `limit_reached` usage responses as blocked
  even if the percentage fields still decode. Blocked is more urgent than
  normal reset-advice nudges.
- Do not infer `5h limit` or `Weekly limit` from endpoint order when
  `limit_window_seconds` is missing. Use generic `Primary limit` /
  `Secondary limit` rows until Codex returns a trustworthy duration.
- If Codex returns duplicate known window durations, keep the first known
  window and downgrade the duplicate to a generic row so the UI does not show
  two weekly or two 5h cards.
- Guard `reset_at` and reset-duration math. Implausible epochs, infinities,
  and overflowing intervals should become missing timing data, not crashes.
- Trusted Codex endpoint checks should stay exact: HTTPS, `chatgpt.com`, known
  `/backend-api/wham/...` path, and no userinfo, query, fragment, or custom port.
- Reject empty auth tokens, redirects to an untrusted final URL, and successful
  JSON responses with no recognized payload. A successful HTTP status alone is
  not proof that the endpoint returned usable Codex data.
- Keep the dedicated refresh URLSession stateless: no shared cookies, URL cache,
  or credential storage.
- Preserve unknown/partial/error states. Never convert missing counts or failed
  endpoint results into a confirmed zero or a newly refreshed timestamp.

## Git And Workspace Rules

- All pushes must stay in the user's fork:
  `https://github.com/devore07/codex-reset-watcher`.
- Never push through the remote named `origin`, even if it currently points to
  the user's fork. Use an explicitly verified fork URL or a dedicated `fork`
  remote instead. Verify the push destination before every push; do not use a
  bare `git push` that relies on default remote configuration.
- Never push to the original project, `jordan-edai/codex-reset-watcher`, through
  `upstream`, another remote name, or a direct URL. Treat it as read-only.
- Keep pull requests, merges, tags, and releases in the user's fork as well.
  These destination restrictions apply to the release checklist below.
- Keep this project open source.
- Use branches for changes, open PRs, wait for CI, then merge and release when
  the user-facing app changes.
- Do not commit unrelated local repair or recovery files. As of this note,
  there are untracked `codex-thread-folder-repair/` and
  `codex-thread-recovery-*` files in the workspace; leave them alone unless the
  user explicitly asks.
- Do not mix Codex Cockpit work back into this repository. Cockpit work was
  split away after accidental commits briefly touched this repo.

## Verification Commands

### Claude integration

- Claude monitoring offers optional Desktop login polling or the terminal
  status-line feed. Keep sources independent; disconnect before switching.
- Desktop requests are GET-only to the exact claude.ai organization usage URL
  and that same URL with `?cedar_ember=1&skip_spend=1` (limit resets, every 30
  minutes), with redirects rejected. Never POST to use a reset. Read only the two required Claude cookies; verify
  encrypted domain binding and reject unsupported schemas. Credentials, raw
  responses, and Desktop reports stay in memory. Never print Keychain secrets
  or session cookies. Only explicit Connect/Reconnect may prompt for Keychain.
- Fable usage comes only from explicitly labeled weekly_scoped entries in the
  Desktop usage response. Never infer it from Pro status, overall weekly usage,
  unlabeled overage fields, or paid credit balances. Missing Fable reset times
  stay missing; the terminal feed does not gain undocumented fields.
- Preserve five-minute polling, 15-minute HTTP 429 backoff, prior timestamps on
  network failure, and clearing old usage when the Desktop login changes.
- Tests use synthetic cookie databases and injected network/Keychain behavior;
  real-credential tests require explicit session-cookie/destination approval.
- Keep the Claude helper credential-free and retain only derived usage reports.
  Connection metadata contains only the prior status-line configuration needed
  for forwarding/restoration. Never overwrite a later replacement command.
- Portable Swift helper/connection tests run with
  `docker build -t codex-reset-watcher:claude-tests .` and
  `docker run --rm codex-reset-watcher:claude-tests`.
- The native SwiftUI app needs macOS/Xcode 26+ and cannot be built in the Linux
  container. Use the existing native verification commands below for it.
- CI and release jobs select Xcode 26.3; runtime support still starts at macOS 14.
- Run `bash script/verify_claude_package.sh` after packaging; it checks both
  helper architectures, signing, private-string patterns, and synthetic command
  forwarding. No test should modify the user's real Claude settings.

Run tests:

```bash
swift test --scratch-path /tmp/codex-reset-watcher-test --jobs 1
```

Package a release app:

```bash
CONFIGURATION=release ./script/package.sh
```

Smoke-test the packaged app:

```bash
CONFIGURATION=release ./script/build_and_run.sh --verify
```

Check the bundle version:

```bash
plutil -extract CFBundleShortVersionString raw -o - \
  "dist/Codex Reset Watcher.app/Contents/Info.plist"
```

## Release Checklist

1. Update `CHANGELOG.md`.
2. Update `VERSION` in `script/build_and_run.sh`.
3. Run tests and package verification.
4. Push a branch and open a PR.
5. Wait for PR CI.
6. Merge to `main`.
7. Wait for main CI.
8. Tag the release, for example `v0.2.2`.
9. Keep the GitHub release in draft until the versioned ZIP and its matching
   signed `appcast.xml` are ready. Follow the local signing steps in
   `CONTRIBUTING.md`. Never expose the private update key to CI.
10. Inspect packaged release strings for real emails, full account IDs,
    JWT-looking strings, token prefixes, local auth paths, and raw endpoint JSON.
