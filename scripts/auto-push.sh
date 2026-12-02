#!/usr/bin/env bash
# Tự động lưu và đẩy thay đổi lên GitHub.
#   - Còn file chưa commit → commit tất cả (theo .gitignore) với tin nhắn liệt kê file đổi.
#   - Còn commit chưa đẩy  → git push.
# Được gọi bởi hook Stop của Claude Code (.claude/settings.json) sau mỗi lượt làm việc;
# chạy tay cũng được: scripts/auto-push.sh ["tin nhắn commit"]
set -uo pipefail
cd "$(dirname "$0")/.." || exit 0

export VIEPREVIEW_NO_AUTOPUSH=1   # để hook post-commit không đẩy chồng lên
git symbolic-ref -q HEAD >/dev/null || exit 0          # đang detached HEAD → bỏ qua
[[ -e .git/MERGE_HEAD || -d .git/rebase-merge || -d .git/rebase-apply ]] && exit 0

if [[ -n "$(git status --porcelain)" ]]; then
  git add -A
  if [[ $# -gt 0 ]]; then
    MSG="$*"
  else
    FILES=$(git diff --cached --name-only | head -5 | xargs -n1 basename | paste -sd, - | sed 's/,/, /g')
    COUNT=$(git diff --cached --name-only | wc -l | tr -d ' ')
    MSG="Tự động lưu: $FILES"
    (( COUNT > 5 )) && MSG+=" (+$((COUNT - 5)) file)"
  fi
  git commit -q -m "$MSG" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>" || exit 0
fi

BRANCH=$(git symbolic-ref --short HEAD)
if git rev-parse -q --verify "@{u}" >/dev/null; then
  [[ -n "$(git rev-list '@{u}..HEAD')" ]] || exit 0
  git push -q origin "$BRANCH" 2>&1 || echo "auto-push: git push thất bại" >&2
else
  git push -q -u origin "$BRANCH" 2>&1 || echo "auto-push: git push thất bại" >&2
fi
exit 0
