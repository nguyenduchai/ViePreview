#!/usr/bin/env bash
# Build ViePreview (Release, ký bằng chứng chỉ ghi trong project) rồi cài vào /Applications.
# Nguyên tắc: chỉ giữ bản mới nhất — xoá mọi bản cũ và các bản build còn sót để Finder
# "Mở bằng", Spotlight và Shortcuts không thấy ViePreview trùng lặp.
set -euo pipefail
cd "$(dirname "$0")/.."

APP=ViePreview
DEST="/Applications/$APP.app"
WORK="${TMPDIR:-/tmp}/$APP-install"
DERIVED="$WORK/DerivedData"
LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

step() { printf '\n\033[1;34m▸ %s\033[0m\n' "$*"; }

step "Build $APP (Release)"
rm -rf "$WORK"
xcodebuild -project "$APP.xcodeproj" -scheme "$APP" -configuration Release \
  -destination "generic/platform=macOS" -derivedDataPath "$DERIVED" clean build \
  | grep -E 'error:|\*\* BUILD' || true
BUILT="$DERIVED/Build/Products/Release/$APP.app"
[[ -d "$BUILT" ]] || { echo "Build thất bại" >&2; exit 1; }
codesign --verify --strict --deep "$BUILT"

step "Gỡ bản cũ"
if pgrep -x "$APP" >/dev/null; then
  osascript -e "quit app \"$APP\"" 2>/dev/null || true
  for _ in {1..20}; do pgrep -x "$APP" >/dev/null || break; sleep 0.25; done
  pkill -x "$APP" 2>/dev/null || true
fi
for old in "$DEST" "$HOME/Applications/$APP.app"; do
  [[ -e "$old" ]] && { "$LSREG" -u "$old" 2>/dev/null || true; rm -rf "$old"; echo "  đã xoá $old"; }
done

step "Cài $DEST"
ditto "$BUILT" "$DEST"
xattr -cr "$DEST" 2>/dev/null || true

step "Dọn bản build còn sót và đăng ký lại LaunchServices"
shopt -s nullglob
for leftover in \
  "$BUILT" \
  "${TMPDIR:-/tmp}/$APP-release/DerivedData/Build/Products"/*/"$APP.app" \
  "$HOME/Library/Developer/Xcode/DerivedData/$APP"-*/Build/Products/*/"$APP.app" \
  build/*/"$APP.app"; do
  "$LSREG" -u "$leftover" 2>/dev/null || true
  rm -rf "$leftover"
done
rm -rf "$WORK" "${TMPDIR:-/tmp}/$APP-release"
"$LSREG" -f "$DEST"

# Xác minh: LaunchServices chỉ còn biết đúng một ViePreview, ở /Applications.
PATHS=$("$LSREG" -dump 2>/dev/null | awk '/^path:/ && /'"$APP"'\.app/ {sub(/^path: +/, ""); sub(/ \(0x[0-9a-f]+\)$/, ""); print}' | sort -u)
echo "$PATHS"
if [[ "$PATHS" != "$DEST" ]]; then
  echo "⚠ LaunchServices còn đường dẫn ViePreview khác ngoài $DEST" >&2
fi
VERSION=$(defaults read "$DEST/Contents/Info" CFBundleShortVersionString)
BUILD=$(defaults read "$DEST/Contents/Info" CFBundleVersion)
step "Đã cài $APP $VERSION ($BUILD) vào $DEST"
