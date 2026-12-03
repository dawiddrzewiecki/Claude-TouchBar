#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

MIN_MACOS="10.15"
OUT="build/obj"
APP="build/Claude Touch Bar.app"

if [ "${UNIVERSAL:-0}" = "1" ]; then ARCHS="arm64 x86_64"; else ARCHS="${ARCHS:-$(uname -m)}"; fi

build_with_swiftpm() {
  local arch_flags=()
  if [ "$ARCHS" != "$(uname -m)" ]; then
    for a in $ARCHS; do arch_flags+=(--arch "$a"); done
  fi
  swift build -c release --product ClaudeTouchBar "${arch_flags[@]+"${arch_flags[@]}"}" &&
  swift build -c release --product cctb "${arch_flags[@]+"${arch_flags[@]}"}" &&
  BIN=$(swift build -c release --show-bin-path "${arch_flags[@]+"${arch_flags[@]}"}") &&
  cp "$BIN/ClaudeTouchBar" "$OUT/ClaudeTouchBar" &&
  cp "$BIN/cctb" "$OUT/cctb"
}

build_with_swiftc() {
  local sdk; sdk=$(xcrun --sdk macosx --show-sdk-path)
  local slices_app=() slices_cli=()
  for a in $ARCHS; do
    local d="$OUT/$a"; mkdir -p "$d"
    local tgt="$a-apple-macos$MIN_MACOS"
    echo "swiftc: $tgt"
    swiftc -O -sdk "$sdk" -target "$tgt" -parse-as-library -whole-module-optimization \
      -module-name ClaudeBarCore -emit-module -emit-module-path "$d/ClaudeBarCore.swiftmodule" \
      -emit-library -static -o "$d/libClaudeBarCore.a" Sources/ClaudeBarCore/*.swift
    swiftc -O -sdk "$sdk" -target "$tgt" -I "$d" -L "$d" -lClaudeBarCore \
      -module-name ClaudeTouchBar -o "$d/ClaudeTouchBar" Sources/ClaudeTouchBar/*.swift
    swiftc -O -sdk "$sdk" -target "$tgt" -I "$d" -L "$d" -lClaudeBarCore \
      -module-name cctb -o "$d/cctb" Sources/cctb/*.swift
    slices_app+=("$d/ClaudeTouchBar"); slices_cli+=("$d/cctb")
  done
  lipo -create "${slices_app[@]}" -output "$OUT/ClaudeTouchBar"
  lipo -create "${slices_cli[@]}" -output "$OUT/cctb"
}

version_number() { echo "$1" | awk -F. '{ print $1 * 10000 + $2 * 100 + $3 }'; }

expected_minos() { if [ "$1" = "arm64" ]; then echo "11.0"; else echo "$MIN_MACOS"; fi; }

check_minos() {
  local ok=0 bin a want got
  for bin in "$OUT/ClaudeTouchBar" "$OUT/cctb"; do
    for a in $(lipo -archs "$bin"); do
      want=$(expected_minos "$a")
      got=$(vtool -arch "$a" -show-build "$bin" 2>/dev/null | awk '/minos/ { print $2; exit }')
      [ -n "$got" ] || continue
      if [ "$(version_number "$got")" -gt "$(version_number "$want")" ]; then
        echo "$(basename "$bin") ($a) requires macOS $got, expected $want"
        ok=1
      fi
    done
  done
  return $ok
}

rm -rf "$OUT"; mkdir -p "$OUT"
if [ "${USE_SWIFTC:-0}" != "1" ] && build_with_swiftpm && check_minos; then
  echo "Built with SwiftPM"
else
  echo "Building with swiftc"
  rm -rf "$OUT"; mkdir -p "$OUT"
  build_with_swiftc
  check_minos || { echo "error: the build does not run on macOS $MIN_MACOS" >&2; exit 1; }
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources"
cp "$OUT/ClaudeTouchBar" "$APP/Contents/MacOS/ClaudeTouchBar"
cp "$OUT/cctb" "$APP/Contents/Helpers/cctb"
cp Resources/Info.plist "$APP/Contents/Info.plist"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/"
codesign --force --sign - "$APP/Contents/Helpers/cctb"
codesign --force --sign - "$APP"
ARCHS_BUILT=$(lipo -archs "$APP/Contents/MacOS/ClaudeTouchBar")
echo "Built $APP ($ARCHS_BUILT, macOS $MIN_MACOS+)"

case "$ARCHS_BUILT" in
  arm64) FLAVOR="AppleSilicon" ;;
  x86_64) FLAVOR="Intel" ;;
  *) FLAVOR="Universal" ;;
esac

for arg in "$@"; do
  case "$arg" in
    --install)
      pkill -x ClaudeTouchBar || true
      rm -rf "/Applications/Claude Touch Bar.app"
      cp -R "$APP" /Applications/
      open "/Applications/Claude Touch Bar.app"
      echo "Installed to /Applications"
      ;;
    --zip)
      ZIP="build/Claude-Touch-Bar-$FLAVOR.zip"
      rm -f "$ZIP"
      ditto -c -k --keepParent "$APP" "$ZIP"
      echo "Zipped $ZIP"
      ;;
    --dmg)
      DMG="build/Claude-Touch-Bar-$FLAVOR.dmg"
      STAGE="build/dmg"
      rm -rf "$STAGE" "$DMG"
      mkdir -p "$STAGE"
      cp -R "$APP" "$STAGE/"
      ln -s /Applications "$STAGE/Applications"
      hdiutil create -volname "Claude Touch Bar" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
      rm -rf "$STAGE"
      echo "Created $DMG"
      ;;
  esac
done
