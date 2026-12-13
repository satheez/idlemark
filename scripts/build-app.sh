#!/usr/bin/env bash
# Builds Idlemark.app from the Swift package.
#
#   ./scripts/build-app.sh              release build → build/Idlemark.app
#   ./scripts/build-app.sh --install    …and copy it to /Applications, then open it
#   ./scripts/build-app.sh --universal  Apple silicon + Intel binary
#   ./scripts/build-app.sh --zip        …and zip it into dist/Idlemark-<version>-mac.zip
#
# IDLEMARK_VERSION=1.2.3 sets the version shown in the app (the release build uses the tag).
# SIGN_IDENTITY=- signs ad hoc, as the GitHub build does.
set -euo pipefail

cd "$(dirname "$0")/.."

APP_NAME="Idlemark"
INSTALL=0
ZIP=0
ARCH_ARGS=()

for arg in "$@"; do
    case "$arg" in
        --install) INSTALL=1 ;;
        --zip) ZIP=1 ;;
        --universal) ARCH_ARGS=(--arch arm64 --arch x86_64) ;;
        -h|--help) sed -n '2,11p' "$0"; exit 0 ;;
        *) echo "Unknown option: $arg" >&2; exit 64 ;;
    esac
done

echo "▸ Building ${APP_NAME}…"
swift build -c release --product "$APP_NAME" ${ARCH_ARGS[@]+"${ARCH_ARGS[@]}"}
BIN_DIR="$(swift build -c release ${ARCH_ARGS[@]+"${ARCH_ARGS[@]}"} --show-bin-path)"

APP="build/$APP_NAME.app"
echo "▸ Assembling ${APP}…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [ -n "${IDLEMARK_VERSION:-}" ]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $IDLEMARK_VERSION" "$APP/Contents/Info.plist"
fi
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP/Contents/PkgInfo"
xattr -cr "$APP"

# macOS forgets folder permissions when an app's signature changes, and an ad-hoc signature changes on
# every build. So use SIGN_IDENTITY if set, or the local certificate Reelmark's build script made.
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -p codesigning 2>/dev/null \
    | awk 'index($0, "\"Reelmark Local\"") { print $2; exit }')}"
if [ "$IDENTITY" = "-" ]; then
    echo "▸ Signing ad hoc"
    codesign --force --sign - "$APP"
elif [ -n "$IDENTITY" ] && codesign --force --timestamp=none --sign "$IDENTITY" "$APP" 2>/dev/null; then
    echo "▸ Signed with a local certificate"
else
    echo "▸ Signing ad hoc (macOS will ask for folder access again after each build)"
    codesign --force --sign - "$APP"
fi

if [ "$ZIP" -eq 1 ]; then
    mkdir -p dist
    ZIP_FILE="dist/$APP_NAME-$VERSION-mac.zip"
    rm -f "$ZIP_FILE"
    ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP_FILE"
    echo "▸ Zipped $ZIP_FILE"
fi

if [ "$INSTALL" -eq 1 ]; then
    echo "▸ Installing to /Applications…"
    if pgrep -x "$APP_NAME" >/dev/null; then
        osascript -e "quit app \"$APP_NAME\"" || true
        sleep 1
    fi
    rm -rf "/Applications/$APP_NAME.app"
    ditto "$APP" "/Applications/$APP_NAME.app"
    open "/Applications/$APP_NAME.app"
    echo "✓ Installed /Applications/$APP_NAME.app"
else
    echo "✓ Built $APP  (run with: open \"$APP\")"
fi
