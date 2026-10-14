#!/usr/bin/env bash
# import.sh — Import APEXlang into APEX
#
# ⚠️⚠️⚠️  WARNING  ⚠️⚠️⚠️
# In APEX 26.1, import replaces the ENTIRE application.
# No rollback. No single-page import.
# Any uncommitted work in Git will be permanently lost.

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
echo " ⚠️  APEXlang IMPORT — Replaces the entire application"
echo "══════════════════════════════════════════════"
echo "  connection : [CONFIGURED]"
echo "  workspace  : $APEX_WORKSPACE"
echo "  app id     : $APEX_APP_ID"
echo "  app id (verified deployment target) : $VERIFIED_APP_ID"
echo "  source     : $APP_DIR"
echo

# Gate 1 — Clean Git tree
if git -C "$ROOT" rev-parse --git-dir > /dev/null 2>&1; then
  if ! git -C "$ROOT" diff --quiet || ! git -C "$ROOT" diff --cached --quiet; then
    echo "❌ Uncommitted changes exist."
    echo "   Importing without a commit means losing the ability to rollback."
    echo "   Run: git add -A && git commit -m '...'"
    exit 1
  fi
  echo "✅ Clean Git tree — latest commit: $(git -C "$ROOT" rev-parse --short HEAD)"
else
  echo "⚠️  This is not a Git repository. No safety net."
fi

# Gate 2 — Validation
echo
echo "▶ Running validation first..."
bash "$ROOT/scripts/validate.sh" "$APP_DIR" || { echo "❌ Validation failed. Import cancelled."; exit 1; }

# Gate 3 — Explicit human approval
echo
echo "══════════════════════════════════════════════"
echo " Application $APEX_APP_ID will be completely replaced."
echo " Type  IMPORT  to confirm, or anything else to cancel."
echo "══════════════════════════════════════════════"
read -r -p "> " confirm
if [ "$confirm" != "IMPORT" ]; then
  echo "Cancelled."
  exit 0
fi

sql -nolog <<SQL
connect $SQLCL_CONNECTION
-- Prevent requiring login after every import during development
exec apex_application_install.keep_sessions(true);
apex import -input "$APP_DIR"
exit
SQL

echo
echo "✅ Import complete."
echo "   Verify the application in the browser before continuing."
