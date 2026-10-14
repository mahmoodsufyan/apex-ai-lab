#!/usr/bin/env bash
# import.sh — استيراد APEXlang إلى APEX
#
# ⚠️⚠️⚠️  تحذير  ⚠️⚠️⚠️
# في APEX 26.1 الاستيراد يستبدل التطبيق **بالكامل**.
# لا يوجد rollback. لا يوجد استيراد صفحة مفردة.
# أي عمل غير مُودَع في Git سيضيع نهائياً.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# At most one positional argument (optional application directory override).
if [ "$#" -gt 1 ]; then
  echo "ERROR [SCR-002]: import.sh accepts at most one argument (application directory override)." >&2
  exit 1
fi

source "$ROOT/scripts/env.sh" || exit $?
source "$ROOT/scripts/resolve_app_dir.sh" || exit $?

# Resolve APEX application directory (SCR-002)
APP_DIR="$(resolve_apex_app_dir "$ROOT" "${1:-${APEX_APP_DIR:-}}")" || exit $?

# Identity safety gate (WP-02-R1 / SCR-002): the deployment target declared by
# the resolved directory must match the configured APEX_APP_ID. Aborts before
# any confirmation prompt or SQLcl invocation on mismatch or on
# missing/malformed identity metadata.
verify_apex_app_identity "$APP_DIR" || exit $?

echo "══════════════════════════════════════════════"
echo " ⚠️  APEXlang IMPORT — يستبدل التطبيق بالكامل"
echo "══════════════════════════════════════════════"
echo "  connection : [CONFIGURED]"
echo "  workspace  : $APEX_WORKSPACE"
echo "  app id     : $APEX_APP_ID"
echo "  app id (verified deployment target) : $VERIFIED_APP_ID"
echo "  source     : $APP_DIR"
echo

# بوابة 1 — Git نظيف
if git -C "$ROOT" rev-parse --git-dir > /dev/null 2>&1; then
  if ! git -C "$ROOT" diff --quiet || ! git -C "$ROOT" diff --cached --quiet; then
    echo "❌ توجد تغييرات غير مُودَعة."
    echo "   الاستيراد بلا commit يعني فقدان القدرة على الرجوع."
    echo "   نفّذ: git add -A && git commit -m '...'"
    exit 1
  fi
  echo "✅ Git نظيف — آخر commit: $(git -C "$ROOT" rev-parse --short HEAD)"
else
  echo "⚠️  هذا ليس مستودع Git. لا توجد شبكة أمان."
fi

# بوابة 2 — التحقق
echo
echo "▶ تشغيل التحقق أولاً..."
bash "$ROOT/scripts/validate.sh" "$APP_DIR" || { echo "❌ التحقق فشل. أُلغي الاستيراد."; exit 1; }

# بوابة 3 — موافقة بشرية صريحة
echo
echo "══════════════════════════════════════════════"
echo " سيُستبدل التطبيق $APEX_APP_ID بالكامل."
echo " اكتب  IMPORT  للتأكيد، أو أي شيء آخر للإلغاء."
echo "══════════════════════════════════════════════"
read -r -p "> " confirm
if [ "$confirm" != "IMPORT" ]; then
  echo "أُلغي."
  exit 0
fi

sql -nolog <<SQL
connect $SQLCL_CONNECTION
-- تجنّب طلب تسجيل الدخول بعد كل استيراد أثناء التطوير
exec apex_application_install.keep_sessions(true);
apex import -input "$APP_DIR"
exit
SQL

echo
echo "✅ تم الاستيراد."
echo "   تحقق من التطبيق في المتصفح قبل المتابعة."
