# Contributing

Thanks for taking a look at Codex Reset Watcher.

## Local Setup

Requirements:

- macOS 14 or newer
- Xcode Command Line Tools
- Codex Desktop installed and signed in if you want live data

Build:

```bash
swift build
```

Test:

```bash
swift test --scratch-path /tmp/codex-reset-watcher-test --jobs 1
xcrun swift-format lint --recursive Sources Tests
```

Package a clickable app bundle:

```bash
./script/build_and_run.sh --package
```

Run the packaged app:

```bash
open "dist/Codex Reset Watcher.app"
```

## Pull Requests

- Read [AGENTS.md](AGENTS.md) before making changes in this repo.
- Keep the app small and read-only.
- Do not add telemetry.
- Do not store, print, upload, or copy Codex auth tokens.
- Keep user-facing copy clear that this is unofficial and uses an internal endpoint.
- Include a short validation note in PRs. For user-facing macOS changes, prefer:
  `swift test --scratch-path /tmp/codex-reset-watcher-test --jobs 1`,
  `CONFIGURATION=release ./script/package.sh`, and
  `CONFIGURATION=release ./script/build_and_run.sh --verify`.
- Release candidates should also verify the packaged executable contains both
  `arm64` and `x86_64` slices, the versioned zip opens cleanly, and the binary
  contains no emails, account IDs, JWT-looking strings, token prefixes, local
  auth paths, or raw endpoint JSON.
- Menu-bar UI changes require real popover QA. Confirm the dropdown hugs its
  visible rows with no forced-height blank bands, uses the documented section
  order, offers Show all for additional reset dates and keeps its footer on screen.
  Set `CODEX_UI_TEST_OUTPUT` to an existing temporary directory to inspect
  native test renders. Confirm actual provider marks, materials, control bounds
  and Light/Dark appearance in the packaged app as well.
- Confirm the default menu bar title shows weekly percentage plus reset
  weekday. Toggle **Show only the icon and percentage left** in Settings and
  verify both providers, rotation width and persistence after relaunch.
  Missing weekly data must show `--% | week` or just `--%` in the shorter format.
  Never substitute a 5-hour value or reset count. Keep the metric selector
  out of the dropdown during the weekly-only phase.
- Keep release zips versioned. Do not upload wildcard or stale `dist/` artifacts.

## Sign and publish a stable update

The tag workflow stages a **draft**. Only publish from
`devore07/codex-reset-watcher`. Use a higher three-part version for each
release. Update `RELEASE_SUMMARY` alongside `VERSION` in `script/build_and_run.sh`
for the offline What's New popover. The build script uses the version for
both bundle version fields. The updater
fetches `appcast.xml` from the release marked latest.

1. Review the tag commit and its CI results. On a trusted Mac, run
   `./script/package.sh` from that checkout to resolve the pinned signing tools.
   Prefer `./script/package.sh --notarize` when Developer ID is available.
2. Choose the exact versioned ZIP to publish. If using the draft ZIP, download
   it to a separate folder, confirm its digest against the reviewed CI build
   and inspect the extracted app before authorizing a signature. If using
   a local notarized build, replace the draft ZIP with that verified build.
3. Run the check below without `--sign` first. It checks bundle and updater
   configuration. It cannot establish the origin of an arbitrary binary.
   Only sign an artifact you trust.

   ```bash
   python3 script/sign_update.py dist/Codex.Reset.Watcher.v0.11.5.zip
   python3 script/sign_update.py --sign dist/Codex.Reset.Watcher.v0.11.5.zip
   ```

4. The second command uses the dedicated Sparkle Keychain account
   `devore07.codex-reset-watcher.updates`. It checks the public key against
   `Assets/SparklePublicKey.txt`, signs and verifies the ZIP, and writes the
   signed `appcast.xml` beside it. Use the same `SWIFTPM_SCRATCH_PATH` as the
   build. No signing key is needed in GitHub Actions.
5. Attach that exact XML and ZIP to the draft. Do not edit the XML or
   recompress the ZIP. Verify the asset digests, then publish as the latest
   stable release. Test **Check for Updates…** from a previous build.

Keep an encrypted offline backup of the signing key. A lost key requires
a new trusted manual installation. Never commit or upload a private key.
When upgrading Sparkle, review the release, update the archive checksum
and both signing tool hashes, and repeat the signing and installation tests.

## Icon

The checked-in `Assets/AppIcon.icns` is used by normal builds. To regenerate the icon:

```bash
python3 -m pip install pillow
./script/make_icon.py
```

## Before pushing

Run `./script/check_secrets.sh` with Docker running. See [SECURITY.md](SECURITY.md)
for installing the local pre-push guard and the scope of the public-repository
audit. Never include real login data, usage reports, or account screenshots in
commits or public review comments.
