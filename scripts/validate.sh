#!/usr/bin/env bash
# validate.sh — التحقق من ملفات APEXlang قبل الاستيراد
#
# البوابة الآلية للـ BUILDER. يعمل في أقل من ثانية،
# ويكشف أخطاء الصيغة والخصائص غير الصالحة والحقول الناقصة بأرقام أسطرها.
#
# شغّله قبل كل استيراد. بلا استثناء.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh"

APP_DIR="$ROOT/apex/apexlang"

if [ ! -d "$APP_DIR" ] || [ -z "$(ls -A "$APP_DIR" 2>/dev/null)" ]; then
  echo "❌ لا توجد ملفات APEXlang في $APP_DIR"
  echo "   شغّل scripts/export.sh أولاً."
  exit 1
fi

echo "──────────────────────────────────────────────"
echo " APEXlang Validate"
echo "  target : $APP_DIR"
echo "──────────────────────────────────────────────"

sql -nolog <<SQL
connect $SQLCL_CONNECTION
apex validate -input $APP_DIR
exit
SQL

rc=$?
echo
if [ $rc -eq 0 ]; then
  echo "✅ التحقق نجح."
  echo "   الخطوة التالية: git commit ثم (بموافقة صريحة) scripts/import.sh"
else
  echo "❌ التحقق فشل. لا تستورد."
  exit $rc
fi
