#!/usr/bin/env bash
# release.sh — Release gate. Script, not AI Agent.
#
# Checks all release criteria and returns GO / NO-GO.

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
check "Clean working tree"        git -C "$ROOT" diff --quiet
check "Nothing staged"            git -C "$ROOT" diff --cached --quiet

echo
echo "▸ Deliverables"
check "Requirements present"           test -s "$ROOT/docs/02-requirements/functional.md"
check "Acceptance criteria present"    test -s "$ROOT/docs/02-requirements/acceptance.md"
check "Data model present"             test -s "$ROOT/docs/03-data-model/entities.md"
check "Page map present"               test -s "$ROOT/docs/04-architecture/page-map.md"
# Exclude template and .gitkeep — not counted as real deliverables
has_real_files() {
  find "$1" -type f -name "${2:-*}" \
    -not -name '.gitkeep' \
    -not -name 'ADR-000-template.md' \
    2>/dev/null | grep -q .
}

check "At least one real ADR present"  has_real_files "$ROOT/docs/05-decisions" 'ADR-*.md'
check "APEXlang files present"         has_real_files "$ROOT/apex/apexlang"
check "Tests present"                  has_real_files "$ROOT/tests/unit"

echo
echo "▸ No open critical issues"
if grep -rlE '^\s*(Severity\s*:\s*)?(CRITICAL|HIGH)' "$ROOT/reviews" 2>/dev/null | grep -q .; then
  echo "  ❌ Open CRITICAL or HIGH findings found:"
  grep -rlE '^\s*(Severity\s*:\s*)?(CRITICAL|HIGH)' "$ROOT/reviews" 2>/dev/null | sed 's|^|     |'
  FAIL=$((FAIL+1))
else
  echo "  ✅ No open CRITICAL or HIGH findings"
  PASS=$((PASS+1))
fi

echo
echo "▸ Review verdict"
LATEST_REVIEW=$(ls -t "$ROOT"/reviews/code/*.md 2>/dev/null | head -1 || true)
if [ -n "$LATEST_REVIEW" ] && head -20 "$LATEST_REVIEW" | grep -q "PASS"; then
  echo "  ✅ Latest code review = PASS"
  PASS=$((PASS+1))
else
  echo "  ❌ No code review with verdict PASS found"
  FAIL=$((FAIL+1))
fi

echo
echo "▸ APEXlang verification"
if bash "$ROOT/scripts/validate.sh" > /dev/null 2>&1; then
  echo "  ✅ apex validate succeeded"
  PASS=$((PASS+1))
else
  echo "  ❌ apex validate failed"
  FAIL=$((FAIL+1))
fi

echo
echo "══════════════════════════════════════════════"
if [ $FAIL -eq 0 ]; then
  echo " 🟢 GO   —  $PASS/$((PASS+FAIL))"
  exit 0
else
  echo " 🔴 NO-GO  —  Failed $FAIL of $((PASS+FAIL))"
  exit 1
fi
