#!/usr/bin/env bash
# release.sh — بوابة الإصدار. سكربت، ليس AI Agent.
#
# يفحص كل معايير الإصدار ويعطي GO / NO-GO.

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh" || exit $?

PASS=0
FAIL=0

check() {
  local label="$1"; shift
  if "$@" > /dev/null 2>&1; then
    echo "  ✅ $label"
    PASS=$((PASS+1))
  else
    echo "  ❌ $label"
    FAIL=$((FAIL+1))
  fi
}

echo "══════════════════════════════════════════════"
echo " RELEASE GATE"
echo "══════════════════════════════════════════════"
echo

echo "▸ Git"
check "شجرة العمل نظيفة"        git -C "$ROOT" diff --quiet
check "لا شيء في الـ staging"    git -C "$ROOT" diff --cached --quiet

echo
echo "▸ المخرجات"
check "متطلبات موجودة"           test -s "$ROOT/docs/02-requirements/functional.md"
check "معايير قبول موجودة"        test -s "$ROOT/docs/02-requirements/acceptance.md"
check "نموذج بيانات موجود"        test -s "$ROOT/docs/03-data-model/entities.md"
check "خريطة صفحات موجودة"        test -s "$ROOT/docs/04-architecture/page-map.md"
# استثناء القالب و .gitkeep — لا تُحتسب كمخرجات حقيقية
has_real_files() {
  find "$1" -type f -name "${2:-*}" \
    -not -name '.gitkeep' \
    -not -name 'ADR-000-template.md' \
    2>/dev/null | grep -q .
}

check "يوجد ADR حقيقي واحد على الأقل"  has_real_files "$ROOT/docs/05-decisions" 'ADR-*.md'
check "ملفات APEXlang موجودة"          has_real_files "$ROOT/apex/apexlang"
check "توجد اختبارات"                  has_real_files "$ROOT/tests/unit"

echo
echo "▸ لا توجد مسائل حرجة مفتوحة"
if grep -rlE '^\s*(Severity\s*:\s*)?(CRITICAL|HIGH)' "$ROOT/reviews" 2>/dev/null | grep -q .; then
  echo "  ❌ توجد findings بمستوى CRITICAL أو HIGH:"
  grep -rlE '^\s*(Severity\s*:\s*)?(CRITICAL|HIGH)' "$ROOT/reviews" 2>/dev/null | sed 's|^|     |'
  FAIL=$((FAIL+1))
else
  echo "  ✅ لا CRITICAL ولا HIGH مفتوحة"
  PASS=$((PASS+1))
fi

echo
echo "▸ حكم المراجعة"
LATEST_REVIEW=$(ls -t "$ROOT"/reviews/code/*.md 2>/dev/null | head -1 || true)
if [ -n "$LATEST_REVIEW" ] && head -20 "$LATEST_REVIEW" | grep -q "PASS"; then
  echo "  ✅ أحدث مراجعة كود = PASS"
  PASS=$((PASS+1))
else
  echo "  ❌ لا توجد مراجعة كود بحكم PASS"
  FAIL=$((FAIL+1))
fi

echo
echo "▸ التحقق من APEXlang"
if bash "$ROOT/scripts/validate.sh" > /dev/null 2>&1; then
  echo "  ✅ apex validate نجح"
  PASS=$((PASS+1))
else
  echo "  ❌ apex validate فشل"
  FAIL=$((FAIL+1))
fi

echo
echo "══════════════════════════════════════════════"
if [ $FAIL -eq 0 ]; then
  echo " 🟢 GO   —  $PASS/$((PASS+FAIL))"
  exit 0
else
  echo " 🔴 NO-GO  —  فشل $FAIL من $((PASS+FAIL))"
  exit 1
fi
