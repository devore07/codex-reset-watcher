"""Check a release ZIP. With --sign, sign it and its appcast using the local Keychain."""

import argparse
import base64
import hashlib
import os
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
RELEASES = "https://github.com/devore07/codex-reset-watcher/releases"
ACCOUNT = "devore07.codex-reset-watcher.updates"
BUNDLE_ID = "com.jordanedai.codex-reset-watcher"
PUBLIC_KEY = (ROOT / "Assets/SparklePublicKey.txt").read_text().strip()
CONTENTS = "Codex Reset Watcher.app/Contents/"


def check(archive):
    with zipfile.ZipFile(archive) as package:
        entry = CONTENTS + "Info.plist"
        if package.namelist().count(entry) != 1 or package.getinfo(entry).file_size > 65536:
            raise SystemExit("Expected a single app Info.plist.")
        info = plistlib.loads(package.read(entry))
        for path in ("MacOS/CodexResetWatcher", "Frameworks/Sparkle.framework/Versions/B/Sparkle", "Resources/Sparkle-LICENSE.txt"):
            if package.namelist().count(CONTENTS + path) != 1:
                raise SystemExit(f"Missing or duplicate entry: {path}")
    version = info["CFBundleShortVersionString"]
    if not re.fullmatch(r"(?:0|[1-9][0-9]{0,3})(?:\.(?:0|[1-9][0-9]{0,3})){2}", version):
        raise SystemExit("Expected a stable three-part version.")
    if archive.name != f"Codex.Reset.Watcher.v{version}.zip" or len(base64.b64decode(PUBLIC_KEY, validate=True)) != 32:
        raise SystemExit("Invalid release filename or public key.")
    required = {
        "CFBundleIdentifier": BUNDLE_ID, "CFBundleVersion": version, "LSMinimumSystemVersion": "14.0",
        "SUFeedURL": RELEASES + "/latest/download/appcast.xml", "SUPublicEDKey": PUBLIC_KEY,
        "SURequireSignedFeed": True, "SURequireFeedBundleIdentifier": True, "SUVerifyUpdateBeforeExtraction": True,
        "SUSignedFeedFailureExpirationInterval": 0, "SUAllowsKeyRotationBeforeExtraction": False,
        "SUAllowsAutomaticUpdates": False, "SUEnableAutomaticChecks": False, "SUEnableSystemProfiling": False,
        "SUAllowsPackageUpdates": False, "SUShowReleaseNotes": False, "SUScheduledCheckInterval": 86400,
    }
    for key, value in required.items():
        if type(info.get(key)) is not type(value) or info[key] != value:
            raise SystemExit(f"Unexpected update configuration: {key}")
    return version


def sign(archive, version, tools):
    # Verify both executables before giving them access to the signing key.
    for digest, name in (
        ("c37679f98d9121981cf7b2d18592fdc8b44931bffa604acf10c9e11791b6222e", "generate_keys"),
        ("43c249771bafc3aa581228abae00731a012d324691b8292860896635050be76b", "sign_update"),
    ):
        if hashlib.sha256((tools / name).read_bytes()).hexdigest() != digest:
            raise SystemExit(f"Unexpected Sparkle signing tool: {name}")
    public = subprocess.check_output([tools / "generate_keys", "--account", ACCOUNT, "-p"], text=True).strip()
    if public != PUBLIC_KEY:
        raise SystemExit("The local signing key does not match the app.")
    signer = [tools / "sign_update", "--account", ACCOUNT]
    signature = subprocess.check_output([*signer, "-p", archive], text=True).strip()
    if len(base64.b64decode(signature, validate=True)) != 64:
        raise SystemExit("Invalid archive signature.")
    subprocess.run([*signer, "--verify", archive, signature], check=True)
    url = f"{RELEASES}/download/v{version}/{archive.name}"
    with tempfile.TemporaryDirectory(dir=archive.parent) as work:
        feed = Path(work) / "appcast.xml"
        feed.write_text(f"""<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Codex Reset Watcher</title>
    <sparkle:bundleIdentifier>{BUNDLE_ID}</sparkle:bundleIdentifier>
    <item>
      <title>Codex Reset Watcher {version}</title>
      <sparkle:version>{version}</sparkle:version>
      <sparkle:shortVersionString>{version}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <enclosure url="{url}" length="{archive.stat().st_size}" type="application/octet-stream" sparkle:edSignature="{signature}" />
    </item>
  </channel>
</rss>
""", encoding="utf-8")
        subprocess.run([*signer, feed], check=True)
        subprocess.run([*signer, "--verify", feed], check=True)
        feed.replace(archive.parent / feed.name)
    print(f"Verified and signed {archive.name} and appcast.xml. Publish these exact files together.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("--sign", action="store_true", help="Create appcast.xml beside the verified ZIP.")
    args = parser.parse_args()
    if args.archive.is_symlink():
        parser.error("Symbolic links are unsupported. Use the release ZIP directly.")
    archive = args.archive.resolve()
    version = check(archive)
    if args.sign:
        scratch = Path(os.environ.get("SWIFTPM_SCRATCH_PATH", "/tmp/codex-reset-watcher-build"))
        bins = list(scratch.glob("artifacts/*/Sparkle/bin"))
        if len(bins) != 1:
            raise SystemExit("Run script/package.sh first to resolve the pinned signing tools.")
        sign(archive, version, bins[0])
    else:
        print(f"Verified v{version} updater configuration. No signing key accessed.")
