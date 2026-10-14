#!/usr/bin/env bash
# export.sh — Export APEX application in APEXlang format to apex/apexlang/
#
# This is the foundation for the Export-First rule:
# The AI only modifies files that were actually exported from APEX.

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

# Warning if uncommitted changes exist — export will overwrite them
if git -C "$ROOT" rev-parse --git-dir > /dev/null 2>&1; then
  if ! git -C "$ROOT" diff --quiet -- apex/apexlang 2>/dev/null; then
    echo "⚠️  Uncommitted changes exist in apex/apexlang/"
    echo "    Export will overwrite them. Commit first (git commit) or discard them."
    read -r -p "    Continue? [y/N] " ans
    [[ "$ans" == "y" || "$ans" == "Y" ]] || { echo "Cancelled."; exit 1; }
  fi
fi

sql -nolog <<SQL
connect $SQLCL_CONNECTION
apex export -applicationid $APEX_APP_ID -exptype apexlang -dir $OUT -overwrite-files
exit
SQL

echo
echo "✅ Export complete."
echo "   Next step:  git add apex/apexlang && git commit -m 'export: baseline'"
echo "   Then the BUILDER can modify these files."
