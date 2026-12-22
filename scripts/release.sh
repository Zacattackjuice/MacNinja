#!/usr/bin/env bash
# Build, sign and publish a MacNinja release to the public release channel.
#
#   ./scripts/release.sh 3.5.0
#   MACNINJA_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
#   MACNINJA_NOTARY_PROFILE="macninja-notary" ./scripts/release.sh 3.5.0
#
# The source repository is public (Zacattackjuice/MacNinja). This script
# uploads the ZIP to Zacattackjuice/MacNinja-Releases and updates its
# appcast.json, which is the feed every installed copy of MacNinja checks.
# It then commits/pushes the version bump to the source repository, tags the
# release, and mirrors the GitHub release there so releases are visible on
# both repos.
set -euo pipefail

VERSION="${1:-}"
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]]; then
  echo "usage: $0 MAJOR.MINOR[.PATCH]   e.g. ./scripts/release.sh 3.5.0" >&2
  exit 64
fi

RELEASES_REPO="${MACNINJA_RELEASES_REPO:-Zacattackjuice/MacNinja-Releases}"
SOURCE_REPO="${MACNINJA_SOURCE_REPO:-Zacattackjuice/MacNinja}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
DERIVED="$ROOT/build/release"
APP="$DERIVED/Build/Products/Release/MacNinja.app"
ZIP="$ROOT/build/MacNinja-$VERSION.zip"

if [[ -n "$(git status --porcelain)" ]]; then
  echo "error: working tree has uncommitted changes; commit them before releasing." >&2
  git status --short >&2
  exit 1
fi

# Bump the marketing version and increment the build number in project.yml,
# then regenerate the Xcode project.
python3 - "$VERSION" <<'PY'
import re, sys
version = sys.argv[1]
path = "project.yml"
text = open(path).read()
text, count = re.subn(r'(MARKETING_VERSION:\s*")[^"]+(")', rf'\g<1>{version}\g<2>', text, count=1)
if count != 1:
    sys.exit("project.yml: MARKETING_VERSION not found")
match = re.search(r'CURRENT_PROJECT_VERSION:\s*"([0-9]+)"', text)
if not match:
    sys.exit("project.yml: CURRENT_PROJECT_VERSION not found")
build = int(match.group(1)) + 1
text = re.sub(r'(CURRENT_PROJECT_VERSION:\s*")[0-9]+(")', rf'\g<1>{build}\g<2>', text, count=1)
open(path, "w").write(text)
print(f"version {version} (build {build})")
PY

if [[ ! -f Vendor/PureFence/Sources/Shared/Models.swift ]]; then
  echo "==> fetching PureFence submodule"
  git submodule update --init --recursive
fi

if [[ -x "$HOME/tools/bin/xcodegen" ]]; then
  "$HOME/tools/bin/xcodegen" generate >/dev/null
else
  xcodegen generate >/dev/null
fi

echo "building universal Release…"
xcodebuild \
  -project PureMac.xcodeproj \
  -scheme PureMac \
  -configuration Release \
  -derivedDataPath "$DERIVED" \
  ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=NO \
  build >/dev/null

if [[ ! -d "$APP" ]]; then
  echo "error: build did not produce $APP" >&2
  exit 1
fi

if [[ -n "${MACNINJA_SIGN_IDENTITY:-}" ]]; then
  echo "signing with $MACNINJA_SIGN_IDENTITY…"
  codesign --force --deep --options runtime --timestamp \
    --sign "$MACNINJA_SIGN_IDENTITY" "$APP"
  codesign --verify --deep --strict --verbose=2 "$APP"
else
  echo "warning: MACNINJA_SIGN_IDENTITY is not set; publishing an ad-hoc/unsigned build." >&2
  echo "         Gatekeeper will warn on other Macs until it is signed and notarized." >&2
  codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true
fi

rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"

if [[ -n "${MACNINJA_NOTARY_PROFILE:-}" ]]; then
  echo "notarizing…"
  xcrun notarytool submit "$ZIP" \
    --keychain-profile "$MACNINJA_NOTARY_PROFILE" --wait
  xcrun stapler staple "$APP"
  rm -f "$ZIP"
  ditto -c -k --keepParent "$APP" "$ZIP"
fi

SHA="$(shasum -a 256 "$ZIP" | awk '{print $1}')"
DISCLAIMER_FOOTER="

MacNinja is provided \"as is\", without warranty of any kind, express or implied. Use it at your own risk. To the maximum extent permitted by law, the authors and contributors are not liable for any claim, damages or other liability arising from the software or its use. Not affiliated with, endorsed by or sponsored by Apple Inc., PureMac, PureFence, RemoveMacAI, pared or Phosphor Icons. Apple, macOS, Apple Intelligence, Siri and other Apple marks are trademarks of Apple Inc. Third-party MIT notices: https://github.com/$RELEASES_REPO/blob/main/THIRD-PARTY-NOTICES.txt · Disclaimer: https://github.com/$RELEASES_REPO/blob/main/DISCLAIMER.md"
NOTES="${MACNINJA_NOTES:-MacNinja $VERSION}${DISCLAIMER_FOOTER}"

echo "publishing v$VERSION to $RELEASES_REPO…"
gh release create "v$VERSION" "$ZIP" \
  --repo "$RELEASES_REPO" \
  --title "MacNinja $VERSION" \
  --notes "$NOTES"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
git clone "git@github.com:$RELEASES_REPO.git" "$WORK/feed" >/dev/null 2>&1
# Keep the public release repo's licence, notices and disclaimer in sync with
# the source tree so every published build carries the required MIT notices.
cp "$ROOT/LICENSE" "$WORK/feed/LICENSE"
cp "$ROOT/DISCLAIMER.md" "$WORK/feed/DISCLAIMER.md"
cp "$ROOT/docs/THIRD-PARTY-NOTICES.txt" "$WORK/feed/THIRD-PARTY-NOTICES.txt"
python3 - "$WORK/feed/appcast.json" "$VERSION" "$SHA" "$RELEASES_REPO" "$NOTES" <<'PY'
import datetime, json, sys
path, version, sha, repo, notes = sys.argv[1:6]
feed = {
    "version": version,
    "build": 0,
    "minimumSystemVersion": "13.0",
    "publishedAt": datetime.datetime.now(datetime.timezone.utc)
        .replace(microsecond=0).isoformat().replace("+00:00", "Z"),
    "downloadURL": f"https://github.com/{repo}/releases/download/v{version}/MacNinja-{version}.zip",
    "sha256": sha,
    "notes": notes,
    "notesURL": f"https://github.com/{repo}/releases/tag/v{version}",
}
open(path, "w").write(json.dumps(feed, indent=2) + "\n")
print(json.dumps(feed, indent=2))
PY

# Keep the build number in the feed in sync with project.yml.
BUILD="$(python3 -c 'import re;print(re.search(r"CURRENT_PROJECT_VERSION:\s*\"([0-9]+)\"", open("project.yml").read()).group(1))')"
python3 - "$WORK/feed/appcast.json" "$BUILD" <<'PY'
import json, sys
path, build = sys.argv[1], int(sys.argv[2])
feed = json.load(open(path))
feed["build"] = build
open(path, "w").write(json.dumps(feed, indent=2) + "\n")
PY

(
  cd "$WORK/feed"
  git -c user.name="MacNinja Releases" -c user.email="releases@macninja.app" \
    add appcast.json LICENSE DISCLAIMER.md THIRD-PARTY-NOTICES.txt
  git -c user.name="MacNinja Releases" -c user.email="releases@macninja.app" \
    commit -q -m "chore: publish v$VERSION"
  git push -q origin main
)

# Commit the version bump, tag it, and mirror the release on the source repo
# so the Releases page is populated there as well as on the release channel.
echo "publishing source release v$VERSION to $SOURCE_REPO…"
git add project.yml PureMac.xcodeproj/project.pbxproj
git -c user.name="MacNinja" -c user.email="releases@macninja.app" \
  commit -q -m "chore: release $VERSION (build $BUILD)"
git tag "v$VERSION"
git push -q origin HEAD
git push -q origin "refs/tags/v$VERSION"
gh release create "v$VERSION" "$ZIP" \
  --repo "$SOURCE_REPO" \
  --title "MacNinja $VERSION" \
  --notes "$NOTES"

echo
echo "released v$VERSION (build $BUILD)"
echo "  zip:     $ZIP"
echo "  sha256:  $SHA"
echo "  feed:    https://raw.githubusercontent.com/$RELEASES_REPO/main/appcast.json"
echo "  release: https://github.com/$RELEASES_REPO/releases/tag/v$VERSION"
echo "  source:  https://github.com/$SOURCE_REPO/releases/tag/v$VERSION"
