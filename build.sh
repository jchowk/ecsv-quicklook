#!/bin/zsh
# Build "ECSV Quick Look.app" (host app + Quick Look preview and thumbnail extensions)
# with swiftc only; no Xcode project required (Apple's Command Line Tools are enough).
#
#   ./build.sh              build a universal (arm64 + x86_64) app into ./build
#   ./build.sh install      build, copy to ~/Applications, and register with Quick Look
#   ./build.sh uninstall    unregister and remove ~/Applications/ECSV Quick Look.app
#
# Environment:
#   SIGN_ID   codesigning identity (default "-" = ad hoc, fine for building locally)
#   ARCHS     architectures to build (default: this Mac's own, e.g. arm64);
#             ARCHS="arm64 x86_64" builds a universal app
set -euo pipefail

BASE_DIR=${0:A:h}
BUILD="$BASE_DIR/build"
APP_NAME="ECSV Quick Look.app"
APP="$BUILD/$APP_NAME"
DEST="$HOME/Applications/$APP_NAME"
BUNDLE_ID="io.github.jchowk.ECSVQuickLook"
MIN_MACOS="13"
ARCHS=(${=ARCHS:-$(uname -m)})
SIGN_ID="${SIGN_ID:--}"
LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

uninstall() {
    if [[ -d "$DEST" ]]; then
        echo "==> Unregistering and removing $DEST"
        pluginkit -r "$DEST/Contents/PlugIns/ECSVPreview.appex" 2>/dev/null || true
        pluginkit -r "$DEST/Contents/PlugIns/ECSVThumbnail.appex" 2>/dev/null || true
        "$LSREG" -u "$DEST" 2>/dev/null || true
        rm -rf "$DEST"
        qlmanage -r >/dev/null 2>&1 || true
    else
        echo "Nothing to remove: $DEST does not exist"
    fi
}

if [[ "${1:-}" == "uninstall" ]]; then
    uninstall
    exit 0
fi

# compile <output> <swiftc args...>: build each architecture, then merge with lipo
compile() {
    local out=$1; shift
    local slices=()
    for arch in $ARCHS; do
        swiftc -O -swift-version 5 -target "$arch-apple-macos$MIN_MACOS" -o "$out.$arch" "$@"
        slices+=("$out.$arch")
    done
    lipo -create -output "$out" $slices
    rm -f $slices
}

rm -rf "$APP"
APPEX="$APP/Contents/PlugIns/ECSVPreview.appex"
THUMB="$APP/Contents/PlugIns/ECSVThumbnail.appex"
mkdir -p "$APP/Contents/MacOS" "$APPEX/Contents/MacOS" "$THUMB/Contents/MacOS"
SHARED=("$BASE_DIR"/Sources/Shared/*.swift)
# Extensions have no main(); Foundation's NSExtensionMain is the entry point.
EXT_FLAGS=(-application-extension -parse-as-library -Xlinker -e -Xlinker _NSExtensionMain)

echo "==> Compiling preview extension ($ARCHS)"
compile "$APPEX/Contents/MacOS/ECSVPreview" $EXT_FLAGS -module-name ECSVPreview \
    -framework QuickLookUI -framework UniformTypeIdentifiers \
    $SHARED "$BASE_DIR"/Sources/Extension/*.swift
cp "$BASE_DIR/Resources/Extension-Info.plist" "$APPEX/Contents/Info.plist"

echo "==> Compiling thumbnail extension ($ARCHS)"
compile "$THUMB/Contents/MacOS/ECSVThumbnail" $EXT_FLAGS -module-name ECSVThumbnail \
    -framework QuickLookThumbnailing -framework AppKit \
    $SHARED "$BASE_DIR"/Sources/Thumbnail/*.swift
cp "$BASE_DIR/Resources/Thumbnail-Info.plist" "$THUMB/Contents/Info.plist"

echo "==> Compiling host app ($ARCHS)"
compile "$APP/Contents/MacOS/ECSVQuickLook" -module-name ECSVQuickLook "$BASE_DIR"/Sources/App/main.swift
cp "$BASE_DIR/Resources/App-Info.plist" "$APP/Contents/Info.plist"

echo "==> Compiling ecsv2html CLI ($ARCHS)"
compile "$BUILD/ecsv2html" $SHARED "$BASE_DIR"/Sources/CLI/main.swift

echo "==> Signing (identity: $SIGN_ID)"
# Sign inside-out. Each extension needs the sandbox entitlement or Quick Look will not load it.
for ext in "$APPEX" "$THUMB"; do
    codesign --force --sign "$SIGN_ID" --options runtime \
        --entitlements "$BASE_DIR/Resources/Extension.entitlements" "$ext"
done
codesign --force --sign "$SIGN_ID" --options runtime "$APP"
codesign --verify --deep --strict "$APP"

if [[ "${1:-}" == "install" ]]; then
    echo "==> Installing to $DEST"
    mkdir -p "$HOME/Applications"
    rm -rf "$DEST"
    ditto "$APP" "$DEST"
    "$LSREG" -f -R "$DEST"
    for ext in ECSVPreview ECSVThumbnail; do
        pluginkit -a "$DEST/Contents/PlugIns/$ext.appex"
    done
    pluginkit -e use -i "$BUNDLE_ID.Preview"
    pluginkit -e use -i "$BUNDLE_ID.Thumbnail"
    qlmanage -r >/dev/null 2>&1; qlmanage -r cache >/dev/null 2>&1
    echo "==> Registered extensions:"
    pluginkit -m -v -i "$BUNDLE_ID.Preview"
    pluginkit -m -v -i "$BUNDLE_ID.Thumbnail"
fi
echo "Done: $APP"
