#!/usr/bin/env bash
# push-to-github.sh — إنشاء مستودع GitHub ورفع المشروع إليه
#
# الاستخدام:
#   sh scripts/push-to-github.sh <github-username> [repo-name] [private|public]
#
# يتطلب أحد الاثنين:
#   أ) gh CLI مثبتاً ومسجَّل الدخول   →  ينشئ المستودع تلقائياً
#   ب) مستودع فارغ أنشأته يدوياً      →  يربطه ويرفع

set -euo pipefail

USER="${1:-}"
REPO="${2:-apex-ai-lab}"
VIS="${3:-private}"

if [ -z "$USER" ]; then
  echo "الاستخدام: sh scripts/push-to-github.sh <github-username> [repo-name] [private|public]"
  echo "مثال    : sh scripts/push-to-github.sh myname apex-ai-lab private"
  exit 1
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

echo "──────────────────────────────────────────────"
echo " رفع إلى GitHub"
echo "  المستخدم : $USER"
echo "  المستودع : $REPO"
echo "  الظهور   : $VIS"
echo "──────────────────────────────────────────────"

# ── فحص أمني قبل الرفع ─────────────────────────
echo
echo "▶ فحص أمني..."
if git ls-files | grep -iE 'env\.local|credential|\.pem$|\.key$|wallet|\.netrc'; then
  echo "❌ يوجد ملف حساس متتبَّع. أزله قبل الرفع:"
  echo "   git rm --cached <file>"
  exit 1
fi
echo "  ✅ لا ملفات حساسة"

# ── التأكد من وجود إيداعات ──────────────────────
if ! git rev-parse HEAD > /dev/null 2>&1; then
  echo "❌ لا توجد إيداعات. نفّذ: git add -A && git commit -m 'initial'"
  exit 1
fi

git branch -M main

# ── المسار أ: gh CLI ────────────────────────────
if command -v gh > /dev/null 2>&1 && gh auth status > /dev/null 2>&1; then
  echo
  echo "▶ استخدام gh CLI..."
  gh repo create "$USER/$REPO" \
    --"$VIS" \
    --source=. \
    --remote=origin \
    --description "Oracle APEX AI Engineering Lab — APEX 26.1 + APEXlang + multi-role AI pipeline" \
    --push
  echo
  echo "✅ تم. المستودع: https://github.com/$USER/$REPO"
  exit 0
fi

# ── المسار ب: يدوي ──────────────────────────────
echo
echo "⚠️  gh CLI غير متاح أو غير مسجَّل الدخول."
echo
echo "أنشئ المستودع يدوياً أولاً:"
echo "  1. افتح https://github.com/new"
echo "  2. الاسم: $REPO"
echo "  3. الظهور: $VIS"
echo "  4. ❗ لا تضف README ولا .gitignore ولا LICENSE (اتركه فارغاً تماماً)"
echo "  5. Create repository"
echo
read -r -p "هل أنشأتَ المستودع الفارغ؟ [y/N] " ans
[[ "$ans" == "y" || "$ans" == "Y" ]] || { echo "أُلغي."; exit 1; }

if git remote get-url origin > /dev/null 2>&1; then
  git remote set-url origin "https://github.com/$USER/$REPO.git"
else
  git remote add origin "https://github.com/$USER/$REPO.git"
fi

echo
echo "▶ الرفع..."
echo "  عند طلب كلمة المرور، استخدم Personal Access Token (لا كلمة مرور الحساب)."
echo "  أنشئ واحداً من: https://github.com/settings/tokens  (صلاحية: repo)"
echo

git push -u origin main

echo
echo "✅ تم. المستودع: https://github.com/$USER/$REPO"
