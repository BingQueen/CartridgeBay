#!/usr/bin/env bash
set -euo pipefail

# Embeds ES-DE.app (and any optional standalone emulator .app bundles) directly inside
# CartridgeBay.app/Contents/Resources/BundledApps/ so CartridgeBay detects and launches them out of the box.
#
# Usage:
#   ./packaging/bundle-apps.sh <path/to/CartridgeBay.app> [path/to/ES-DE.app ...]
#
# If no source .app paths are passed, the script automatically looks for /Applications/ES-DE.app
# and ~/Applications/ES-DE.app.

if [[ $# -lt 1 ]]; then
  echo "Usage: $0 <path/to/CartridgeBay.app> [path/to/ES-DE.app ...]" >&2
  exit 1
fi

CARTRIDGEBAY_APP="$1"
shift

if [[ ! -d "$CARTRIDGEBAY_APP/Contents/Resources" ]]; then
  echo "Error: '$CARTRIDGEBAY_APP' does not look like a valid macOS .app bundle." >&2
  exit 1
fi

SOURCE_APPS=()
if [[ $# -gt 0 ]]; then
  SOURCE_APPS=("$@")
else
  for candidate in "/Applications/ES-DE.app" "$HOME/Applications/ES-DE.app"; do
    if [[ -d "$candidate" ]]; then
      SOURCE_APPS+=("$candidate")
      break
    fi
  done
fi

if [[ ${#SOURCE_APPS[@]} -eq 0 ]]; then
  echo "Error: No source .app bundles specified and ES-DE.app was not found in /Applications or ~/Applications." >&2
  exit 1
fi

TARGET_DIR="$CARTRIDGEBAY_APP/Contents/Resources/BundledApps"
mkdir -p "$TARGET_DIR"

for app_path in "${SOURCE_APPS[@]}"; do
  if [[ ! -d "$app_path" || "$app_path" != *.app ]]; then
    echo "Skipping '$app_path' (not a .app bundle)." >&2
    continue
  fi
  app_name="$(basename "$app_path")"
  dest_path="$TARGET_DIR/$app_name"
  echo "Bundling $app_name -> $dest_path"
  rm -rf "$dest_path"
  ditto "$app_path" "$dest_path"
  xattr -dr com.apple.quarantine "$dest_path" 2>/dev/null || true
done

echo "Re-signing $CARTRIDGEBAY_APP with ad-hoc signature..."
codesign --force --deep --sign - --timestamp=none "$CARTRIDGEBAY_APP"
echo "Done. Bundled apps inside $TARGET_DIR:"
ls -1 "$TARGET_DIR"
