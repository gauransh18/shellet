#!/bin/bash
# 1. Mechanical: searches the app's tracked assets (asset catalog, art, StoreKit config,
#    docs, every tracked image) and the built Release app (including the gzipped Mac tool
#    inside it; Debug builds never ship and carry build paths by design) for this machine's personal terms, derived here at run time.
#    The app scanned is an archive made the way builds that leave the Mac are made
#    (Config/Distribution.xcconfig, archive strip; see scripts/build-release.sh), not the
#    unstripped simulator build, whose debug map always holds build paths
#    so they are never written into the repo: the account name, full name, git name and
#    email, computer and host names, and home-folder paths.
# 2. Lists every image that ships or is published (tracked images, app bundle images) plus
#    this run's screenshots, for a person to look at.
. "$(dirname "$0")/lib.sh"
TERMS="$CHECK_DIR/.terms"   # deleted at the end; never printed
{
  echo "/Users/$USER"
  id -un; id -F 2>/dev/null
  git config user.name; git config user.email
  scutil --get ComputerName 2>/dev/null; scutil --get LocalHostName 2>/dev/null
  hostname -s
} | awk 'length($0) >= 4' | sort -u > "$TERMS"
nterms=$(wc -l < "$TERMS" | tr -d ' ')
SCAN="$CHECK_DIR/scan"; rm -rf "$SCAN"; mkdir -p "$SCAN"
ARCHIVE="$ROOT/build/eval-archive.xcarchive"
rm -rf "$ARCHIVE"
xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath "$ROOT/build/eval-archive" \
  -clonedSourcePackagesDirPath "$SPM_DIR" -xcconfig Config/Distribution.xcconfig \
  CODE_SIGNING_ALLOWED=NO -archivePath "$ARCHIVE" archive > "$CHECK_DIR/archive.log" 2>&1 \
  || { reason "the distribution archive failed to build (see archive.log)"; exit 1; }
for app in "$ARCHIVE/Products/Applications/Racklight.app"; do
  [ -d "$app" ] || continue
  name=$(basename "$(dirname "$app")")
  cp -R "$app" "$SCAN/$name.app"
  find "$SCAN/$name.app" -name '*.gz' -exec gunzip -kf {} \; 2>/dev/null
done
hits="$CHECK_DIR/hits.txt"; : > "$hits"
# The app's tracked assets and images, and the built Release bundle.
{ git ls-files -co --exclude-standard -z -- Racklight/Assets.xcassets art StoreKit docs
  git ls-files -co --exclude-standard -z | tr '\0' '\n' | grep -iE '\.(png|jpe?g|heic|gif|webp|pdf|svg)$' | tr '\n' '\0'; } \
  | xargs -0 grep -a -i -l -F -f "$TERMS" 2>/dev/null | sed 's/^/repo: /' >> "$hits"
grep -r -a -i -l -F -f "$TERMS" "$SCAN" 2>/dev/null | sed "s|^$SCAN/|bundle: |" >> "$hits"
rm -f "$TERMS"
n=$(wc -l < "$hits" | tr -d ' ')
echo "METRIC personal_term_hits=$n"
echo "Files containing a personal term ($n):"; cat "$hits"
# Images for a person to check.
list="$CHECK_DIR/images.txt"; : > "$list"
git ls-files -co --exclude-standard | grep -iE '\.(png|jpe?g|heic|gif|webp)$' >> "$list"
find "$SCAN" -type f \( -iname '*.png' -o -iname '*.jpg' \) ! -path '*AppIcon*' | sed "s|^$ROOT/||" >> "$list"
# Screenshots meant for showing people: the demo-mode looks shots. (Other checks run on the
# live network, where the app correctly lists computers it discovers; that evidence stays
# local in the gitignored run folder.)
find "$EVAL_RUN_DIR/looks" -type f -name '*.png' 2>/dev/null | sed "s|^$ROOT/||" >> "$list"
echo "METRIC images_to_review=$(wc -l < "$list" | tr -d ' ')"
while read -r f; do echo "EVIDENCE: $f"; done < "$list"
if [ "$n" -gt 0 ]; then reason "$n file(s) contain a personal term from this machine (see hits.txt in the run folder)"; exit 1; fi
reason "0 of $nterms personal terms found in tracked assets or the Release app; images listed for review"
