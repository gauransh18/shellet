#!/bin/sh
# Archives Shellet for a device the way a build that leaves this Mac should be made: with
# Config/Distribution.xcconfig, and as an archive (which strips the debug map). Then checks
# the archived app holds no home-folder path.
#
#   scripts/build-release.sh [extra xcodebuild settings, e.g. DEVELOPMENT_TEAM=ABCDE12345]
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
xcodegen generate >/dev/null
archive="build/Shellet.xcarchive"
rm -rf "$archive"
xcodebuild -project Racklight.xcodeproj -scheme Racklight -configuration Release \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build/DD -clonedSourcePackagesDirPath build/SPM \
  -xcconfig Config/Distribution.xcconfig -allowProvisioningUpdates \
  -archivePath "$archive" "$@" archive
app="$archive/Products/Applications/Racklight.app"
if grep -r -a -q -F "$HOME" "$app"; then
  echo "error: the archived app still contains your home folder path" >&2
  exit 1
fi
echo "Archived $archive"
