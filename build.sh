#!/bin/bash
# Build MDView.app, ad-hoc sign it, install it to /Applications and make it the
# default app for Markdown files.
#
#   ./build.sh               build + install + set as default
#   ./build.sh --no-install  build and sign only (result in build/MDView.app)
#   ./build.sh --dmg         build + install + default, then make build/MDView-<version>.dmg
#   ./build.sh --no-install --dmg   build and make the DMG without touching this Mac
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="MDView"
BUILD_DIR="build"
APP="$BUILD_DIR/$APP_NAME.app"
DEST="/Applications/$APP_NAME.app"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

INSTALL=1
DMG=0
for arg in "$@"; do
  case "$arg" in
    --no-install) INSTALL=0 ;;
    --dmg) DMG=1 ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done

echo "==> Building (release, universal: arm64 + x86_64)"
swift build -c release --arch arm64 --arch x86_64
BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"

echo "==> Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"
cp Info.plist "$APP/Contents/Info.plist"
cp -R Resources/ "$APP/Contents/Resources/"
printf 'APPL????' > "$APP/Contents/PkgInfo"
plutil -lint "$APP/Contents/Info.plist" >/dev/null

# SIGN_IDENTITY defaults to ad-hoc ("-"). For a release build set it to a
# "Developer ID Application: ..." identity; that also turns on the hardened
# runtime and a secure timestamp, which notarization requires.
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
xattr -cr "$APP"   # codesign refuses bundles with Finder info / quarantine detritus
if [[ "$SIGN_IDENTITY" == "-" ]]; then
  echo "==> Ad-hoc signing"
  codesign --force --deep -s - "$APP"
else
  echo "==> Signing with: $SIGN_IDENTITY"
  codesign --force --deep --options runtime --timestamp -s "$SIGN_IDENTITY" "$APP"
fi
codesign --verify --deep --strict "$APP"

if [[ $INSTALL -eq 1 ]]; then
  echo "==> Installing to $DEST"
  osascript -e "tell application \"$APP_NAME\" to quit" >/dev/null 2>&1 || true
  rm -rf "$DEST"
  cp -R "$APP" "$DEST"
  xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true

  echo "==> Registering with Launch Services"
  "$LSREGISTER" -f "$DEST"

  if command -v duti >/dev/null 2>&1; then
    echo "==> Setting MDView as the default Markdown app"
    BID=$(defaults read "$DEST/Contents/Info" CFBundleIdentifier)
    # The UTI has to be set as well; extensions alone did not stick on this Mac.
    for t in net.daringfireball.markdown .md .markdown .mdown .mkd; do
      duti -s "$BID" "$t" all
    done
    # Launch Services takes a moment to apply the change; wait up to ~5s.
    for _ in 1 2 3 4 5 6 7 8 9 10; do
      duti -x md 2>/dev/null | grep -q "$BID" && break
      sleep 0.5
    done
    echo "duti -x md reports:"
    duti -x md
  else
    echo "!! duti not found (brew install duti), skipping default-app setup"
  fi
fi

if [[ $DMG -eq 1 ]]; then
  VERSION=$(defaults read "$PWD/$APP/Contents/Info" CFBundleShortVersionString)
  DMG_PATH="$BUILD_DIR/$APP_NAME-$VERSION.dmg"
  STAGE="$BUILD_DIR/dmg"
  echo "==> Making $DMG_PATH"
  rm -rf "$STAGE" "$DMG_PATH"
  mkdir -p "$STAGE"
  cp -R "$APP" "$STAGE/"
  ln -s /Applications "$STAGE/Applications"
  hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -ov -format UDZO "$DMG_PATH" >/dev/null
  if [[ "$SIGN_IDENTITY" != "-" ]]; then
    codesign --force --timestamp -s "$SIGN_IDENTITY" "$DMG_PATH"
  fi
  rm -rf "$STAGE"
  echo "DMG ready: $DMG_PATH"
  if [[ "$SIGN_IDENTITY" == "-" ]]; then
    echo "On the other Mac: drag MDView to Applications. It is ad-hoc signed, not notarized, so the"
    echo "first launch needs System Settings > Privacy & Security > Open Anyway (see README)."
  else
    echo "Signed with Developer ID. Notarize and staple it before sharing (see .github/workflows/release.yml)."
  fi
fi

echo "==> Done"
