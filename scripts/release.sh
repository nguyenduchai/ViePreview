#!/usr/bin/env bash
# Build ViePreview (Release) → ký số → đóng gói DMG → notarize → (tùy chọn) đăng GitHub Release.
#
#   scripts/release.sh                 # chỉ build DMG vào build/release/
#   scripts/release.sh --publish       # build rồi đăng lên GitHub Release v<MARKETING_VERSION>
#
# Để người khác tải về mở được ngay (không bị Gatekeeper chặn) cần:
#   1. Chứng chỉ "Developer ID Application" trong Keychain (tài khoản Apple Developer trả phí).
#   2. Hồ sơ notarize lưu trong Keychain:
#        xcrun notarytool store-credentials ViePreview --apple-id <apple-id> --team-id <team-id>
#      (đổi tên hồ sơ bằng biến NOTARY_PROFILE nếu muốn)
# Thiếu một trong hai, script vẫn tạo DMG nhưng sẽ không cho --publish trừ khi thêm --allow-unnotarized.
set -euo pipefail
cd "$(dirname "$0")/.."

PUBLISH=0
ALLOW_UNNOTARIZED=0
for arg in "$@"; do
  case "$arg" in
    --publish) PUBLISH=1 ;;
    --allow-unnotarized) ALLOW_UNNOTARIZED=1 ;;
    *) echo "Tham số không hợp lệ: $arg" >&2; exit 2 ;;
  esac
done

APP=ViePreview
NOTARY_PROFILE="${NOTARY_PROFILE:-ViePreview}"
OUT=build/release
# Build và dựng DMG ngoài thư mục dự án: Documents/Desktop đồng bộ iCloud hay gắn xattr
# com.apple.FinderInfo vào .app, làm chữ ký bị từ chối.
WORK="${TMPDIR:-/tmp}/$APP-release"
DERIVED="$WORK/DerivedData"

step() { printf '\n\033[1;34m▸ %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m⚠ %s\033[0m\n' "$*" >&2; }

VERSION=$(xcodebuild -project "$APP.xcodeproj" -scheme "$APP" -configuration Release -showBuildSettings 2>/dev/null \
  | awk -F' = ' '/^ *MARKETING_VERSION /{print $2; exit}')
[[ -n "$VERSION" ]] || { echo "Không đọc được MARKETING_VERSION" >&2; exit 1; }
TAG="v$VERSION"
DMG="$OUT/$APP-$VERSION.dmg"

# Ưu tiên Developer ID; nếu không có thì dùng chứng chỉ ghi trong project (chỉ chạy được trên máy này).
DEVID_LINE=$(security find-identity -v -p codesigning | grep 'Developer ID Application' | head -1 || true)
if [[ -n "$DEVID_LINE" ]]; then
  IDENTITY=$(awk '{print $2}' <<<"$DEVID_LINE")
  TEAM=$(sed -E 's/.*\(([A-Z0-9]{10})\)".*/\1/' <<<"$DEVID_LINE")
  DISTRIBUTABLE=1
else
  # Không có Developer ID thì ký ad-hoc: chứng chỉ Apple Development không giúp gì trên máy khác
  # mà còn để lộ Apple ID (email) trong chữ ký của file phát hành.
  IDENTITY="-"
  TEAM=""
  DISTRIBUTABLE=0
  warn "Không có chứng chỉ Developer ID Application — ký ad-hoc; máy khác phải bấm \"Vẫn mở\" lần đầu."
fi

step "Build $APP $VERSION (Release)"
rm -rf "$OUT" "$WORK"
mkdir -p "$OUT" "$WORK"
SIGN_ARGS=(CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$IDENTITY" DEVELOPMENT_TEAM="$TEAM")
[[ $DISTRIBUTABLE == 1 ]] && SIGN_ARGS+=(OTHER_CODE_SIGN_FLAGS="--timestamp")
xcodebuild -project "$APP.xcodeproj" -scheme "$APP" -configuration Release \
  -destination "generic/platform=macOS" -derivedDataPath "$DERIVED" "${SIGN_ARGS[@]}" clean build | grep -E 'error:|warning: .*sign|\*\* BUILD' || true
APP_PATH="$DERIVED/Build/Products/Release/$APP.app"
[[ -d "$APP_PATH" ]] || { echo "Build thất bại" >&2; exit 1; }

step "Kiểm tra chữ ký app"
codesign --verify --strict --deep "$APP_PATH"
codesign -dvv "$APP_PATH" 2>&1 | grep -E '^(Authority|Signature)=' | head -1
lipo -archs "$APP_PATH/Contents/MacOS/$APP"

step "Đóng gói DMG"
STAGE="$WORK/dmg-root"
mkdir -p "$STAGE"
ditto "$APP_PATH" "$STAGE/$APP.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "$APP" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" 2>/dev/null >/dev/null
rm -rf "$STAGE"

NOTARIZED=0
if [[ $DISTRIBUTABLE == 1 ]]; then
  codesign --force --sign "$IDENTITY" --timestamp "$DMG"
  if xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
    step "Notarize (gửi lên Apple, thường mất 1–5 phút)"
    xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG"
    spctl --assess --type open --context context:primary-signature -v "$DMG"
    NOTARIZED=1
  else
    warn "Chưa có hồ sơ notarize '$NOTARY_PROFILE' — bỏ qua notarize."
  fi
fi

(cd "$OUT" && shasum -a 256 "$(basename "$DMG")" > "$(basename "$DMG").sha256")
step "Xong: $DMG ($(du -h "$DMG" | cut -f1))"

[[ $PUBLISH == 1 ]] || exit 0

if [[ $NOTARIZED == 0 && $ALLOW_UNNOTARIZED == 0 ]]; then
  echo "DMG chưa được notarize nên người tải về sẽ bị chặn. Thêm --allow-unnotarized nếu vẫn muốn đăng." >&2
  exit 1
fi

step "Đăng GitHub Release $TAG"
NOTES="## Cài đặt
1. Tải **$APP-$VERSION.dmg** bên dưới.
2. Mở DMG, kéo **$APP** vào **Applications**.

Yêu cầu macOS 26 trở lên."
if [[ $NOTARIZED == 0 ]]; then
  NOTES+="

> ⚠️ **Bản này chưa được Apple notarize**, nên lần đầu mở macOS sẽ chặn. Cách mở:
> 1. Mở ViePreview một lần (sẽ hiện cảnh báo) → bấm **Xong**.
> 2. Vào **Cài đặt hệ thống → Quyền riêng tư & Bảo mật**, kéo xuống, bấm **Vẫn mở** → nhập mật khẩu máy.
>
> Hoặc chạy trong Terminal: \`xattr -dr com.apple.quarantine /Applications/$APP.app\`"
fi
if gh release view "$TAG" >/dev/null 2>&1; then
  gh release upload "$TAG" "$DMG" "$DMG.sha256" --clobber
else
  gh release create "$TAG" "$DMG" "$DMG.sha256" --title "$APP $VERSION" --notes "$NOTES" --target "$(git rev-parse HEAD)"
fi
gh release view "$TAG" --json url -q .url
