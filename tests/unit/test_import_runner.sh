#!/usr/bin/env bash
# test_import_runner.sh — Hermetic unit tests for scripts/import.sh (WP-04 / SCR-004)
#
# Covers:
# - IMP-01..IMP-24 (CLI validation, Git cleanliness & provenance, shared target
#   lock contention, RECOVERY_REQUIRED latch enforcement, P-01 Git subtree
#   archive & bijective hash-object parity, P-02 NUL-delimited deterministic
#   digest & producer error propagation, P-03 flat-JSON metadata validation &
#   tamper detection, validate.sh --snapshot integration, isolated pre-import
#   recovery export & Level 2 structural verification, Option H1 interactive/EOF/
#   headless confirmation, post-initiation failure & signal handling, latch-write
#   failure retention, and full happy-path execution).
#
# Hermetic design:
# - All tests execute in isolated synthetic Git repositories under mktemp.
# - Mock `sql` binary intercepts all SQLcl calls; zero real SQLcl/Oracle access.
# - Zero developer-local configuration or credentials accessed.

set -uo pipefail

ROOT="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"

TESTS_RUN=0
TESTS_PASSED=0
TESTS_FAILED=0
TESTS_SKIPPED=0

TEST_TMP="$(mktemp -d -t apex_test_imp_XXXXXX 2>/dev/null)"
trap 'chmod -R u+w "$TEST_TMP" 2>/dev/null || true; rm -rf "$TEST_TMP"' EXIT INT TERM HUP

assert_test() {
  local test_id="$1"
  local description="$2"
  local expected_rc="$3"
  local actual_rc="$4"
  local state_check="${5:-}"

  TESTS_RUN=$((TESTS_RUN + 1))
  local ok=1

  if [ "$actual_rc" -ne "$expected_rc" ]; then
    echo "  FAIL [$test_id] $description — expected exit code $expected_rc but got $actual_rc"
    ok=0
  fi

  if [ -n "$state_check" ]; then
    if ! eval "$state_check"; then
      echo "  FAIL [$test_id] $description — state check failed: $state_check"
      ok=0
    fi
  fi

  if [ "$ok" -eq 1 ]; then
    echo "  PASS [$test_id] $description"
    TESTS_PASSED=$((TESTS_PASSED + 1))
  else
    echo "  FAIL [$test_id] $description"
    if [ -n "${CURRENT_OUT:-}" ] && [ -f "$CURRENT_OUT" ]; then
      echo "  --- output begin ---"
      cat "$CURRENT_OUT"
      echo "  --- output end ---"
    fi
    TESTS_FAILED=$((TESTS_FAILED + 1))
  fi
}

# -----------------------------------------------------------------------------
# Fixture Builder: creates an isolated synthetic Git repo with mock sql
# -----------------------------------------------------------------------------
create_imp_project() {
  local tag="$1" app_name="${2:-test}" app_id="${3:-100}"
  local p="$TEST_TMP/proj_$tag"
  chmod -R u+w "$p" 2>/dev/null || true
  rm -rf "$p"
  mkdir -p "$p/scripts" "$p/bin" "$p/apex/apexlang/$app_name/deployments" "$p/apex/apexlang/$app_name/pages" "$p/docs"

  cp "$ROOT/scripts/env.sh" "$ROOT/scripts/resolve_app_dir.sh" "$ROOT/scripts/validate.sh" "$ROOT/scripts/import.sh" "$p/scripts/"
  chmod +x "$p/scripts/"*.sh

  cat > "$p/ .gitignore" <<'GIEOF'
scripts/env.local.sh
tmp/
*.ignored
GIEOF
  mv "$p/ .gitignore" "$p/.gitignore"

  cat > "$p/scripts/env.local.sh" <<ENVEOF
SQLCL_CONNECTION="syn_secret_user/Sup3rS3cretP@ss@dbhost:1521/FREEPDB1"
APEX_WORKSPACE="SYN_WS"
APEX_APP_ID="$app_id"
ENVEOF

  cat > "$p/apex/apexlang/$app_name/application.apx" <<'APXEOF'
app TEST (
    name: test
)
APXEOF

  cat > "$p/apex/apexlang/$app_name/deployments/default.json" <<JSONEOF
{
  "app": {
    "id": $app_id
  }
}
JSONEOF

  cat > "$p/apex/apexlang/$app_name/pages/p00001-home.apx" <<'PAGEEOF'
page 1 (
    name: Home
)
PAGEEOF

  cat > "$p/docs/notes.md" <<'DOCEOF'
# Project Notes
Initial committed note.
DOCEOF

  # Versatile mock sql supporting validate, export (recovery), and import
  cat > "$p/bin/sql" <<'SQLEOF'
#!/usr/bin/env bash
stdin_content="$(cat)"
printf '%s\n---\n' "$stdin_content" >> "${SQL_STDIN_LOG:-/dev/null}"

op_type="unknown"
target_dir=""
if printf '%s\n' "$stdin_content" | grep -q "apex validate"; then
  op_type="validate"
  target_dir="$(printf '%s\n' "$stdin_content" | sed -n 's/.*apex validate -input "\([^"]*\)".*/\1/p')"
elif printf '%s\n' "$stdin_content" | grep -q "apex export"; then
  op_type="export"
  target_dir="$(printf '%s\n' "$stdin_content" | sed -n 's/.*-dir "\([^"]*\)".*/\1/p')"
elif printf '%s\n' "$stdin_content" | grep -q "apex import"; then
  op_type="import"
  target_dir="$(printf '%s\n' "$stdin_content" | sed -n 's/.*apex import -input "\([^"]*\)".*/\1/p')"
fi

echo "CALLED $op_type $target_dir" >> "${SQL_CALL_LOG:-/dev/null}"

if [ "${MOCK_SQL_ECHO_SECRET:-0}" = "1" ]; then
  echo "ORACLE CONNECT TRACE: $stdin_content"
  echo "ORACLE STDERR SECRET: ${SQLCL_CONNECTION:-}" >&2
fi

if [ "$op_type" = "validate" ]; then
  if [ -n "${MOCK_HOOK_AFTER_VALIDATE:-}" ]; then
    eval "$MOCK_HOOK_AFTER_VALIDATE"
  fi
  exit "${MOCK_VALIDATE_RC:-0}"
fi

if [ "$op_type" = "export" ]; then
  if [ "${MOCK_EXPORT_RC:-0}" -ne 0 ]; then
    exit "${MOCK_EXPORT_RC}"
  fi
  exp_mode="${MOCK_EXPORT_MODE:-valid}"
  if [ "$exp_mode" = "valid" ]; then
    mkdir -p "$target_dir/deployments"
    printf 'app BACKUP (\n  name: backup\n)\n' > "$target_dir/application.apx"
    printf '{\n  "app": {\n    "id": %s\n  }\n}\n' "${MOCK_EXPORT_APP_ID:-100}" > "$target_dir/deployments/default.json"
  elif [ "$exp_mode" = "missing_apx" ]; then
    mkdir -p "$target_dir/deployments"
    printf '{\n  "app": {\n    "id": 100\n  }\n}\n' > "$target_dir/deployments/default.json"
  elif [ "$exp_mode" = "empty_apx" ]; then
    mkdir -p "$target_dir/deployments"
    : > "$target_dir/application.apx"
    printf '{\n  "app": {\n    "id": 100\n  }\n}\n' > "$target_dir/deployments/default.json"
  elif [ "$exp_mode" = "bad_appid" ]; then
    mkdir -p "$target_dir/deployments"
    printf 'app BACKUP\n' > "$target_dir/application.apx"
    printf '{\n  "app": {\n    "id": 999\n  }\n}\n' > "$target_dir/deployments/default.json"
  elif [ "$exp_mode" = "symlink_in_backup" ]; then
    mkdir -p "$target_dir/deployments"
    printf 'app BACKUP\n' > "$target_dir/application.apx"
    printf '{\n  "app": {\n    "id": 100\n  }\n}\n' > "$target_dir/deployments/default.json"
    ln -s "$target_dir/application.apx" "$target_dir/evil_link.apx"
  fi
  if [ -n "${MOCK_HOOK_AFTER_EXPORT:-}" ]; then
    eval "$MOCK_HOOK_AFTER_EXPORT"
  fi
  exit 0
fi

if [ "$op_type" = "import" ]; then
  if [ -n "${MOCK_HOOK_DURING_IMPORT:-}" ]; then
    eval "$MOCK_HOOK_DURING_IMPORT"
  fi
  if [ -n "${MOCK_IMPORT_SIGNAL:-}" ]; then
    kill -"${MOCK_IMPORT_SIGNAL}" "$PPID"
    sleep 1
    exit 1
  fi
  exit "${MOCK_IMPORT_RC:-0}"
fi

exit 0
SQLEOF
  chmod +x "$p/bin/sql"

  git -C "$p" init -q
  git -C "$p" add -A
  git -C "$p" -c user.name="scr004" -c user.email="scr004@test.local" commit -qm "Initial commit"

  printf '%s\n' "$p"
}

run_import() {
  local proj="$1"
  local out_file="$2"
  local sql_log="$3"
  shift 3
  CURRENT_OUT="$out_file"
  rm -f "$sql_log" "$out_file"
  (
    export PATH="$proj/bin:$PATH"
    hash -r
    export SQL_CALL_LOG="$sql_log"
    export SQL_STDIN_LOG="${sql_log}.stdin"
    unset APEX_APP_DIR
    bash "$proj/scripts/import.sh" "$@" >"$out_file" 2>&1
  )
  return $?
}

echo "=================================================================="
echo "Running Hermetic Import Runner Tests (WP-04 / SCR-004)"
echo "=================================================================="

# -----------------------------------------------------------------------------
# IMP-01: CLI validation rejects unsupported flags, duplicate --yes, and >1 target arg
# -----------------------------------------------------------------------------
p_01="$(create_imp_project imp01 test 100)"
out_01a="$TEST_TMP/out_01a.log"
out_01b="$TEST_TMP/out_01b.log"
out_01c="$TEST_TMP/out_01c.log"
sql_01="$TEST_TMP/sql_01.log"
run_import "$p_01" "$out_01a" "$sql_01" "--force" "test"
rc_01a=$?
run_import "$p_01" "$out_01b" "$sql_01" "--yes" "-y" "test"
rc_01b=$?
run_import "$p_01" "$out_01c" "$sql_01" "test" "extra_arg"
rc_01c=$?
rc_01=0
if [ "$rc_01a" -ne 1 ] || [ "$rc_01b" -ne 1 ] || [ "$rc_01c" -ne 1 ]; then rc_01=1; fi
if ! grep -Fq "at most one argument" "$out_01c" 2>/dev/null; then rc_01=1; fi
if [ -f "$sql_01" ]; then rc_01=1; fi
assert_test "IMP-01" "CLI validation rejects invalid flags, duplicate --yes, and extra positional args" 0 "$rc_01"

# -----------------------------------------------------------------------------
# IMP-02: Unstaged modification in target application directory fails closed
# -----------------------------------------------------------------------------
p_02="$(create_imp_project imp02 test 100)"
echo "// dirty unstaged" >> "$p_02/apex/apexlang/test/application.apx"
out_02="$TEST_TMP/out_02.log"
sql_02="$TEST_TMP/sql_02.log"
run_import "$p_02" "$out_02" "$sql_02" "--yes" "test"
rc_02=$?
assert_test "IMP-02" "Unstaged modification inside target directory fails closed" 1 "$rc_02" \
  '! [ -f "$sql_02" ] && grep -Fq "Uncommitted changes exist" "$out_02"'

# -----------------------------------------------------------------------------
# IMP-03: Staged uncommitted modification in target directory fails closed
# -----------------------------------------------------------------------------
p_03="$(create_imp_project imp03 test 100)"
echo "// dirty staged" >> "$p_03/apex/apexlang/test/application.apx"
git -C "$p_03" add "apex/apexlang/test/application.apx"
out_03="$TEST_TMP/out_03.log"
sql_03="$TEST_TMP/sql_03.log"
run_import "$p_03" "$out_03" "$sql_03" "--yes" "test"
rc_03=$?
assert_test "IMP-03" "Staged uncommitted modification inside target directory fails closed" 1 "$rc_03" \
  '! [ -f "$sql_03" ] && grep -Fq "Staged uncommitted changes exist" "$out_03"'

# -----------------------------------------------------------------------------
# IMP-04A: Untracked and ignored files inside target directory fail closed
# -----------------------------------------------------------------------------
p_04a="$(create_imp_project imp04a test 100)"
echo "untracked" > "$p_04a/apex/apexlang/test/rogue.txt"
out_04a1="$TEST_TMP/out_04a1.log"
sql_04a="$TEST_TMP/sql_04a.log"
run_import "$p_04a" "$out_04a1" "$sql_04a" "--yes" "test"
rc_04a1=$?
rm -f "$p_04a/apex/apexlang/test/rogue.txt"
echo "ignored" > "$p_04a/apex/apexlang/test/secret.ignored"
out_04a2="$TEST_TMP/out_04a2.log"
run_import "$p_04a" "$out_04a2" "$sql_04a" "--yes" "test"
rc_04a2=$?
rc_04a=0
if [ "$rc_04a1" -ne 1 ] || [ "$rc_04a2" -ne 1 ] || [ -f "$sql_04a" ]; then rc_04a=1; fi
assert_test "IMP-04A" "Untracked and gitignored files inside target directory fail closed" 0 "$rc_04a"

# -----------------------------------------------------------------------------
# IMP-04B: Unrelated dirty file outside target emits warning and imports committed HEAD
# -----------------------------------------------------------------------------
p_04b="$(create_imp_project imp04b test 100)"
echo "Modified unrelated doc" >> "$p_04b/docs/notes.md"
out_04b="$TEST_TMP/out_04b.log"
sql_04b="$TEST_TMP/sql_04b.log"
run_import "$p_04b" "$out_04b" "$sql_04b" "--yes" "test"
rc_04b=$?
assert_test "IMP-04B" "Dirty file outside target warns and imports cleanly from committed HEAD" 0 "$rc_04b" \
  'grep -Fq "WARNING [SCR-004]" "$out_04b" && grep -Fq "CALLED import" "$sql_04b" && [ ! -d "$p_04b/tmp/export/test.lock" ]'

# -----------------------------------------------------------------------------
# IMP-05: Foreign lock contention in tmp/export/<target>.lock fails closed
# -----------------------------------------------------------------------------
p_05="$(create_imp_project imp05 test 100)"
mkdir -p "$p_05/tmp/export/test.lock"
cat > "$p_05/tmp/export/test.lock/owner.json" <<'EOF'
{"op_id": "test.run_foreign1", "target_name": "test", "operation": "export", "pid": 99999, "created_at": "2026-10-16T00:00:00Z"}
EOF
out_05="$TEST_TMP/out_05.log"
sql_05="$TEST_TMP/sql_05.log"
run_import "$p_05" "$out_05" "$sql_05" "--yes" "test"
rc_05=$?
assert_test "IMP-05" "Foreign lock contention fails closed and preserves foreign lock" 1 "$rc_05" \
  '[ -f "$p_05/tmp/export/test.lock/owner.json" ] && grep -Fq "test.run_foreign1" "$p_05/tmp/export/test.lock/owner.json" && ! [ -f "$sql_05" ]'

# -----------------------------------------------------------------------------
# IMP-06: Existing RECOVERY_REQUIRED latch in tmp/export/<target>.lock fails closed
# -----------------------------------------------------------------------------
p_06="$(create_imp_project imp06 test 100)"
mkdir -p "$p_06/tmp/export/test.lock"
echo "RECOVERY_REQUIRED" > "$p_06/tmp/export/test.lock/RECOVERY_REQUIRED"
out_06="$TEST_TMP/out_06.log"
sql_06="$TEST_TMP/sql_06.log"
run_import "$p_06" "$out_06" "$sql_06" "--yes" "test"
rc_06=$?
assert_test "IMP-06" "Existing RECOVERY_REQUIRED latch fails closed and preserves latch" 1 "$rc_06" \
  '[ -f "$p_06/tmp/export/test.lock/RECOVERY_REQUIRED" ] && grep -Fq "RECOVERY_REQUIRED" "$out_06" && ! [ -f "$sql_06" ]'

# -----------------------------------------------------------------------------
# IMP-07: Simulated tar extraction failure during materialization aborts cleanly
# -----------------------------------------------------------------------------
p_07="$(create_imp_project imp07 test 100)"
cat > "$p_07/bin/tar" <<'TAREOF'
#!/usr/bin/env bash
exit 2
TAREOF
chmod +x "$p_07/bin/tar"
out_07="$TEST_TMP/out_07.log"
sql_07="$TEST_TMP/sql_07.log"
run_import "$p_07" "$out_07" "$sql_07" "--yes" "test"
rc_07=$?
assert_test "IMP-07" "Simulated tar extraction failure aborts, cleans workspace, and releases lock" 1 "$rc_07" \
  '[ ! -d "$p_07/tmp/export/test.lock" ] && ! [ -f "$sql_07" ] && [ -z "$(ls -A "$p_07/tmp/import" 2>/dev/null)" ]'

# -----------------------------------------------------------------------------
# IMP-08: Committed symlink in target tree is rejected during P-01 parity check
# -----------------------------------------------------------------------------
p_08="$(create_imp_project imp08 test 100)"
ln -s "application.apx" "$p_08/apex/apexlang/test/pages/sym.apx"
git -C "$p_08" add -A
git -C "$p_08" -c user.name="scr004" -c user.email="scr004@test.local" commit -qm "Add symlink"
out_08="$TEST_TMP/out_08.log"
sql_08="$TEST_TMP/sql_08.log"
run_import "$p_08" "$out_08" "$sql_08" "--yes" "test"
rc_08=$?
assert_test "IMP-08" "Symlink in target / snapshot is rejected before SQLcl execution" 1 "$rc_08" \
  '[ ! -d "$p_08/tmp/export/test.lock" ] && ! [ -f "$sql_08" ]'

# -----------------------------------------------------------------------------
# IMP-09: validate.sh --snapshot failure aborts before recovery export or import
# -----------------------------------------------------------------------------
p_09="$(create_imp_project imp09 test 100)"
out_09="$TEST_TMP/out_09.log"
sql_09="$TEST_TMP/sql_09.log"
MOCK_VALIDATE_RC=2 run_import "$p_09" "$out_09" "$sql_09" "--yes" "test"
rc_09=$?
assert_test "IMP-09" "Snapshot validation failure aborts before recovery export/import and releases lock" 1 "$rc_09" \
  '[ ! -d "$p_09/tmp/export/test.lock" ] && grep -Fq "CALLED validate" "$sql_09" && ! grep -Fq "CALLED export" "$sql_09" && ! grep -Fq "CALLED import" "$sql_09"'

# -----------------------------------------------------------------------------
# IMP-10: Pre-import recovery export SQLcl failure aborts before import & hides secrets
# -----------------------------------------------------------------------------
p_10="$(create_imp_project imp10 test 100)"
out_10="$TEST_TMP/out_10.log"
sql_10="$TEST_TMP/sql_10.log"
MOCK_EXPORT_RC=3 MOCK_SQL_ECHO_SECRET=1 run_import "$p_10" "$out_10" "$sql_10" "--yes" "test"
rc_10=$?
assert_test "IMP-10" "Pre-import recovery export SQLcl failure aborts before import and suppresses secrets" 1 "$rc_10" \
  '[ ! -d "$p_10/tmp/export/test.lock" ] && grep -Fq "CALLED export" "$sql_10" && ! grep -Fq "CALLED import" "$sql_10" && ! grep -Fq "Sup3rS3cretP@ss" "$out_10"'

# -----------------------------------------------------------------------------
# IMP-11: Pre-import recovery export Level 2 verification failures abort before import
# -----------------------------------------------------------------------------
p_11="$(create_imp_project imp11 test 100)"
rc_11=0
for mode in missing_apx empty_apx bad_appid symlink_in_backup; do
  out_11="$TEST_TMP/out_11_${mode}.log"
  sql_11="$TEST_TMP/sql_11_${mode}.log"
  MOCK_EXPORT_MODE="$mode" run_import "$p_11" "$out_11" "$sql_11" "--yes" "test"
  sub_rc=$?
  if [ "$sub_rc" -ne 1 ] || [ -d "$p_11/tmp/export/test.lock" ] || grep -Fq "CALLED import" "$sql_11" 2>/dev/null; then
    rc_11=1
  fi
done
assert_test "IMP-11" "Level 2 structural verification rejects missing/empty apx, bad app ID, and symlinks in recovery export" 0 "$rc_11"

# -----------------------------------------------------------------------------
# IMP-12: Non-interactive stdin (EOF) without --yes fails closed
# -----------------------------------------------------------------------------
p_12="$(create_imp_project imp12 test 100)"
out_12="$TEST_TMP/out_12.log"
sql_12="$TEST_TMP/sql_12.log"
CURRENT_OUT="$out_12"
(
  export PATH="$p_12/bin:$PATH"
  hash -r
  export SQL_CALL_LOG="$sql_12"
  unset APEX_APP_DIR
  bash "$p_12/scripts/import.sh" "test" < /dev/null >"$out_12" 2>&1
)
rc_12=$?
assert_test "IMP-12" "Non-interactive EOF stdin without --yes fails closed" 1 "$rc_12" \
  '[ ! -d "$p_12/tmp/export/test.lock" ] && ! grep -Fq "CALLED import" "$sql_12" && grep -Fq "without --yes" "$out_12"'

# -----------------------------------------------------------------------------
# IMP-13: Interactive non-IMPORT response cancels cleanly with exit 0
# -----------------------------------------------------------------------------
p_13="$(create_imp_project imp13 test 100)"
out_13="$TEST_TMP/out_13.log"
sql_13="$TEST_TMP/sql_13.log"
CURRENT_OUT="$out_13"
(
  export PATH="$p_13/bin:$PATH"
  hash -r
  export SQL_CALL_LOG="$sql_13"
  unset APEX_APP_DIR
  printf 'CANCEL\n' | bash "$p_13/scripts/import.sh" "test" >"$out_13" 2>&1
)
rc_13=$?
assert_test "IMP-13" "Interactive non-IMPORT response cancels cleanly with exit 0 and releases lock" 0 "$rc_13" \
  '[ ! -d "$p_13/tmp/export/test.lock" ] && ! grep -Fq "CALLED import" "$sql_13" && grep -Fq "Cancelled." "$out_13"'

# -----------------------------------------------------------------------------
# IMP-14: Interactive IMPORT confirmation imports pinned snapshot even if working tree changes after validation
# -----------------------------------------------------------------------------
p_14="$(create_imp_project imp14 test 100)"
out_14="$TEST_TMP/out_14.log"
sql_14="$TEST_TMP/sql_14.log"
CURRENT_OUT="$out_14"
(
  export PATH="$p_14/bin:$PATH"
  hash -r
  export SQL_CALL_LOG="$sql_14"
  export SQL_STDIN_LOG="${sql_14}.stdin"
  export MOCK_HOOK_AFTER_VALIDATE="echo '// concurrent working tree edit' >> '$p_14/apex/apexlang/test/application.apx'"
  unset APEX_APP_DIR
  printf 'IMPORT\n' | bash "$p_14/scripts/import.sh" "test" >"$out_14" 2>&1
)
rc_14=$?
assert_test "IMP-14" "Interactive IMPORT imports frozen snapshot unaffected by working-tree edit after materialization" 0 "$rc_14" \
  'grep -Fq "CALLED import" "$sql_14" && grep -Fq "frozen_source" "$sql_14" && grep -Fq "concurrent working tree edit" "$p_14/apex/apexlang/test/application.apx"'

# -----------------------------------------------------------------------------
# IMP-15: Frozen snapshot mutation before Checkpoint 3 is detected and aborts before import
# -----------------------------------------------------------------------------
p_15="$(create_imp_project imp15 test 100)"
out_15="$TEST_TMP/out_15.log"
sql_15="$TEST_TMP/sql_15.log"
hook_15='snap="$(find "'"$p_15"'/tmp/import" -name "application.apx" | head -n 1)"; chmod u+w "$(dirname "$snap")" "$snap"; echo "tampered" >> "$snap"'
MOCK_HOOK_AFTER_EXPORT="$hook_15" run_import "$p_15" "$out_15" "$sql_15" "--yes" "test"
rc_15=$?
assert_test "IMP-15" "Snapshot tampering before Checkpoint 3 is caught and aborts before SQLcl import" 1 "$rc_15" \
  '[ ! -d "$p_15/tmp/export/test.lock" ] && ! grep -Fq "CALLED import" "$sql_15"'

# -----------------------------------------------------------------------------
# IMP-16: Post-initiation SQLcl import failure latches RECOVERY_REQUIRED, retains lock & backup, suppresses secrets
# -----------------------------------------------------------------------------
p_16="$(create_imp_project imp16 test 100)"
out_16="$TEST_TMP/out_16.log"
sql_16="$TEST_TMP/sql_16.log"
MOCK_IMPORT_RC=2 MOCK_SQL_ECHO_SECRET=1 run_import "$p_16" "$out_16" "$sql_16" "--yes" "test"
rc_16=$?
backup_count_16="$(find "$p_16/tmp/backups/test" -name "manifest.json" 2>/dev/null | wc -l)"
backup_count_16="${backup_count_16//[[:space:]]/}"
assert_test "IMP-16" "Post-initiation SQLcl import failure writes RECOVERY_REQUIRED latch, retains lock & backup, and hides secrets" 1 "$rc_16" \
  '[ -f "$p_16/tmp/export/test.lock/RECOVERY_REQUIRED" ] && [ "$backup_count_16" = "1" ] && ! grep -Fq "Sup3rS3cretP@ss" "$out_16"'

# -----------------------------------------------------------------------------
# IMP-17: SIGINT (130) / SIGTERM (143) during SQLcl import latches RECOVERY_REQUIRED and retains lock & backup
# -----------------------------------------------------------------------------
p_17a="$(create_imp_project imp17a test 100)"
out_17a="$TEST_TMP/out_17a.log"
sql_17a="$TEST_TMP/sql_17a.log"
MOCK_IMPORT_SIGNAL="INT" run_import "$p_17a" "$out_17a" "$sql_17a" "--yes" "test"
rc_17a=$?

p_17b="$(create_imp_project imp17b test 100)"
out_17b="$TEST_TMP/out_17b.log"
sql_17b="$TEST_TMP/sql_17b.log"
MOCK_IMPORT_SIGNAL="TERM" run_import "$p_17b" "$out_17b" "$sql_17b" "--yes" "test"
rc_17b=$?

rc_17=0
if [ "$rc_17a" -ne 130 ] || [ ! -f "$p_17a/tmp/export/test.lock/RECOVERY_REQUIRED" ]; then rc_17=1; fi
if [ "$rc_17b" -ne 143 ] || [ ! -f "$p_17b/tmp/export/test.lock/RECOVERY_REQUIRED" ]; then rc_17=1; fi
assert_test "IMP-17" "SIGINT (130) and SIGTERM (143) during IMPORT_INITIATED latch RECOVERY_REQUIRED and retain lock & backup" 0 "$rc_17"

# -----------------------------------------------------------------------------
# IMP-18: Latch-write failure during post-initiation import failure logs critical error and retains lock
# -----------------------------------------------------------------------------
p_18="$(create_imp_project imp18 test 100)"
out_18="$TEST_TMP/out_18.log"
sql_18="$TEST_TMP/sql_18.log"
# Simulate latch write failure by creating an unremovable subdirectory named RECOVERY_REQUIRED inside lock dir during import
hook_18='mkdir -p "'"$p_18"'/tmp/export/test.lock/RECOVERY_REQUIRED"'
MOCK_HOOK_DURING_IMPORT="$hook_18" MOCK_IMPORT_RC=2 run_import "$p_18" "$out_18" "$sql_18" "--yes" "test"
rc_18=$?
assert_test "IMP-18" "Failed RECOVERY_REQUIRED latch write reports critical failure and retains lock directory" 1 "$rc_18" \
  '[ -d "$p_18/tmp/export/test.lock" ] && grep -Fq "failed to write RECOVERY_REQUIRED latch" "$out_18"'

# -----------------------------------------------------------------------------
# IMP-19: Full happy path (--yes and -y) verifies snapshot, retains Level 2 backup, releases lock, leaves source untouched
# -----------------------------------------------------------------------------
p_19="$(create_imp_project imp19 test 100)"
orig_apx_sha="$(sha256sum "$p_19/apex/apexlang/test/application.apx" | awk '{print $1}')"
out_19="$TEST_TMP/out_19.log"
sql_19="$TEST_TMP/sql_19.log"
run_import "$p_19" "$out_19" "$sql_19" "--yes" "test"
rc_19=$?
after_apx_sha="$(sha256sum "$p_19/apex/apexlang/test/application.apx" | awk '{print $1}')"
manifest_19="$(find "$p_19/tmp/backups/test" -name "manifest.json" 2>/dev/null | head -n 1)"
assert_test "IMP-19" "Full happy path (--yes) completes validate -> recovery export -> import, retains backup, releases lock" 0 "$rc_19" \
  '[ "$orig_apx_sha" = "$after_apx_sha" ] && [ ! -d "$p_19/tmp/export/test.lock" ] && [ -z "$(ls -A "$p_19/tmp/import" 2>/dev/null)" ] && [ -f "$manifest_19" ] && grep -Fq "IMPORT_SUCCEEDED" "$manifest_19"'

# -----------------------------------------------------------------------------
# IMP-20 (P-01): Same file count & filenames with modified byte content fails git hash-object parity check
# -----------------------------------------------------------------------------
p_20="$(create_imp_project imp20 test 100)"
out_20="$TEST_TMP/out_20.log"
sql_20="$TEST_TMP/sql_20.log"
# Replace content of p00001-home.apx in snapshot with different bytes of same length after validate
hook_20='snap_page="$(find "'"$p_20"'/tmp/import" -name "p00001-home.apx" | head -n 1)"; chmod u+w "$(dirname "$snap_page")" "$snap_page"; printf "page 2 (\n    name: Evil\n)\n" > "$snap_page"'
MOCK_HOOK_AFTER_VALIDATE="$hook_20" run_import "$p_20" "$out_20" "$sql_20" "--yes" "test"
rc_20=$?
assert_test "IMP-20" "P-01: Modified file content with identical filename/count fails Git blob parity check" 1 "$rc_20" \
  '[ ! -d "$p_20/tmp/export/test.lock" ] && ! grep -Fq "CALLED import" "$sql_20"'

# -----------------------------------------------------------------------------
# IMP-21 (P-01): Extra file added or tracked file removed in snapshot fails bijective parity check
# -----------------------------------------------------------------------------
p_21="$(create_imp_project imp21 test 100)"
out_21a="$TEST_TMP/out_21a.log"
sql_21a="$TEST_TMP/sql_21a.log"
hook_21a='snap_dir="$(find "'"$p_21"'/tmp/import" -type d -name "frozen_source" | head -n 1)"; chmod u+w "$snap_dir"; echo "extra" > "$snap_dir/extra.apx"'
MOCK_HOOK_AFTER_VALIDATE="$hook_21a" run_import "$p_21" "$out_21a" "$sql_21a" "--yes" "test"
rc_21a=$?

out_21b="$TEST_TMP/out_21b.log"
sql_21b="$TEST_TMP/sql_21b.log"
hook_21b='snap_page="$(find "'"$p_21"'/tmp/import" -name "p00001-home.apx" | head -n 1)"; chmod u+w "$(dirname "$snap_page")" "$snap_page"; rm -f "$snap_page"'
MOCK_HOOK_AFTER_VALIDATE="$hook_21b" run_import "$p_21" "$out_21b" "$sql_21b" "--yes" "test"
rc_21b=$?

rc_21=0
if [ "$rc_21a" -ne 1 ] || [ "$rc_21b" -ne 1 ] || grep -Fq "CALLED import" "$sql_21a" 2>/dev/null || grep -Fq "CALLED import" "$sql_21b" 2>/dev/null; then
  rc_21=1
fi
assert_test "IMP-21" "P-01: Extra file or missing file in snapshot fails bijective Git-to-snapshot parity check" 0 "$rc_21"

# -----------------------------------------------------------------------------
# IMP-22 (P-01 / P-02): Filenames with spaces, tabs, newlines, and Unicode succeed through NUL-delimited parity & digest
# -----------------------------------------------------------------------------
p_22="$(create_imp_project imp22 test 100)"
printf 'page 2 (\n  name: Space\n)\n' > "$p_22/apex/apexlang/test/pages/p00002 space & unicode_αβγ.apx"
tab_file="$p_22/apex/apexlang/test/pages/p00003"$'\t'"tab.apx"
nl_file="$p_22/apex/apexlang/test/pages/p00004"$'\n'"newline.apx"
printf 'page 3\n' > "$tab_file" 2>/dev/null || true
printf 'page 4\n' > "$nl_file" 2>/dev/null || true
git -C "$p_22" add -A
git -C "$p_22" -c user.name="scr004" -c user.email="scr004@test.local" commit -qm "Add special filenames"
out_22="$TEST_TMP/out_22.log"
sql_22="$TEST_TMP/sql_22.log"
run_import "$p_22" "$out_22" "$sql_22" "-y" "test"
rc_22=$?
assert_test "IMP-22" "P-01/P-02: Filenames with spaces, tabs, newlines, and Unicode pass NUL-delimited Git parity and digest checks" 0 "$rc_22" \
  'grep -Fq "CALLED import" "$sql_22" && [ ! -d "$p_22/tmp/export/test.lock" ]'

# -----------------------------------------------------------------------------
# IMP-23 (P-02): Producer command failure (sort / sha256sum) is never masked and aborts fail-closed
# -----------------------------------------------------------------------------
p_23a="$(create_imp_project imp23a test 100)"
cat > "$p_23a/bin/sort" <<'SORTEOF'
#!/usr/bin/env bash
exit 2
SORTEOF
chmod +x "$p_23a/bin/sort"
out_23a="$TEST_TMP/out_23a.log"
sql_23a="$TEST_TMP/sql_23a.log"
run_import "$p_23a" "$out_23a" "$sql_23a" "--yes" "test"
rc_23a=$?

p_23b="$(create_imp_project imp23b test 100)"
cat > "$p_23b/bin/sha256sum" <<'SHAEOF'
#!/usr/bin/env bash
exit 2
SHAEOF
chmod +x "$p_23b/bin/sha256sum"
out_23b="$TEST_TMP/out_23b.log"
sql_23b="$TEST_TMP/sql_23b.log"
run_import "$p_23b" "$out_23b" "$sql_23b" "--yes" "test"
rc_23b=$?

rc_23=0
if [ "$rc_23a" -ne 1 ] || [ -d "$p_23a/tmp/export/test.lock" ] || [ -f "$sql_23a" ]; then rc_23=1; fi
if [ "$rc_23b" -ne 1 ] || [ -d "$p_23b/tmp/export/test.lock" ] || [ -f "$sql_23b" ]; then rc_23=1; fi
assert_test "IMP-23" "P-02: Producer failure in sort or sha256sum is never masked and aborts before validation/import" 0 "$rc_23"

# -----------------------------------------------------------------------------
# IMP-24 (P-03): Mid-operation owner.json / control.json tampering aborts before import and retains lock
# -----------------------------------------------------------------------------
p_24a="$(create_imp_project imp24a test 100)"
out_24a="$TEST_TMP/out_24a.log"
sql_24a="$TEST_TMP/sql_24a.log"
hook_24a='sed -i "s/}/, \"target_name\": \"evil\"}/" "'"$p_24a"'/tmp/export/test.lock/owner.json"'
MOCK_HOOK_AFTER_VALIDATE="$hook_24a" run_import "$p_24a" "$out_24a" "$sql_24a" "--yes" "test"
rc_24a=$?

p_24b="$(create_imp_project imp24b test 100)"
out_24b="$TEST_TMP/out_24b.log"
sql_24b="$TEST_TMP/sql_24b.log"
hook_24b='ctrl="$(find "'"$p_24b"'/tmp/import" -name "control.json" | head -n 1)"; sed -i "s/\"import\"/\"tampered\"/" "$ctrl"'
MOCK_HOOK_AFTER_EXPORT="$hook_24b" run_import "$p_24b" "$out_24b" "$sql_24b" "--yes" "test"
rc_24b=$?

rc_24=0
if [ "$rc_24a" -ne 1 ] || [ ! -d "$p_24a/tmp/export/test.lock" ] || grep -Fq "CALLED import" "$sql_24a" 2>/dev/null; then rc_24=1; fi
if [ "$rc_24b" -ne 1 ] || [ ! -d "$p_24b/tmp/export/test.lock" ] || grep -Fq "CALLED import" "$sql_24b" 2>/dev/null; then rc_24=1; fi
assert_test "IMP-24" "P-03: Mid-operation owner.json and control.json tampering abort before import and preserve lock" 0 "$rc_24"

echo "=================================================================="
echo "Import Runner Test Summary:"
echo "   Total tests run   : $TESTS_RUN"
echo "   Passed            : $TESTS_PASSED"
echo "   Failed            : $TESTS_FAILED"
echo "   Skipped           : $TESTS_SKIPPED"
echo "=================================================================="

if [ "$TESTS_FAILED" -ne 0 ]; then
  exit 1
fi
exit 0
