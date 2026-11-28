#!/bin/sh
# Builds hither-tool (the Mac control tool in RacklightTool/) as a universal
# macOS binary and writes it gzipped to $1/hither-tool.gz.
#
# Run from the iOS app's build as a script phase: the iOS build's environment
# (SDKROOT, deployment targets, …) would make swiftc build for the wrong platform,
# so the compiler runs with a clean environment.
#
# Signing: ad-hoc. Copied to the Mac over SFTP, the file carries no quarantine
# flag, so Gatekeeper doesn't assess it; an ad-hoc signature is what Apple silicon
# needs to run it.
set -eu

out_dir="$1"
root="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

clean() {
    env -i PATH=/usr/bin:/bin HOME="$HOME" ${DEVELOPER_DIR:+DEVELOPER_DIR="$DEVELOPER_DIR"} "$@"
}

for arch in arm64 x86_64; do
    clean xcrun --sdk macosx swiftc -O -whole-module-optimization \
        -target "$arch-apple-macos12" \
        -module-name racklight_tool \
        "$root"/RacklightTool/*.swift \
        -o "$work/hither-tool-$arch"
done

clean xcrun lipo -create "$work/hither-tool-arm64" "$work/hither-tool-x86_64" -output "$work/hither-tool"
clean xcrun strip -x "$work/hither-tool"
clean /usr/bin/codesign --force --sign - --identifier app.hither.tool "$work/hither-tool"

mkdir -p "$out_dir"
gzip -9 -n -c "$work/hither-tool" > "$out_dir/hither-tool.gz"
