#!/usr/bin/env bash
# env.sh — إعدادات البيئة المشتركة لكل السكربتات
#
# انسخ هذا الملف إلى env.local.sh وعدّل القيم هناك.
# env.local.sh مُستثنى من Git (لا تودِع بيانات اتصالك).

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# ── القيم الافتراضية ─────────────────────────────
SQLCL_CONNECTION="${SQLCL_CONNECTION:-apexlab}"   # اسم اتصال محفوظ في SQLcl
APEX_WORKSPACE="${APEX_WORKSPACE:-APEXLAB}"
APEX_APP_ID="${APEX_APP_ID:-100}"
# ─────────────────────────────────────────────────

# تجاوز محلي إن وُجد
if [ -f "$ROOT/scripts/env.local.sh" ]; then
  # shellcheck disable=SC1091
  source "$ROOT/scripts/env.local.sh"
fi

export SQLCL_CONNECTION APEX_WORKSPACE APEX_APP_ID

# ── فحوص وقائية ──────────────────────────────────
if ! command -v sql > /dev/null 2>&1; then
  echo "❌ SQLcl (sql) غير موجود في PATH."
  echo "   المطلوب: SQLcl 26.1.2 (وليس 26.2)"
  exit 1
fi

# تحذير من متغيّر بيئي يكسر SQLcl
if [ -n "${JAVA_TOOL_OPTIONS:-}" ]; then
  echo "⚠️  JAVA_TOOL_OPTIONS مضبوط: $JAVA_TOOL_OPTIONS"
  echo "   هذا يُحقن في كل عملية Java وقد يكسر SQLcl. يُنصح بحذفه."
fi
