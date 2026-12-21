# Watcher & Mac keys

## Install once

Use macOS 14 or later, Stream Deck 6.6 or later and a build of this fork
that includes the Stream Deck bridge. The v0.11.4 release predates it.

1. From the repository root on the target Mac, build with Xcode in a fresh staging folder.

   ```bash
   staging="$(mktemp -d)"
   bash StreamDeck/build.sh "$staging"
   open "$staging"
   ```

2. Quit Stream Deck and Watcher. Copy `com.devore07.watcher.sdPlugin`
   from that folder into `~/Library/Application Support/com.elgato.StreamDeck/Plugins/`.
3. Install Codex Reset Watcher in Applications. Start Watcher and Stream Deck.
   Drag the individual Watcher & Mac actions onto keys.

## Updates

Watcher updates from this fork replace the app in Applications. The plugin
and key assignments live in Stream Deck and stay in place. Existing v1 keys
reconnect automatically when a compatible Watcher starts. Rebuild the plugin
only to pick up plugin changes or to switch Mac architectures.

## Readings

The three usage keys read only active values through the Watcher login-session message port while visible. Percentages mean capacity left. The lower line counts down to reset. An asterisk marks an old reading. An expired window shows Updating. An absent report shows No data. Open app means the bridge is unavailable. Press any AI key to open Watcher. The deck never refreshes the accounts or redeems credits.

The other keys show CPU and GPU load, approximate physical memory in use, download and upload in decimal MB/s over active en interfaces, and internal battery status. Press to open Activity Monitor. Samples run every three seconds while keys are visible. A missing sensor shows a dash. No separate login, remote service or shell action is used. Stream Deck supplies the loopback WebSocket port at launch.

Run the staged executable with `--check` for hardware and edge cases, or `--live` to check the running Watcher. Remove the plugin folder while both apps are closed and restart Watcher to turn off the local port. See [privacy](../PRIVACY.md).
