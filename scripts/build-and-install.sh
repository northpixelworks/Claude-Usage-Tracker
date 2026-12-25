#!/bin/bash
# Build the custom fork and install to /Applications.
# The old app is only removed once the new one is built and copied next to it.
#
# INSTALL_DIR=/some/dir   install somewhere else
# NO_LAUNCH=1             don't register or launch the installed app

set -euo pipefail

cd "$(dirname "$0")/.."

APP_NAME="Claude Usage"
INSTALL_DIR="${INSTALL_DIR:-/Applications}"
DEST="$INSTALL_DIR/$APP_NAME.app"
STAGED="$INSTALL_DIR/.$APP_NAME.app.new"

# A build folder of its own, so another DerivedData copy can't be picked up.
BUILD_DIR="${BUILD_DIR:-$HOME/Library/Caches/claude-usage-tracker-build}"
BUILT="$BUILD_DIR/Build/Products/Debug/$APP_NAME.app"
LOG="$BUILD_DIR/build.log"

mkdir -p "$BUILD_DIR"
# Without the previous product, an existing app means this run built it.
rm -rf "$BUILT"

echo "Building..."
if ! xcodebuild -project "Claude Usage.xcodeproj" \
  -scheme "Claude Usage" \
  -configuration Debug \
  -derivedDataPath "$BUILD_DIR" \
  build \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO \
  > "$LOG" 2>&1; then
  grep -E "error:|BUILD" "$LOG" || tail -20 "$LOG"
  echo "ERROR: Build failed, installed app left unchanged. Full log: $LOG"
  exit 1
fi

if [ ! -x "$BUILT/Contents/MacOS/$APP_NAME" ]; then
  echo "ERROR: Built app not found at $BUILT, installed app left unchanged."
  exit 1
fi
echo "Build succeeded."

echo "Installing to $INSTALL_DIR..."
trap 'rm -rf "$STAGED"' EXIT
rm -rf "$STAGED"
cp -R "$BUILT" "$STAGED"
test -x "$STAGED/Contents/MacOS/$APP_NAME"

# Quit only the copy being replaced, and wait until it is gone.
pkill -f "^$DEST/Contents/MacOS/" 2>/dev/null || true
for _ in 1 2 3 4 5 6 7 8 9 10; do
  pgrep -f "^$DEST/Contents/MacOS/" >/dev/null 2>&1 || break
  sleep 0.5
done

# Must rm first to bust macOS app cache.
rm -rf "$DEST"
mv "$STAGED" "$DEST"

if [ "${NO_LAUNCH:-0}" != "1" ]; then
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST"
  echo "Launching..."
  open "$DEST"
fi
echo "Done."
