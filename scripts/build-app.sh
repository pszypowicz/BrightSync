#!/usr/bin/env bash
# Assembles BrightSync.app from the SwiftPM release build: binary, Info.plist
# (version taken from the binary itself), icon, hardened-runtime signature.
set -euo pipefail

usage() {
  cat <<'EOF'
Build BrightSync.app from the SwiftPM release build. Needs Xcode 27.3 or
newer (macOS 27.3 SDK, Swift 6.4).

Usage: scripts/build-app.sh [--output <dir>] [--sign <identity>] [-h|--help]

Options:
  --output <dir>     Directory to place BrightSync.app in (default: dist)
  --sign <identity>  Codesign identity, matched as a substring against
                     'security find-identity' output (default: "Developer ID
                     Application", the release identity - dev builds too, so
                     TCC grants like Accessibility survive rebuilds). No
                     fallback: a missing match is a hard error, never a
                     silently different signature. Pass "adhoc" for an
                     ad hoc signed local build.
  -h, --help         Show this help.

Example:
  scripts/build-app.sh
EOF
}

output="dist"
sign="Developer ID Application"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --output)
      [[ $# -ge 2 ]] || { echo "error: --output needs a value" >&2; exit 2; }
      output="$2"; shift 2 ;;
    --sign)
      [[ $# -ge 2 ]] || { echo "error: --sign needs a value" >&2; exit 2; }
      sign="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "error: unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

repo="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo"

# Builds use the macOS 27.3 SDK (Xcode 27.3) or newer. Package.swift pins
# Swift tools 6.4, which an older toolchain refuses on its own.
min_sdk="27.3"
sdk="$(xcrun --sdk macosx --show-sdk-version)"
if [[ "$(printf '%s\n%s\n' "$min_sdk" "$sdk" | sort -V | head -1)" != "$min_sdk" ]]; then
  echo "error: macOS SDK $sdk is older than $min_sdk; build with Xcode $min_sdk or newer" >&2
  exit 1
fi

# The Swift driver links through clang with --sysroot, and clang reads the
# SDK version from SDKSettings only for -isysroot. Without -isysroot the
# binary records the deployment target as its SDK version, and frameworks
# use that value to pick linked-on-or-after behavior.
sdk_path="$(xcrun --sdk macosx --show-sdk-path)"
swift build -c release \
  -Xswiftc -Xclang-linker -Xswiftc -isysroot \
  -Xswiftc -Xclang-linker -Xswiftc "$sdk_path"
binary=".build/release/BrightSync"
linked_sdk="$(vtool -show-build "$binary" | awk '$1 == "sdk" {print $2; exit}')"
if [[ "$linked_sdk" != "$sdk" ]]; then
  echo "error: binary records SDK ${linked_sdk:-none} but the build used SDK $sdk" >&2
  exit 1
fi
version="$("$binary" --version)"

# The version is compiled in by the BuildMetadata prebuild plugin, whose
# output can survive a VERSION bump in a warm build directory - the binary
# then reports (and ships) the previous version. The packaged app must
# match the VERSION file.
expected="$(head -1 VERSION | tr -d '[:space:]')"
if [[ "$version" != "$expected" ]]; then
  echo "error: binary reports version $version but VERSION says $expected" >&2
  echo "Stale build metadata; run 'swift package clean' and rebuild." >&2
  exit 1
fi

app="$output/BrightSync.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/BrightSync"
sed "s/__VERSION__/$version/g" Packaging/Info.plist > "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist" > /dev/null
cp Packaging/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
if [[ "$sign" == "adhoc" ]]; then
  codesign --force --sign - --options runtime --identifier cz.szypowi.brightsync "$app"
else
  # || true: with set -e, a failing security query (locked/absent keychain)
  # would abort before the explicit error below.
  identity="$(security find-identity -v -p codesigning | awk -v id="$sign" '$0 ~ id {print $2; exit}' || true)"
  if [[ -z "$identity" ]]; then
    echo "error: no codesigning identity matching '$sign'" >&2
    echo "List identities with: security find-identity -v -p codesigning" >&2
    echo "Pick one with --sign <substring>, or --sign adhoc for an ad hoc signed dev build." >&2
    exit 1
  fi
  # --timestamp: notarization requires a secure timestamp.
  codesign --force --sign "$identity" --options runtime --timestamp \
    --identifier cz.szypowi.brightsync "$app"
fi
echo "built $app (version $version)"
