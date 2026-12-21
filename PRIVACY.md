# Privacy

Codex Reset Watcher is read-only.

Dock visibility is stored as a local Boolean preference and does not change
account access, polling, or notification permissions.

Optional local notifications are off by default. Enabling them requests macOS
permission; no push service or additional network request is used. Notifications
contain provider names and usage/expiry warnings, never account labels or IDs.
Preferences store notification choices and SHA-256 event keys with deduplication
expiry timestamps so warnings do not repeat after restart. Expired keys are
pruned while notification checks run; no raw credit IDs or credentials are saved.
Launch at login is an explicit, optional macOS Login Items registration.

**App updates** are checked on request or daily if enabled in Settings.
Sparkle contacts this fork's public GitHub Releases feed and GitHub's asset
delivery service. GitHub can see normal request metadata such as the IP
address and user agent. Checks do not include provider credentials, usage
data or account labels. Sparkle system profiling is disabled. Update
preferences, check times and skipped versions are stored locally. The last
verified feed check is recorded separately from update attempts. The
installed version's summary is bundled with the app.

The app reads your existing Codex Desktop login from:

```text
~/.codex/auth.json
```

It uses that login to call:

```text
https://chatgpt.com/backend-api/wham/usage
https://chatgpt.com/backend-api/wham/rate-limit-reset-credits
```

The app only trusts those exact HTTPS endpoints. Requests with another host,
path, query string, fragment, userinfo, or custom port are rejected before the
network request is sent, and redirects to an untrusted final URL are rejected.

The app does not:

- ask for an OpenAI API key
- redeem or modify reset credits
- reset usage
- send data to third-party services
- include analytics
- copy or store your token outside the running app process
- use a shared URL cache, cookie store, or credential store for refresh requests

The app displays the active account label when Codex exposes one, plus plan
type, rate-limit window percentages, reset timing, and reset-credit expiry data
returned by Codex.

## Optional Stream Deck display

When the local `com.devore07.watcher.sdPlugin` is installed at launch, a
read-only macOS message port in the login session returns remaining percentages,
reset times and status flags for active Claude and Codex limits. Other processes
in the same login session could request this limited information. No account
identifiers, raw reports, credentials or error text are sent. The display does
not initiate provider requests or save a report. Remove the plugin and restart
Watcher to disable this port.

## Optional Claude Connection

Claude is off until you connect it, and is read-only. There are two sources:

- **Claude Desktop** reads only the `sessionKey` and `lastActiveOrg` cookies from
  Claude Desktop's local cookie database, using its macOS Keychain key. The
  session cookie is sent only to these unofficial internal claude.ai addresses,
  as GET requests with redirects refused:

  ```text
  https://claude.ai/api/organizations/<organization>/usage
  https://claude.ai/api/organizations/<organization>/usage?cedar_ember=1&skip_spend=1
  ```

  The second lists available limit resets, at most every 30 minutes. Cookies, the
  Keychain key, organization IDs, raw responses, reset grant IDs and Desktop
  reports stay in memory. Only a `desktop-enabled` marker is saved.
- **Terminal Claude Code** uses a local status-line helper and makes no network
  request. It saves only derived usage percentages, reset times, and the previous
  status-line setting needed to restore it. The watcher compares the installed
  helper with its bundled copy locally. Only **Update Helper** replaces it
  on an existing connection, without rewriting the terminal settings.

The app never uses a Claude reset and changes no Claude account setting.
**Disconnect Claude** stops either source. The menu bar choice is a local preference.

## Local Account Snapshots

Codex Reset Watcher saves minimized local snapshots so previously seen Codex
accounts can appear as cached records after you sign into another account.

Snapshots are written to:

```text
~/Library/Application Support/Codex Reset Watcher/account-snapshots.json
```

The app also stores a local install salt next to that file so account keys can
be salted and hashed.

Snapshot fields are derived display data only:

- salted hashed account key
- optional nickname field
- display label
- plan label
- last checked timestamp
- 5-hour and weekly remaining percentages and reset dates
- reset count and reset expiry dates
- coarse cached/error status

Snapshots do not include bearer tokens, refresh tokens, ID tokens, raw
`~/.codex/auth.json` contents, raw API responses, full account IDs, user IDs,
cookies, API keys, or reset credit IDs.

Cached accounts are not refreshed in the background. A cached account updates
only when that account is again the active Codex Desktop login.

If an endpoint or Codex auth format changes, the app may stop working or show
partial data. Empty, HTML, and semantically unrecognized successful responses
are treated as errors so they cannot replace a valid snapshot with fresh-looking
empty data.
