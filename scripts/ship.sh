#!/usr/bin/env bash
# "Chốt build": một lệnh làm tất cả.
#   1. Commit + đẩy mọi thay đổi còn dở lên GitHub.
#   2. Tăng phiên bản (0.1 → 0.1.1 → 0.1.2 …; build number +1), commit, đẩy.
#   3. Build DMG và đăng GitHub Release v<phiên bản> (scripts/release.sh).
#   4. Cài app vào /Applications, xoá mọi bản cũ (scripts/install.sh).
#
#   scripts/ship.sh               # tăng bản vá (patch)
#   scripts/ship.sh 0.2           # đặt phiên bản cụ thể
#   scripts/ship.sh --no-bump     # giữ phiên bản, ghi đè DMG của release hiện tại
set -euo pipefail
cd "$(dirname "$0")/.."
export VIEPREVIEW_NO_AUTOPUSH=1

PBX=ViePreview.xcodeproj/project.pbxproj
BUMP=1
NEW_VERSION=""
for arg in "$@"; do
  case "$arg" in
    --no-bump) BUMP=0 ;;
    [0-9]*) NEW_VERSION="$arg" ;;
    *) echo "Tham số không hợp lệ: $arg" >&2; exit 2 ;;
  esac
done

step() { printf '\n\033[1;35m■ %s\033[0m\n' "$*"; }

[[ "$(git symbolic-ref --short HEAD)" == main ]] || { echo "Chỉ chốt build trên nhánh main" >&2; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "gh chưa đăng nhập: chạy 'gh auth login'" >&2; exit 1; }

step "Đẩy thay đổi còn dở lên GitHub"
scripts/auto-push.sh

if [[ $BUMP == 1 ]]; then
  CUR=$(awk -F' = |;' '/MARKETING_VERSION = /{print $2; exit}' "$PBX")
  BUILD=$(awk -F' = |;' '/CURRENT_PROJECT_VERSION = /{print $2; exit}' "$PBX")
  if [[ -z "$NEW_VERSION" ]]; then
    IFS=. read -r MA MI PA <<<"$CUR"
    NEW_VERSION="$MA.${MI:-0}.$(( ${PA:-0} + 1 ))"
  fi
  NEW_BUILD=$((BUILD + 1))
  step "Phiên bản $CUR ($BUILD) → $NEW_VERSION ($NEW_BUILD)"
  sed -i '' -E \
    -e "s/MARKETING_VERSION = [^;]+;/MARKETING_VERSION = $NEW_VERSION;/" \
    -e "s/CURRENT_PROJECT_VERSION = [^;]+;/CURRENT_PROJECT_VERSION = $NEW_BUILD;/" "$PBX"
  git add "$PBX"
  git commit -q -m "Release v$NEW_VERSION" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
  git push -q origin main
fi

step "Build DMG và đăng GitHub Release"
scripts/release.sh --publish --allow-unnotarized

step "Cài vào /Applications (chỉ giữ bản mới nhất)"
scripts/install.sh

git fetch -q --tags origin
step "Xong"
