#!/usr/bin/env bash
# validate.sh — التحقق من ملفات APEXlang قبل الاستيراد
#
# البوابة الآلية للـ BUILDER. يعمل في أقل من ثانية،
# ويكشف أخطاء الصيغة والخصائص غير الصالحة والحقول الناقصة بأرقام أسطرها.
#
# شغّله قبل كل استيراد. بلا استثناء.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# At most one positional argument (optional application directory override).
if [ "$#" -gt 1 ]; then
  echo "ERROR [SCR-002]: validate.sh accepts at most one argument (application directory override)." >&2
  exit 1
fi

source "$ROOT/scripts/env.sh" || exit $?
source "$ROOT/scripts/resolve_app_dir.sh" || exit $?

# Resolve APEX application directory (SCR-002)
APP_DIR="$(resolve_apex_app_dir "$ROOT" "${1:-${APEX_APP_DIR:-}}")" || exit $?

# Identity safety gate (WP-02-R1 / SCR-002): the deployment target declared by
# the resolved directory must match the configured APEX_APP_ID. Aborts before
# any SQLcl invocation on mismatch or on missing/malformed identity metadata.
verify_apex_app_identity "$APP_DIR" || exit $?

if [ ! -d "$APP_DIR" ] || [ -z "$(ls -A "$APP_DIR" 2>/dev/null)" ]; then
  echo "❌ لا توجد ملفات APEXlang في $APP_DIR"
  echo "   شغّل scripts/export.sh أولاً."
  exit 1
fi

echo "──────────────────────────────────────────────"
echo " APEXlang Validate"
echo "  target : $APP_DIR"
echo "  app id (verified) : $VERIFIED_APP_ID"
echo "──────────────────────────────────────────────"

sql -nolog <<SQL
connect $SQLCL_CONNECTION
apex validate -input "$APP_DIR"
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
