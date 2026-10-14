#!/usr/bin/env bash
# export.sh — تصدير تطبيق APEX بصيغة APEXlang إلى apex/apexlang/
#
# هذا هو الأساس لقاعدة Export-First:
# لا يعدّل الـ AI إلا ملفات خرجت فعلياً من APEX.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh" || exit $?

OUT="$ROOT/apex/apexlang"
mkdir -p "$OUT"

echo "──────────────────────────────────────────────"
echo " APEXlang Export"
echo "  connection : [CONFIGURED]"
echo "  app id     : $APEX_APP_ID"
echo "  target     : $OUT"
echo "──────────────────────────────────────────────"

# تحذير إن كانت هناك تغييرات غير محفوظة — التصدير سيدهسها
if git -C "$ROOT" rev-parse --git-dir > /dev/null 2>&1; then
  if ! git -C "$ROOT" diff --quiet -- apex/apexlang 2>/dev/null; then
    echo "⚠️  توجد تغييرات غير مُودَعة في apex/apexlang/"
    echo "    التصدير سيستبدلها. أودِعها أولاً (git commit) أو تجاهلها."
    read -r -p "    المتابعة؟ [y/N] " ans
    [[ "$ans" == "y" || "$ans" == "Y" ]] || { echo "أُلغي."; exit 1; }
  fi
fi

sql -nolog <<SQL
connect $SQLCL_CONNECTION
apex export -applicationid $APEX_APP_ID -exptype apexlang -dir $OUT -overwrite-files
exit
SQL

echo
echo "✅ تم التصدير."
echo "   الخطوة التالية:  git add apex/apexlang && git commit -m 'export: baseline'"
echo "   ثم يمكن للـ BUILDER أن يعدّل هذه الملفات."
