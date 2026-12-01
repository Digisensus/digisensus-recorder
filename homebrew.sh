#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

USAGE="usage: homebrew.sh <version> <build> <dmg>   (TAP=<a clone of the tap> writes the cask there; PUSH=1 also commits and pushes it)"
VERSION="${1:?$USAGE}"
BUILD="${2:?$USAGE}"
DMG="${3:?$USAGE}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "The version is like 1.0.0" >&2; exit 1; }
[[ "$BUILD" =~ ^[0-9]+$ ]] || { echo "The build is a whole number" >&2; exit 1; }
[ -f "$DMG" ] || { echo "No disk image $DMG" >&2; exit 1; }

CASK=digisensus-recorder
OUT="${TAP:-dist/homebrew}/Casks"
mkdir -p "$OUT"

cat > "$OUT/$CASK.rb" <<CASK
cask "$CASK" do
  version "$VERSION,$BUILD"
  sha256 "$(shasum -a 256 "$DMG" | cut -d' ' -f1)"

  url "https://recorder.digisensus.com/v1/app/releases/#{version.csv.second}/dmg"
  name "Digisensus Recorder"
  desc "Call recorder with transcripts and AI meeting notes"
  homepage "https://digisensus.com/call-recorder-mac/"

  livecheck do
    url "https://recorder.digisensus.com/v1/app/appcast.xml"
    strategy :sparkle
  end

  auto_updates true
  depends_on arch: :arm64
  depends_on macos: :sequoia

  app "Digisensus Recorder.app"

  uninstall quit: "com.digisensus.recorder"

  zap trash: [
    "~/Library/Application Support/Digisensus Recorder",
    "~/Library/Caches/com.digisensus.recorder",
    "~/Library/HTTPStorages/com.digisensus.recorder",
    "~/Library/Preferences/com.digisensus.recorder.plist",
    "~/Library/Saved Application State/com.digisensus.recorder.savedState",
  ]
end
CASK

echo "Wrote $OUT/$CASK.rb"
[ "${PUSH:-0}" == 1 ] || exit 0
[ -n "${TAP:-}" ] || { echo "PUSH=1 needs TAP, a clone of the tap" >&2; exit 1; }
git -C "$TAP" add "Casks/$CASK.rb"
if git -C "$TAP" diff --cached --quiet; then
    echo "The tap already has $VERSION (build $BUILD)."
    exit 0
fi
git -C "$TAP" commit -q -m "$CASK $VERSION"
git -C "$TAP" push -q origin HEAD
echo "Pushed $CASK $VERSION to the tap."
