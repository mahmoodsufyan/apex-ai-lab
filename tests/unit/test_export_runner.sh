#!/usr/bin/env bash
# test_export_runner.sh — Hermetic unit tests for export.sh (WP-03 / SCR-003)
#
# Tests export pipeline hardening, preflight identity gates, Git preservation,
# concurrency locking, staging isolation, fail-closed artifact verification,
# two-phase publication, and transactional quarantine rollback.
#
# Hermetic design:
# - All test executions run in isolated synthetic sandboxes under mktemp.
# - Mock `sql` binary intercepts all invocations; zero real SQLcl/Oracle access.
# - Zero developer-local configuration or credentials accessed.

set -uo pipefail

ROOT="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"

TESTS_RUN=0
TESTS_PASSED=0
TESTS_FAILED=0
TESTS_SKIPPED=0

TEST_TMP=$(mktemp -d -t apex_test_exp_XXXXXX 2>/dev/null)
trap 'rm -rf "$TEST_TMP"' EXIT INT TERM HUP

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

  if [ $ok -eq 1 ]; then
    echo "  PASS [$test_id] $description"
    TESTS_PASSED=$((TESTS_PASSED + 1))
  else
    echo "  FAIL [$test_id] $description"
    if [ -n "${CURRENT_STDERR:-}" ] && [ -f "$CURRENT_STDERR" ]; then
      echo "  --- stderr output begin ---"
      cat "$CURRENT_STDERR"
      echo "  --- stderr output end ---"
    fi
    TESTS_FAILED=$((TESTS_FAILED + 1))
  fi
}

skip_test() {
  local test_id="$1"
  local description="$2"
  local reason="$3"
  TESTS_RUN=$((TESTS_RUN + 1))
  TESTS_SKIPPED=$((TESTS_SKIPPED + 1))
  echo "  SKIP [$test_id] $description ($reason)"
}

# -----------------------------------------------------------------------------
# Fixture Builder: creates an isolated synthetic repository with stubbed sql
# -----------------------------------------------------------------------------
create_test_project() {
  local tag="$1" app_name="${2:-test}" app_id="${3:-100}" is_git="${4:-1}"
  local p="$TEST_TMP/proj_$tag"
  rm -rf "$p"
  mkdir -p "$p/scripts" "$p/bin" "$p/apex/apexlang" "$p/tmp/export"

  # Copy scripts
  cp "$ROOT/scripts/env.sh" "$ROOT/scripts/resolve_app_dir.sh" "$ROOT/scripts/export.sh" "$p/scripts/"
  chmod +x "$p/scripts/"*.sh

  # Synthetic declarative local env
  cat > "$p/scripts/env.local.sh" <<ENVAL
SQLCL_CONNECTION="syn_conn_user@db"
APEX_WORKSPACE="SYN_WS"
APEX_APP_ID="$app_id"
ENVAL

  # If app_name is not empty, populate canonical existing app
  if [ -n "$app_name" ]; then
    mkdir -p "$p/apex/apexlang/$app_name/deployments"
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
  fi

  # Mock sql binary
  cat > "$p/bin/sql" <<'MOCKSQLEOF'
#!/usr/bin/env bash
# Mock SQLcl executable
echo "SQL_INVOKED: $*" >> "${MOCK_SQL_LOG:-/dev/null}"

if [ -n "${MOCK_SQL_EMIT_SECRET:-}" ]; then
  echo "DEBUG: connecting with password=supersecretpass to $SQLCL_CONNECTION" >&2
fi

if [ "${MOCK_SQL_RC:-0}" -ne 0 ]; then
  exit "${MOCK_SQL_RC:-1}"
fi

# Parse arguments to find output directory (-dir <path>)
out_dir=""
while [ "$#" -gt 0 ]; do
  if [ "$1" = "-dir" ] && [ "$#" -ge 2 ]; then
    out_dir="$2"
    shift 2
  else
    shift
  fi
done

if [ -z "$out_dir" ] && [ ! -t 0 ]; then
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      *"-dir "*)
        raw_dir="${line##*-dir }"
        raw_dir="${raw_dir#"${raw_dir%%[! ]*}"}"
        if [[ "$raw_dir" == \"* ]]; then
          raw_dir="${raw_dir#\"}"
          out_dir="${raw_dir%%\"*}"
        elif [[ "$raw_dir" == \'* ]]; then
          raw_dir="${raw_dir#\'}"
          out_dir="${raw_dir%%\'*}"
        else
          out_dir="${raw_dir%% *}"
        fi
        ;;
    esac
  done
fi

mode="${MOCK_SQL_OUTPUT_MODE:-nested}"
target_app="${MOCK_SQL_TARGET_APP:-test}"
target_id="${MOCK_SQL_TARGET_ID:-100}"
app_content="${MOCK_SQL_APP_CONTENT:-app $target_app ()}"

if [ -n "$out_dir" ] && [ -d "$out_dir" ]; then
  case "$mode" in
    direct)
      mkdir -p "$out_dir/deployments"
      echo "$app_content" > "$out_dir/application.apx"
      echo "{\"app\": {\"id\": $target_id}}" > "$out_dir/deployments/default.json"
      ;;
    nested)
      mkdir -p "$out_dir/$target_app/deployments"
      echo "$app_content" > "$out_dir/$target_app/application.apx"
      echo "{\"app\": {\"id\": $target_id}}" > "$out_dir/$target_app/deployments/default.json"
      ;;
    none)
      # Output nothing
      ;;
    missing_apx)
      mkdir -p "$out_dir/$target_app/deployments"
      echo "{\"app\": {\"id\": $target_id}}" > "$out_dir/$target_app/deployments/default.json"
      ;;
    zero_byte_apx)
      mkdir -p "$out_dir/$target_app/deployments"
      : > "$out_dir/$target_app/application.apx"
      echo "{\"app\": {\"id\": $target_id}}" > "$out_dir/$target_app/deployments/default.json"
      ;;
    wrong_id)
      mkdir -p "$out_dir/$target_app/deployments"
      echo "app $target_app ()" > "$out_dir/$target_app/application.apx"
      echo "{\"app\": {\"id\": 999}}" > "$out_dir/$target_app/deployments/default.json"
      ;;
    multiple_bundles)
      mkdir -p "$out_dir/appA/deployments" "$out_dir/appB/deployments"
      echo "app APPA ()" > "$out_dir/appA/application.apx"
      echo "{\"app\": {\"id\": $target_id}}" > "$out_dir/appA/deployments/default.json"
      echo "app APPB ()" > "$out_dir/appB/application.apx"
      echo "{\"app\": {\"id\": $target_id}}" > "$out_dir/appB/deployments/default.json"
      ;;
    symlink_payload)
      mkdir -p "$out_dir/$target_app/deployments"
      echo "app $target_app ()" > "$out_dir/$target_app/application.apx"
      echo "{\"app\": {\"id\": $target_id}}" > "$out_dir/$target_app/deployments/default.json"
      ln -s "/etc" "$out_dir/$target_app/evil_link" 2>/dev/null || true
      ;;
  esac
fi

exit 0
MOCKSQLEOF
  chmod +x "$p/bin/sql"

  # Initialize synthetic Git repo if requested
  if [ "$is_git" -eq 1 ]; then
    (
      cd "$p"
      git init --quiet
      git config user.name "Test Runner"
      git config user.email "test@example.com"
      git add -A
      git commit -m "baseline" --quiet
    )
  fi

  printf '%s\n' "$p"
}

# Runner helper
run_export() {
  local p="$1" stdout_file="$2" stderr_file="$3"
  shift 3
  CURRENT_STDERR="$stderr_file"
  (
    export PATH="$p/bin:$PATH"
    hash -r
    export MOCK_SQL_LOG="$p/sql_invocations.log"
    unset APEX_APP_DIR
    bash "$p/scripts/export.sh" "$@" >"$stdout_file" 2>"$stderr_file"
  )
  return $?
}

# Helper to extract and load lock functions from export.sh for isolated unit tests
load_lock_helpers() {
  local script="$1"
  eval "$(sed -n '/^verify_lock_ownership() {/,/^# Register Idempotent/p' "$script")"
}

# Helper to extract and load cleanup trap functions from export.sh
load_cleanup_helpers() {
  local script="$1"
  eval "$(sed -n '/^_CLEANUP_INVOKED=0/,/^trap .cleanup_handler. EXIT/p' "$script")"
}

echo "================================================================"
echo " Running WP-03 / SCR-003 Hermetic Unit Tests (60 Tests)"
echo "================================================================"

# -----------------------------------------------------------------------------
# TC-01: Excess positional arguments
# -----------------------------------------------------------------------------
p1="$(create_test_project tc01)"
o1="$TEST_TMP/o1.log"; e1="$TEST_TMP/e1.log"
run_export "$p1" "$o1" "$e1" "app1" "extra"
rc1=$?
assert_test "TC-01" "CLI Safety: Excess positional arguments rejected" 1 "$rc1" \
  'grep -Fq "accepts at most one argument" "$e1"'

# -----------------------------------------------------------------------------
# TC-02: Leading-dash flag passed (--force)
# -----------------------------------------------------------------------------
p2="$(create_test_project tc02)"
o2="$TEST_TMP/o2.log"; e2="$TEST_TMP/e2.log"
run_export "$p2" "$o2" "$e2" "--force"
rc2=$?
assert_test "TC-02" "CLI Safety: Leading-dash flag rejected" 1 "$rc2" \
  'grep -Fq "Flags are not supported" "$e2"'

# -----------------------------------------------------------------------------
# TC-03: Path traversal with ../
# -----------------------------------------------------------------------------
p3="$(create_test_project tc03)"
o3="$TEST_TMP/o3.log"; e3="$TEST_TMP/e3.log"
run_export "$p3" "$o3" "$e3" "../outside"
rc3=$?
assert_test "TC-03" "Path Safety: Path traversal rejected" 1 "$rc3" \
  'grep -Fq "contains invalid characters" "$e3"'

# -----------------------------------------------------------------------------
# TC-04: Absolute path outside repo
# -----------------------------------------------------------------------------
p4="$(create_test_project tc04)"
o4="$TEST_TMP/o4.log"; e4="$TEST_TMP/e4.log"
run_export "$p4" "$o4" "$e4" "/tmp/bad"
rc4=$?
assert_test "TC-04" "Path Safety: Absolute path rejected" 1 "$rc4" \
  'grep -Fq "contains invalid characters" "$e4"'

# -----------------------------------------------------------------------------
# TC-05: Shell metacharacters in target name
# -----------------------------------------------------------------------------
p5="$(create_test_project tc05)"
o5="$TEST_TMP/o5.log"; e5="$TEST_TMP/e5.log"
run_export "$p5" "$o5" "$e5" "app;rm -rf"
rc5=$?
assert_test "TC-05" "Path Safety: Shell metacharacters rejected" 1 "$rc5" \
  'grep -Fq "contains invalid characters" "$e5"'

# -----------------------------------------------------------------------------
# TC-06: Target is a symlink pointing outside
# -----------------------------------------------------------------------------
p6="$(create_test_project tc06)"
mkdir -p "$TEST_TMP/outside_p6"
ln -s "$TEST_TMP/outside_p6" "$p6/apex/apexlang/linkapp" 2>/dev/null || true
if [ -L "$p6/apex/apexlang/linkapp" ]; then
  o6="$TEST_TMP/o6.log"; e6="$TEST_TMP/e6.log"
  run_export "$p6" "$o6" "$e6" "linkapp"
  rc6=$?
  assert_test "TC-06" "Path Safety: Symlink target rejected" 1 "$rc6" \
    'grep -Fq "must not be a symlink" "$e6"'
else
  skip_test "TC-06" "Path Safety: Symlink target rejected" "symlinks not supported on filesystem"
fi

# -----------------------------------------------------------------------------
# TC-07: Default single-app resolution
# -----------------------------------------------------------------------------
p7="$(create_test_project tc07 "solo_app" 100)"
o7="$TEST_TMP/o7.log"; e7="$TEST_TMP/e7.log"
MOCK_SQL_OUTPUT_MODE="nested" MOCK_SQL_TARGET_APP="solo_app" run_export "$p7" "$o7" "$e7"
rc7=$?
assert_test "TC-07" "Target Resolution: Default single-app exported" 0 "$rc7" \
  '[ -f "$p7/apex/apexlang/solo_app/application.apx" ] && grep -Fq "Export complete" "$o7"'

# -----------------------------------------------------------------------------
# TC-08: Multiple candidate apps without target argument fails
# -----------------------------------------------------------------------------
p8="$(create_test_project tc08 "appA" 100)"
mkdir -p "$p8/apex/apexlang/appB/deployments"
touch "$p8/apex/apexlang/appB/application.apx"
printf '{"app":{"id":100}}' > "$p8/apex/apexlang/appB/deployments/default.json"
( cd "$p8" && git add -A && git commit -m "add appB" --quiet )
o8="$TEST_TMP/o8.log"; e8="$TEST_TMP/e8.log"
run_export "$p8" "$o8" "$e8"
rc8=$?
assert_test "TC-08" "Target Resolution: Ambiguous multiple apps fail" 1 "$rc8" \
  'grep -Fq "Multiple candidate APEX applications found" "$e8"'

# -----------------------------------------------------------------------------
# TC-09: Explicit target subfolder argument succeeds
# -----------------------------------------------------------------------------
p9="$(create_test_project tc09 "custom_app" 100)"
o9="$TEST_TMP/o9.log"; e9="$TEST_TMP/e9.log"
MOCK_SQL_OUTPUT_MODE="nested" MOCK_SQL_TARGET_APP="custom_app" run_export "$p9" "$o9" "$e9" "custom_app"
rc9=$?
assert_test "TC-09" "Target Resolution: Explicit target argument succeeds" 0 "$rc9" \
  '[ -f "$p9/apex/apexlang/custom_app/application.apx" ]'

# -----------------------------------------------------------------------------
# TC-10: First-time export (target does not exist) succeeds
# -----------------------------------------------------------------------------
p10="$(create_test_project tc10 "" 100)"
o10="$TEST_TMP/o10.log"; e10="$TEST_TMP/e10.log"
MOCK_SQL_OUTPUT_MODE="nested" MOCK_SQL_TARGET_APP="new_app" run_export "$p10" "$o10" "$e10" "new_app"
rc10=$?
assert_test "TC-10" "First-Time Export: Valid new target created and populated" 0 "$rc10" \
  '[ -d "$p10/apex/apexlang/new_app" ] && [ -f "$p10/apex/apexlang/new_app/application.apx" ]'

# -----------------------------------------------------------------------------
# TC-11: Base apex/apexlang missing fails
# -----------------------------------------------------------------------------
p11="$(create_test_project tc11 "" 100)"
rm -rf "$p11/apex/apexlang"
o11="$TEST_TMP/o11.log"; e11="$TEST_TMP/e11.log"
run_export "$p11" "$o11" "$e11" "app1"
rc11=$?
assert_test "TC-11" "First-Time Export: Base directory missing fails" 1 "$rc11" \
  'grep -Fq "Base APEX directory does not exist" "$e11"'

# -----------------------------------------------------------------------------
# TC-12: Inbound identity matches configured APEX_APP_ID
# -----------------------------------------------------------------------------
p12="$(create_test_project tc12 "app12" 100)"
o12="$TEST_TMP/o12.log"; e12="$TEST_TMP/e12.log"
MOCK_SQL_OUTPUT_MODE="nested" MOCK_SQL_TARGET_APP="app12" run_export "$p12" "$o12" "$e12" "app12"
rc12=$?
assert_test "TC-12" "Inbound Identity: Matching identity passes" 0 "$rc12"

# -----------------------------------------------------------------------------
# TC-13: Inbound identity mismatch fails closed
# -----------------------------------------------------------------------------
p13="$(create_test_project tc13 "app13" 200)"
# env APEX_APP_ID is 100, target has 200
cat > "$p13/scripts/env.local.sh" <<ENVAL13
SQLCL_CONNECTION="syn_conn"
APEX_WORKSPACE="SYN_WS"
APEX_APP_ID="100"
ENVAL13
o13="$TEST_TMP/o13.log"; e13="$TEST_TMP/e13.log"
run_export "$p13" "$o13" "$e13" "app13"
rc13=$?
assert_test "TC-13" "Inbound Identity: ID mismatch fails closed" 1 "$rc13" \
  'grep -Fq "Application identity mismatch" "$e13"'

# -----------------------------------------------------------------------------
# TC-14: Inbound corrupt JSON fails closed
# -----------------------------------------------------------------------------
p14="$(create_test_project tc14 "app14" 100)"
echo "{not-json" > "$p14/apex/apexlang/app14/deployments/default.json"
( cd "$p14" && git add -A && git commit -m "corrupt" --quiet )
o14="$TEST_TMP/o14.log"; e14="$TEST_TMP/e14.log"
run_export "$p14" "$o14" "$e14" "app14"
rc14=$?
assert_test "TC-14" "Inbound Identity: Corrupt JSON fails closed" 1 "$rc14" \
  'grep -Fq "Deployment identity metadata is not a valid identity document" "$e14"'

# -----------------------------------------------------------------------------
# TC-15: Inbound missing app.id key fails closed
# -----------------------------------------------------------------------------
p15="$(create_test_project tc15 "app15" 100)"
echo '{"app": {}}' > "$p15/apex/apexlang/app15/deployments/default.json"
( cd "$p15" && git add -A && git commit -m "noid" --quiet )
o15="$TEST_TMP/o15.log"; e15="$TEST_TMP/e15.log"
run_export "$p15" "$o15" "$e15" "app15"
rc15=$?
assert_test "TC-15" "Inbound Identity: Missing app.id fails closed" 1 "$rc15" \
  'grep -Fq "Deployment identity metadata is not a valid identity document" "$e15"'

# -----------------------------------------------------------------------------
# TC-16: Git Preservation: Clean target working tree succeeds
# -----------------------------------------------------------------------------
p16="$(create_test_project tc16 "app16" 100)"
o16="$TEST_TMP/o16.log"; e16="$TEST_TMP/e16.log"
MOCK_SQL_OUTPUT_MODE="nested" MOCK_SQL_TARGET_APP="app16" run_export "$p16" "$o16" "$e16" "app16"
rc16=$?
assert_test "TC-16" "Git Preservation: Clean working tree passes" 0 "$rc16"

# -----------------------------------------------------------------------------
# TC-17: Git Preservation: Unstaged modifications in target fail closed
# -----------------------------------------------------------------------------
p17="$(create_test_project tc17 "app17" 100)"
echo "# unstaged edit" >> "$p17/apex/apexlang/app17/application.apx"
o17="$TEST_TMP/o17.log"; e17="$TEST_TMP/e17.log"
run_export "$p17" "$o17" "$e17" "app17"
rc17=$?
assert_test "TC-17" "Git Preservation: Unstaged modifications rejected" 1 "$rc17" \
  'grep -Fq "Uncommitted changes exist in apex/apexlang/app17" "$e17"'

# -----------------------------------------------------------------------------
# TC-18: Git Preservation: Staged modifications in target fail closed
# -----------------------------------------------------------------------------
p18="$(create_test_project tc18 "app18" 100)"
echo "# staged edit" >> "$p18/apex/apexlang/app18/application.apx"
( cd "$p18" && git add -A )
o18="$TEST_TMP/o18.log"; e18="$TEST_TMP/e18.log"
run_export "$p18" "$o18" "$e18" "app18"
rc18=$?
assert_test "TC-18" "Git Preservation: Staged modifications rejected" 1 "$rc18" \
  'grep -Fq "Staged changes exist in apex/apexlang/app18" "$e18"'

# -----------------------------------------------------------------------------
# TC-19: Git Preservation: Untracked file in target directory fails closed
# -----------------------------------------------------------------------------
p19="$(create_test_project tc19 "app19" 100)"
touch "$p19/apex/apexlang/app19/scratch.txt"
o19="$TEST_TMP/o19.log"; e19="$TEST_TMP/e19.log"
run_export "$p19" "$o19" "$e19" "app19"
rc19=$?
assert_test "TC-19" "Git Preservation: Untracked file rejected" 1 "$rc19" \
  'grep -Fq "Untracked files exist in apex/apexlang/app19" "$e19"'

# -----------------------------------------------------------------------------
# TC-20: Git Preservation: Unrelated dirty file outside target passes
# -----------------------------------------------------------------------------
p20="$(create_test_project tc20 "app20" 100)"
mkdir -p "$p20/docs"
echo "# unrelated edit" > "$p20/docs/notes.md"
o20="$TEST_TMP/o20.log"; e20="$TEST_TMP/e20.log"
MOCK_SQL_OUTPUT_MODE="nested" MOCK_SQL_TARGET_APP="app20" run_export "$p20" "$o20" "$e20" "app20"
rc20=$?
assert_test "TC-20" "Git Preservation: Unrelated dirty file ignored" 0 "$rc20"

# -----------------------------------------------------------------------------
# TC-21: Concurrency Lock: Lock contention fails closed
# -----------------------------------------------------------------------------
p21="$(create_test_project tc21 "app21" 100)"
mkdir -p "$p21/tmp/export/app21.lock"
echo '{"op_id": "other_proc", "pid": 9999}' > "$p21/tmp/export/app21.lock/owner.json"
o21="$TEST_TMP/o21.log"; e21="$TEST_TMP/e21.log"
run_export "$p21" "$o21" "$e21" "app21"
rc21=$?
assert_test "TC-21" "Concurrency Lock: Contention fails closed" 1 "$rc21" \
  'grep -Fq "Target '\''app21'\'' is locked" "$e21"'

# -----------------------------------------------------------------------------
# TC-22: Concurrency Lock: Stale lock (>600s, dead PID) fails closed (zero auto-delete)
# -----------------------------------------------------------------------------
p22="$(create_test_project tc22 "app22" 100)"
mkdir -p "$p22/tmp/export/app22.lock"
echo '{"op_id": "dead_proc", "pid": 99999, "created_at": "2020-01-01T00:00:00Z"}' > "$p22/tmp/export/app22.lock/owner.json"
o22="$TEST_TMP/o22.log"; e22="$TEST_TMP/e22.log"
run_export "$p22" "$o22" "$e22" "app22"
rc22=$?
assert_test "TC-22" "Concurrency Lock: Stale lock fails closed without deletion" 1 "$rc22" \
  '[ -d "$p22/tmp/export/app22.lock" ] && grep -Fq "Target '\''app22'\'' is locked" "$e22"'

# -----------------------------------------------------------------------------
# TC-23: CLI Safety: Prohibited admin flag (--clear-lock) rejected
# -----------------------------------------------------------------------------
p23="$(create_test_project tc23 "app23" 100)"
o23="$TEST_TMP/o23.log"; e23="$TEST_TMP/e23.log"
run_export "$p23" "$o23" "$e23" "--clear-lock"
rc23=$?
assert_test "TC-23" "CLI Safety: Admin flag rejected" 1 "$rc23" \
  'grep -Fq "Flags are not supported" "$e23"'

# -----------------------------------------------------------------------------
# TC-24: SQLcl Execution: Non-zero exit code fails closed
# -----------------------------------------------------------------------------
p24="$(create_test_project tc24 "app24" 100)"
o24="$TEST_TMP/o24.log"; e24="$TEST_TMP/e24.log"
MOCK_SQL_RC=1 run_export "$p24" "$o24" "$e24" "app24"
rc24=$?
assert_test "TC-24" "SQLcl Execution: Non-zero exit code fails closed" 1 "$rc24" \
  'grep -Fq "SQLcl export process failed" "$e24"'

# -----------------------------------------------------------------------------
# TC-25: SQLcl Execution: Connection error fails closed with generic diagnostic
# -----------------------------------------------------------------------------
p25="$(create_test_project tc25 "app25" 100)"
o25="$TEST_TMP/o25.log"; e25="$TEST_TMP/e25.log"
MOCK_SQL_RC=2 run_export "$p25" "$o25" "$e25" "app25"
rc25=$?
assert_test "TC-25" "SQLcl Execution: Connection error generic diagnostic" 1 "$rc25" \
  'grep -Fq "Output withheld to protect connection secrets" "$e25"'

# -----------------------------------------------------------------------------
# TC-26: SQLcl Execution: Zero exit with empty output fails closed
# -----------------------------------------------------------------------------
p26="$(create_test_project tc26 "app26" 100)"
o26="$TEST_TMP/o26.log"; e26="$TEST_TMP/e26.log"
MOCK_SQL_OUTPUT_MODE="none" run_export "$p26" "$o26" "$e26" "app26"
rc26=$?
assert_test "TC-26" "SQLcl Execution: Empty output fails closed" 1 "$rc26" \
  'grep -Fq "missing application.apx" "$e26"'

# -----------------------------------------------------------------------------
# TC-27: Artifact Verify: Missing application.apx fails closed
# -----------------------------------------------------------------------------
p27="$(create_test_project tc27 "app27" 100)"
o27="$TEST_TMP/o27.log"; e27="$TEST_TMP/e27.log"
MOCK_SQL_OUTPUT_MODE="missing_apx" run_export "$p27" "$o27" "$e27" "app27"
rc27=$?
assert_test "TC-27" "Artifact Verify: Missing application.apx fails closed" 1 "$rc27" \
  'grep -Fq "missing application.apx" "$e27"'

# -----------------------------------------------------------------------------
# TC-28: Artifact Verify: Zero-byte application.apx fails closed
# -----------------------------------------------------------------------------
p28="$(create_test_project tc28 "app28" 100)"
o28="$TEST_TMP/o28.log"; e28="$TEST_TMP/e28.log"
MOCK_SQL_OUTPUT_MODE="zero_byte_apx" run_export "$p28" "$o28" "$e28" "app28"
rc28=$?
assert_test "TC-28" "Artifact Verify: Zero-byte application.apx fails closed" 1 "$rc28" \
  'grep -Fq "Exported application.apx is empty (0 bytes)" "$e28"'

# -----------------------------------------------------------------------------
# TC-29: Artifact Verify: Outbound identity mismatch fails closed
# -----------------------------------------------------------------------------
p29="$(create_test_project tc29 "app29" 100)"
o29="$TEST_TMP/o29.log"; e29="$TEST_TMP/e29.log"
MOCK_SQL_OUTPUT_MODE="wrong_id" run_export "$p29" "$o29" "$e29" "app29"
rc29=$?
assert_test "TC-29" "Artifact Verify: Outbound ID mismatch fails closed" 1 "$rc29" \
  'grep -Fq "Application identity mismatch" "$e29"'

# -----------------------------------------------------------------------------
# TC-30: Layout Handling: Direct staging layout succeeds
# -----------------------------------------------------------------------------
p30="$(create_test_project tc30 "app30" 100)"
o30="$TEST_TMP/o30.log"; e30="$TEST_TMP/e30.log"
MOCK_SQL_OUTPUT_MODE="direct" MOCK_SQL_TARGET_APP="app30" run_export "$p30" "$o30" "$e30" "app30"
rc30=$?
assert_test "TC-30" "Layout Handling: Direct staging layout promoted" 0 "$rc30" \
  '[ -f "$p30/apex/apexlang/app30/application.apx" ]'

# -----------------------------------------------------------------------------
# TC-31: Layout Handling: Nested staging layout succeeds
# -----------------------------------------------------------------------------
p31="$(create_test_project tc31 "app31" 100)"
o31="$TEST_TMP/o31.log"; e31="$TEST_TMP/e31.log"
MOCK_SQL_OUTPUT_MODE="nested" MOCK_SQL_TARGET_APP="app31" run_export "$p31" "$o31" "$e31" "app31"
rc31=$?
assert_test "TC-31" "Layout Handling: Nested staging layout unnested and promoted" 0 "$rc31" \
  '[ -f "$p31/apex/apexlang/app31/application.apx" ]'

# -----------------------------------------------------------------------------
# TC-32: Layout Handling: Multiple application subdirs generated fails closed
# -----------------------------------------------------------------------------
p32="$(create_test_project tc32 "app32" 100)"
o32="$TEST_TMP/o32.log"; e32="$TEST_TMP/e32.log"
MOCK_SQL_OUTPUT_MODE="multiple_bundles" run_export "$p32" "$o32" "$e32" "app32"
rc32=$?
assert_test "TC-32" "Layout Handling: Ambiguous multiple subdirs rejected" 1 "$rc32" \
  'grep -Fq "Ambiguous SQLcl output" "$e32"'

# -----------------------------------------------------------------------------
# TC-33: Backup Immutability: Promotion move fails; verify backup matches pre-export baseline
# -----------------------------------------------------------------------------
p33="$(create_test_project tc33 "app33" 100)"
snapshot_p33="$TEST_TMP/snapshot_p33"
cp -a "$p33/apex/apexlang/app33" "$snapshot_p33"
cat > "$p33/bin/mv" <<'MVSTUB33'
#!/bin/sh
case "$1" in
  *"tmp/export"*)
    exit 1
    ;;
esac
exec /bin/mv "$@"
MVSTUB33
chmod +x "$p33/bin/mv"
o33="$TEST_TMP/o33.log"; e33="$TEST_TMP/e33.log"
MOCK_SQL_OUTPUT_MODE="nested" MOCK_SQL_TARGET_APP="app33" run_export "$p33" "$o33" "$e33" "app33"
rc33=$?
diff_p33=0
diff -r "$snapshot_p33" "$p33/apex/apexlang/app33" >/dev/null 2>&1 || diff_p33=1
assert_test "TC-33" "Backup Immutability: Promotion failure triggers rollback to exact baseline" 1 "$rc33" \
  '[ "$diff_p33" -eq 0 ] && grep -Fq "Publication aborted; target successfully restored from backup" "$e33"'

# -----------------------------------------------------------------------------
# TC-34: Post-Verify Rollback: Bad payload quarantined & backup restored
# -----------------------------------------------------------------------------
p34="$(create_test_project tc34 "app34" 100)"
snapshot_p34="$TEST_TMP/snapshot_p34"
cp -a "$p34/apex/apexlang/app34" "$snapshot_p34"
cat > "$p34/bin/mv" <<'MVSTUB34'
#!/bin/sh
/bin/mv "$@"
rc=$?
case "$1" in
  *"tmp/export"*)
    : > "$2/application.apx" 2>/dev/null || true
    ;;
esac
exit $rc
MVSTUB34
chmod +x "$p34/bin/mv"
o34="$TEST_TMP/o34.log"; e34="$TEST_TMP/e34.log"
MOCK_SQL_OUTPUT_MODE="nested" MOCK_SQL_TARGET_APP="app34" run_export "$p34" "$o34" "$e34" "app34"
rc34=$?
diff_p34=0
diff -r "$snapshot_p34" "$p34/apex/apexlang/app34" >/dev/null 2>&1 || diff_p34=1
assert_test "TC-34" "Post-Verify Rollback: Failed post-verify restores backup to baseline" 1 "$rc34" \
  '[ "$diff_p34" -eq 0 ] && grep -Fq "Post-publication verification failed" "$e34" && grep -Fq "target successfully restored" "$e34"'

# -----------------------------------------------------------------------------
# TC-35: Double Failure: Promotion fails & rollback fails -> RECOVERY_REQUIRED
# -----------------------------------------------------------------------------
p35="$(create_test_project tc35 "app35" 100)"
cat > "$p35/bin/mv" <<'MVSTUB35'
#!/bin/sh
case "$2" in
  *.bak*)
    exec /bin/mv "$@"
    ;;
  *)
    exit 1
    ;;
esac
MVSTUB35
chmod +x "$p35/bin/mv"
o35="$TEST_TMP/o35.log"; e35="$TEST_TMP/e35.log"
MOCK_SQL_OUTPUT_MODE="nested" MOCK_SQL_TARGET_APP="app35" run_export "$p35" "$o35" "$e35" "app35"
rc35=$?
backup_found=0
shopt -s nullglob
b_p35=("$p35/apex/apexlang/.app35."*.bak)
shopt -u nullglob
[ "${#b_p35[@]}" -gt 0 ] && backup_found=1
assert_test "TC-35" "Double Failure: Backup preserved and RECOVERY_REQUIRED triggered" 1 "$rc35" \
  '[ "$backup_found" -eq 1 ] && [ -d "$p35/tmp/export/app35.lock" ] && grep -Fq "RECOVERY_REQUIRED" "$e35"'

# -----------------------------------------------------------------------------
# TC-36: First-Time Export: Post-verify failure unlinks invalid target
# -----------------------------------------------------------------------------
p36="$(create_test_project tc36 "" 100)"
cat > "$p36/bin/mv" <<'MVSTUB36'
#!/bin/sh
/bin/mv "$@"
rc=$?
case "$*" in
  *"/apex/apexlang/newapp")
    : > "$2/application.apx" 2>/dev/null || true
    ;;
esac
exit $rc
MVSTUB36
chmod +x "$p36/bin/mv"
o36="$TEST_TMP/o36.log"; e36="$TEST_TMP/e36.log"
MOCK_SQL_OUTPUT_MODE="nested" MOCK_SQL_TARGET_APP="newapp" run_export "$p36" "$o36" "$e36" "newapp"
rc36=$?
assert_test "TC-36" "First-Time Export: Post-verify failure unlinks invalid target" 1 "$rc36" \
  '[ ! -d "$p36/apex/apexlang/newapp" ] && grep -Fq "invalid target unlinked" "$e36"'

# -----------------------------------------------------------------------------
# TC-37: Git Cleanliness: Updated files visible; zero transient/lock files leak
# -----------------------------------------------------------------------------
p37="$(create_test_project tc37 "app37" 100)"
o37="$TEST_TMP/o37.log"; e37="$TEST_TMP/e37.log"
MOCK_SQL_APP_CONTENT="app app37 ( name: modified_title )" MOCK_SQL_OUTPUT_MODE="nested" MOCK_SQL_TARGET_APP="app37" run_export "$p37" "$o37" "$e37" "app37"
rc37=$?
git_status_p37="$(cd "$p37" && git status --porcelain)"
has_app_change=0
has_tmp_leak=0
if echo "$git_status_p37" | grep -q "apex/apexlang/app37/application.apx"; then
  has_app_change=1
fi
if echo "$git_status_p37" | grep -qE "(\.tmp|\.bak|\.lock|tmp/)"; then
  has_tmp_leak=1
fi
assert_test "TC-37" "Git Cleanliness: Legitimate diffs present, zero transient leaks" 0 "$rc37" \
  '[ "$has_app_change" -eq 1 ] && [ "$has_tmp_leak" -eq 0 ]'

# -----------------------------------------------------------------------------
# TC-38: Secret Redaction: Mock secret in SQLcl stream not leaked
# -----------------------------------------------------------------------------
p38="$(create_test_project tc38 "app38" 100)"
o38="$TEST_TMP/o38.log"; e38="$TEST_TMP/e38.log"
MOCK_SQL_RC=1 MOCK_SQL_EMIT_SECRET=1 run_export "$p38" "$o38" "$e38" "app38"
rc38=$?
secret_leaked=0
if grep -q "supersecretpass" "$o38" 2>/dev/null || grep -q "supersecretpass" "$e38" 2>/dev/null; then
  secret_leaked=1
fi
assert_test "TC-38" "Secret Redaction: Credentials suppressed from output streams" 1 "$rc38" \
  '[ "$secret_leaked" -eq 0 ] && grep -Fq "Output withheld to protect connection secrets" "$e38"'

# -----------------------------------------------------------------------------
# TC-39: Baseline Safety: Verify scripts/resolve_app_dir.sh is unmodified
# -----------------------------------------------------------------------------
diff_wp02=0
git -C "$ROOT" diff --quiet -- scripts/resolve_app_dir.sh 2>/dev/null || diff_wp02=1
assert_test "TC-39" "Baseline Safety: scripts/resolve_app_dir.sh remains unmodified" 0 "$diff_wp02"
# -----------------------------------------------------------------------------
# TC-40: Target Data Preservation: Ignored file directly inside target rejected (R-01)
# -----------------------------------------------------------------------------
p40="$(create_test_project tc40 "app40" 100)"
(
  cd "$p40"
  echo "*.log" >> .gitignore
  git add .gitignore
  git commit -m "ignore logs" --quiet
)
echo "transient debug log" > "$p40/apex/apexlang/app40/debug.log"
o40="$TEST_TMP/o40.log"; e40="$TEST_TMP/e40.log"
MOCK_SQL_OUTPUT_MODE="nested" MOCK_SQL_TARGET_APP="app40" run_export "$p40" "$o40" "$e40" "app40"
rc40=$?
assert_test "TC-40" "Target Data Preservation: Ignored file directly inside target rejected" 1 "$rc40" \
  '[ -f "$p40/apex/apexlang/app40/debug.log" ] && grep -Fq "Ignored files exist in apex/apexlang/app40" "$e40"'

# -----------------------------------------------------------------------------
# TC-41: Target Data Preservation: Ignored file in nested target directory rejected (R-01)
# -----------------------------------------------------------------------------
p41="$(create_test_project tc41 "app41" 100)"
(
  cd "$p41"
  echo "*.key" >> .gitignore
  git add .gitignore
  git commit -m "ignore keys" --quiet
)
echo "secret key data" > "$p41/apex/apexlang/app41/deployments/secret.key"
o41="$TEST_TMP/o41.log"; e41="$TEST_TMP/e41.log"
MOCK_SQL_OUTPUT_MODE="nested" MOCK_SQL_TARGET_APP="app41" run_export "$p41" "$o41" "$e41" "app41"
rc41=$?
assert_test "TC-41" "Target Data Preservation: Ignored file in nested directory rejected" 1 "$rc41" \
  '[ -f "$p41/apex/apexlang/app41/deployments/secret.key" ] && grep -Fq "Ignored files exist in apex/apexlang/app41" "$e41"'

# -----------------------------------------------------------------------------
# TC-42: Target Data Preservation: Ignored directory with contents rejected (R-01)
# -----------------------------------------------------------------------------
p42="$(create_test_project tc42 "app42" 100)"
(
  cd "$p42"
  echo "local_data/" >> .gitignore
  git add .gitignore
  git commit -m "ignore local_data" --quiet
)
mkdir -p "$p42/apex/apexlang/app42/local_data"
echo "custom local notes" > "$p42/apex/apexlang/app42/local_data/notes.txt"
o42="$TEST_TMP/o42.log"; e42="$TEST_TMP/e42.log"
MOCK_SQL_OUTPUT_MODE="nested" MOCK_SQL_TARGET_APP="app42" run_export "$p42" "$o42" "$e42" "app42"
rc42=$?
assert_test "TC-42" "Target Data Preservation: Ignored directory with contents rejected" 1 "$rc42" \
  '[ -f "$p42/apex/apexlang/app42/local_data/notes.txt" ] && grep -Fq "Ignored files exist in apex/apexlang/app42" "$e42"'

# -----------------------------------------------------------------------------
# TC-43: Target Data Preservation: Unrelated ignored file outside target permitted (R-01)
# -----------------------------------------------------------------------------
p43="$(create_test_project tc43 "app43" 100)"
(
  cd "$p43"
  echo "*.tmp" >> .gitignore
  git add .gitignore
  git commit -m "ignore tmps" --quiet
)
mkdir -p "$p43/docs"
echo "scratch documentation" > "$p43/docs/draft.tmp"
o43="$TEST_TMP/o43.log"; e43="$TEST_TMP/e43.log"
MOCK_SQL_OUTPUT_MODE="nested" MOCK_SQL_TARGET_APP="app43" run_export "$p43" "$o43" "$e43" "app43"
rc43=$?
assert_test "TC-43" "Target Data Preservation: Unrelated ignored file outside target permitted" 0 "$rc43" \
  '[ -f "$p43/docs/draft.tmp" ] && [ -f "$p43/apex/apexlang/app43/application.apx" ]'

# -----------------------------------------------------------------------------
# TC-44: Target Data Preservation: Git command failure fails closed (R-01)
# -----------------------------------------------------------------------------
p44="$(create_test_project tc44 "app44" 100)"
(
  cat > "$p44/bin/git" <<'GITSTUB'
#!/bin/sh
case "$*" in
  *"rev-parse"*)
    exec /usr/bin/git "$@"
    ;;
  *)
    exit 2
    ;;
esac
GITSTUB
  chmod +x "$p44/bin/git"
)
o44="$TEST_TMP/o44.log"; e44="$TEST_TMP/e44.log"
run_export "$p44" "$o44" "$e44" "app44"
rc44=$?
assert_test "TC-44" "Target Data Preservation: Git command failure fails closed" 1 "$rc44" \
  'grep -Fq "Git command failure" "$e44"'

# -----------------------------------------------------------------------------
# TC-45: Target Data Preservation: SQLcl not invoked and baseline preserved (R-01)
# -----------------------------------------------------------------------------
p45="$(create_test_project tc45 "app45" 100)"
snapshot_p45="$TEST_TMP/snapshot_p45"
cp -a "$p45/apex/apexlang/app45" "$snapshot_p45"
(
  cd "$p45"
  echo "*.log" >> .gitignore
  git add .gitignore
  git commit -m "ignore logs" --quiet
)
echo "ignored log" > "$p45/apex/apexlang/app45/err.log"
o45="$TEST_TMP/o45.log"; e45="$TEST_TMP/e45.log"
run_export "$p45" "$o45" "$e45" "app45"
rc45=$?
orig_intact=1
[ -f "$p45/apex/apexlang/app45/application.apx" ] && [ -f "$p45/apex/apexlang/app45/deployments/default.json" ] || orig_intact=0
assert_test "TC-45" "Target Data Preservation: SQLcl not invoked and baseline preserved" 1 "$rc45" \
  '[ "$orig_intact" -eq 1 ] && [ ! -f "$p45/sql_invocations.log" ]'

# -----------------------------------------------------------------------------
# TC-46: Lock Ownership Hardening: Valid current owner cleanly releases lock (R-02)
# -----------------------------------------------------------------------------
p46="$(create_test_project tc46 "app46" 100)"
o46="$TEST_TMP/o46.log"; e46="$TEST_TMP/e46.log"
MOCK_SQL_OUTPUT_MODE="nested" MOCK_SQL_TARGET_APP="app46" run_export "$p46" "$o46" "$e46" "app46"
rc46=$?
assert_test "TC-46" "Lock Ownership: Valid current owner cleanly releases lock" 0 "$rc46" \
  '[ ! -d "$p46/tmp/export/app46.lock" ]'

# -----------------------------------------------------------------------------
# TC-47: Lock Ownership Hardening: Foreign owner record preserved on disk (R-02)
# -----------------------------------------------------------------------------
p47="$(create_test_project tc47 "app47" 100)"
mkdir -p "$p47/tmp/export/app47.lock"
cat > "$p47/tmp/export/app47.lock/owner.json" <<'OWNEREOF'
{"op_id": "alien_op_123", "target_name": "app47", "pid": 9999}
OWNEREOF
rel_rc47=0
(
  load_lock_helpers "$p47/scripts/export.sh"
  release_exclusive_lock "$p47/tmp/export/app47.lock" "my_op_456" "app47"
) || rel_rc47=$?
assert_test "TC-47" "Lock Ownership: Foreign owner record preserved on disk" 1 "$rel_rc47" \
  '[ -d "$p47/tmp/export/app47.lock" ] && [ -f "$p47/tmp/export/app47.lock/owner.json" ]'

# -----------------------------------------------------------------------------
# TC-48: Lock Ownership Hardening: Partial identifier substring match rejected (R-02)
# -----------------------------------------------------------------------------
p48="$(create_test_project tc48 "app48" 100)"
mkdir -p "$p48/tmp/export/app48.lock"
cat > "$p48/tmp/export/app48.lock/owner.json" <<'OWNEREOF'
{"op_id": "app48.run_123456_extra", "target_name": "app48", "pid": 9999}
OWNEREOF
rel_rc48=0
(
  load_lock_helpers "$p48/scripts/export.sh"
  release_exclusive_lock "$p48/tmp/export/app48.lock" "app48.run_123456" "app48"
) || rel_rc48=$?
assert_test "TC-48" "Lock Ownership: Partial identifier substring match rejected" 1 "$rel_rc48" \
  '[ -d "$p48/tmp/export/app48.lock" ]'

# -----------------------------------------------------------------------------
# TC-49: Lock Ownership Hardening: Identifier in wrong JSON field rejected (R-02)
# -----------------------------------------------------------------------------
p49="$(create_test_project tc49 "app49" 100)"
mkdir -p "$p49/tmp/export/app49.lock"
cat > "$p49/tmp/export/app49.lock/owner.json" <<'OWNEREOF'
{"op_id": "legit_op_777", "target_name": "app49", "comment": "expected_op_999"}
OWNEREOF
rel_rc49=0
(
  load_lock_helpers "$p49/scripts/export.sh"
  release_exclusive_lock "$p49/tmp/export/app49.lock" "expected_op_999" "app49"
) || rel_rc49=$?
assert_test "TC-49" "Lock Ownership: Identifier in wrong JSON field rejected" 1 "$rel_rc49" \
  '[ -d "$p49/tmp/export/app49.lock" ]'

# -----------------------------------------------------------------------------
# TC-50: Lock Ownership Hardening: Malformed JSON or missing op_id rejected (R-02)
# -----------------------------------------------------------------------------
p50="$(create_test_project tc50 "app50" 100)"
mkdir -p "$p50/tmp/export/app50.lock"
echo "not valid json at all" > "$p50/tmp/export/app50.lock/owner.json"
rel_rc50=0
(
  load_lock_helpers "$p50/scripts/export.sh"
  release_exclusive_lock "$p50/tmp/export/app50.lock" "any_op" "app50"
) || rel_rc50=$?
assert_test "TC-50" "Lock Ownership: Malformed JSON or missing op_id rejected" 1 "$rel_rc50" \
  '[ -d "$p50/tmp/export/app50.lock" ]'

# -----------------------------------------------------------------------------
# TC-51: Lock Ownership Hardening: Symlinked lock directory rejected (R-02)
# -----------------------------------------------------------------------------
p51="$(create_test_project tc51 "app51" 100)"
mkdir -p "$p51/tmp/real_lock_dir"
cat > "$p51/tmp/real_lock_dir/owner.json" <<'OWNEREOF'
{"op_id": "op51", "target_name": "app51", "pid": 9999}
OWNEREOF
ln -s "$p51/tmp/real_lock_dir" "$p51/tmp/export/app51.lock"
rel_rc51=0
(
  load_lock_helpers "$p51/scripts/export.sh"
  release_exclusive_lock "$p51/tmp/export/app51.lock" "op51" "app51"
) || rel_rc51=$?
assert_test "TC-51" "Lock Ownership: Symlinked lock directory rejected" 1 "$rel_rc51" \
  '[ -L "$p51/tmp/export/app51.lock" ] && [ -d "$p51/tmp/real_lock_dir" ]'

# -----------------------------------------------------------------------------
# TC-52: Lock Ownership Hardening: RECOVERY_REQUIRED flag prevents release (R-02)
# -----------------------------------------------------------------------------
p52="$(create_test_project tc52 "app52" 100)"
mkdir -p "$p52/tmp/export/app52.lock"
cat > "$p52/tmp/export/app52.lock/owner.json" <<'OWNEREOF'
{"op_id": "op52", "target_name": "app52", "pid": 9999}
OWNEREOF
touch "$p52/tmp/export/app52.lock/RECOVERY_REQUIRED"
rel_rc52=0
(
  load_lock_helpers "$p52/scripts/export.sh"
  release_exclusive_lock "$p52/tmp/export/app52.lock" "op52" "app52"
) || rel_rc52=$?
assert_test "TC-52" "Lock Ownership: RECOVERY_REQUIRED flag prevents release" 1 "$rel_rc52" \
  '[ -f "$p52/tmp/export/app52.lock/RECOVERY_REQUIRED" ] && [ -d "$p52/tmp/export/app52.lock" ]'

# -----------------------------------------------------------------------------
# TC-53: Fault Injection (Q-01): Quarantine move failure triggers RECOVERY_REQUIRED (R-03)
# -----------------------------------------------------------------------------
p53="$(create_test_project tc53 "app53" 100)"
snapshot_p53="$TEST_TMP/snapshot_p53"
cp -a "$p53/apex/apexlang/app53" "$snapshot_p53"
cat > "$p53/bin/mv" <<'MVSTUB53'
#!/bin/sh
case "$2" in
  *.bak*)
    exec /bin/mv "$@"
    ;;
esac
case "$2" in
  *"/apex/apexlang/app53")
    /bin/mv "$@"
    rc=$?
    : > "$2/application.apx"
    exit $rc
    ;;
esac
case "$2" in
  *"quarantine_"*)
    exit 1
    ;;
esac
exec /bin/mv "$@"
MVSTUB53
chmod +x "$p53/bin/mv"
o53="$TEST_TMP/o53.log"; e53="$TEST_TMP/e53.log"
MOCK_SQL_OUTPUT_MODE="nested" MOCK_SQL_TARGET_APP="app53" run_export "$p53" "$o53" "$e53" "app53"
rc53=$?
backup_found_53=0
shopt -s nullglob
b_p53=("$p53/apex/apexlang/.app53."*.bak)
shopt -u nullglob
[ "${#b_p53[@]}" -gt 0 ] && backup_found_53=1
assert_test "TC-53" "Fault Injection: Quarantine move failure enters RECOVERY_REQUIRED" 1 "$rc53" \
  '[ "$backup_found_53" -eq 1 ] && [ -d "$p53/tmp/export/app53.lock" ] && grep -Fq "Failed to quarantine defective target" "$e53"'

# -----------------------------------------------------------------------------
# TC-54: Fault Injection (Q-03): Restored target fails identity verification (R-03)
# -----------------------------------------------------------------------------
p54="$(create_test_project tc54 "app54" 100)"
cat > "$p54/bin/mv" <<'MVSTUB54'
#!/bin/sh
case "$2" in
  *.bak*)
    /bin/mv "$@"
    rc=$?
    echo '{"app": {"id": 99999}}' > "$2/deployments/default.json"
    exit $rc
    ;;
esac
case "$2" in
  *"/apex/apexlang/app54")
    /bin/mv "$@"
    rc=$?
    : > "$2/application.apx"
    exit $rc
    ;;
esac
exec /bin/mv "$@"
MVSTUB54
chmod +x "$p54/bin/mv"
o54="$TEST_TMP/o54.log"; e54="$TEST_TMP/e54.log"
MOCK_SQL_OUTPUT_MODE="nested" MOCK_SQL_TARGET_APP="app54" run_export "$p54" "$o54" "$e54" "app54"
rc54=$?
assert_test "TC-54" "Fault Injection: Restored target failing verify enters RECOVERY_REQUIRED" 1 "$rc54" \
  '[ -d "$p54/tmp/export/app54.lock" ] && grep -Fq "Restored target failed identity verification" "$e54"'

# -----------------------------------------------------------------------------
# TC-55: Fault Injection (Q-04): Backup deletion fails emits warning (R-03)
# -----------------------------------------------------------------------------
p55="$(create_test_project tc55 "app55" 100)"
cat > "$p55/bin/rm" <<'RMSTUB55'
#!/bin/sh
case "$*" in
  *".app55."*".bak"*)
    exit 1
    ;;
esac
exec /bin/rm "$@"
RMSTUB55
chmod +x "$p55/bin/rm"
o55="$TEST_TMP/o55.log"; e55="$TEST_TMP/e55.log"
MOCK_SQL_OUTPUT_MODE="nested" MOCK_SQL_TARGET_APP="app55" run_export "$p55" "$o55" "$e55" "app55"
rc55=$?
assert_test "TC-55" "Fault Injection: Backup removal failure emits warning" 0 "$rc55" \
  'grep -Fq "Publication succeeded but backup removal failed" "$e55"'

# -----------------------------------------------------------------------------
# TC-56: Fault Injection (Q-05): Lock rmdir failure emits warning and preserves lock (R-03)
# -----------------------------------------------------------------------------
p56="$(create_test_project tc56 "app56" 100)"
cat > "$p56/bin/rmdir" <<'RMDIRSTUB56'
#!/bin/sh
case "$*" in
  *"app56.lock"*)
    exit 1
    ;;
esac
exec /bin/rmdir "$@"
RMDIRSTUB56
chmod +x "$p56/bin/rmdir"
o56="$TEST_TMP/o56.log"; e56="$TEST_TMP/e56.log"
MOCK_SQL_OUTPUT_MODE="nested" MOCK_SQL_TARGET_APP="app56" run_export "$p56" "$o56" "$e56" "app56"
rc56=$?
assert_test "TC-56" "Fault Injection: Lock rmdir failure emits warning" 0 "$rc56" \
  'grep -Fq "Lock directory" "$e56" && grep -Fq "could not be fully removed" "$e56"'

# -----------------------------------------------------------------------------
# TC-57: Fault Injection (Q-06): Cleanup trap idempotency (R-03)
# -----------------------------------------------------------------------------
p57="$(create_test_project tc57 "app57" 100)"
idempotent_rc=0
(
  load_cleanup_helpers "$p57/scripts/export.sh"
  CURRENT_STATE="INITIAL"
  WORKSPACE_DIR="$p57/tmp/export/test_ws"
  mkdir -p "$WORKSPACE_DIR"
  # First invocation
  ( cleanup_handler )
  first_rc=$?
  # Simulate running in same shell where _CLEANUP_INVOKED is set
  _CLEANUP_INVOKED=1
  cleanup_handler
  second_rc=$?
  [ "$first_rc" -eq 1 ] && [ "$second_rc" -eq 0 ] || exit 1
) || idempotent_rc=$?
assert_test "TC-57" "Fault Injection: Cleanup handler is reentrant-safe and idempotent" 0 "$idempotent_rc"

# -----------------------------------------------------------------------------
# TC-58: Fault Injection (Q-07): First-time export post-verify failure unlinks target safely (R-03)
# -----------------------------------------------------------------------------
p58="$(create_test_project tc58 "" 100)"
cat > "$p58/bin/mv" <<'MVSTUB58'
#!/bin/sh
/bin/mv "$@"
rc=$?
case "$2" in
  *"/apex/apexlang/newapp58")
    : > "$2/application.apx" 2>/dev/null || true
    echo "unexpected untracked data" > "$2/unexpected.txt"
    ;;
esac
exit $rc
MVSTUB58
chmod +x "$p58/bin/mv"
o58="$TEST_TMP/o58.log"; e58="$TEST_TMP/e58.log"
MOCK_SQL_OUTPUT_MODE="nested" MOCK_SQL_TARGET_APP="newapp58" run_export "$p58" "$o58" "$e58" "newapp58"
rc58=$?
assert_test "TC-58" "Fault Injection: First-time post-verify failure unlinks target safely" 1 "$rc58" \
  '[ ! -d "$p58/apex/apexlang/newapp58" ] && grep -Fq "First-time export failed verification; invalid target unlinked" "$e58"'

# -----------------------------------------------------------------------------
# TC-59: Asynchronous Signal Safety: SIGINT during SQLcl execution (R-03)
# -----------------------------------------------------------------------------
p59="$(create_test_project tc59 "app59" 100)"
cat > "$p59/bin/sql" <<'MOCK59'
#!/usr/bin/env bash
echo "running" > "$MOCK_SQL_LOG.sync"
for ((s=0; s<100; s++)); do
  sleep 0.05
done
exit 0
MOCK59
chmod +x "$p59/bin/sql"
o59="$TEST_TMP/o59.log"; e59="$TEST_TMP/e59.log"
CURRENT_STDERR="$e59"
set -m
(
  export PATH="$p59/bin:$PATH"
  hash -r
  export MOCK_SQL_LOG="$p59/sql_invocations.log"
  unset APEX_APP_DIR
  exec bash "$p59/scripts/export.sh" "app59" >"$o59" 2>"$e59"
) &
EXP_PID59=$!
set +m
for ((i=0; i<60; i++)); do
  [ -f "$p59/sql_invocations.log.sync" ] && break
  sleep 0.05
done
kill -INT -- -"$EXP_PID59" 2>/dev/null || kill -INT "$EXP_PID59" 2>/dev/null || true
wait "$EXP_PID59" 2>/dev/null
rc59=$?
assert_test "TC-59" "Signal Safety: SIGINT aborts with exit code 130 and cleans workspace" 130 "$rc59" \
  '[ ! -d "$p59/tmp/export/app59.lock" ] && [ -f "$p59/apex/apexlang/app59/application.apx" ]'

# -----------------------------------------------------------------------------
# TC-60: Asynchronous Signal Safety: SIGTERM during publication restores backup (R-03)
# -----------------------------------------------------------------------------
p60="$(create_test_project tc60 "app60" 100)"
snapshot_p60="$TEST_TMP/snapshot_p60"
cp -a "$p60/apex/apexlang/app60" "$snapshot_p60"
cat > "$p60/bin/mv" <<'MVSTUB60'
#!/usr/bin/env bash
case "$2" in
  *.bak*)
    /bin/mv "$@"
    rc=$?
    echo "backed_up" > "$2.sync"
    for ((s=0; s<100; s++)); do
      sleep 0.05
    done
    exit $rc
    ;;
esac
exec /bin/mv "$@"
MVSTUB60
chmod +x "$p60/bin/mv"
o60="$TEST_TMP/o60.log"; e60="$TEST_TMP/e60.log"
CURRENT_STDERR="$e60"
(
  export PATH="$p60/bin:$PATH"
  hash -r
  export MOCK_SQL_LOG="$p60/sql_invocations.log"
  export MOCK_SQL_OUTPUT_MODE="nested"
  export MOCK_SQL_TARGET_APP="app60"
  unset APEX_APP_DIR
  exec bash "$p60/scripts/export.sh" "app60" >"$o60" 2>"$e60"
) &
EXP_PID60=$!
for ((i=0; i<60; i++)); do
  shopt -s nullglob
  sync_files=("$p60/apex/apexlang/."*.bak.sync)
  shopt -u nullglob
  [ "${#sync_files[@]}" -gt 0 ] && break
  sleep 0.05
done
kill -TERM "$EXP_PID60" 2>/dev/null || true
pkill -P "$EXP_PID60" 2>/dev/null || true
wait "$EXP_PID60" 2>/dev/null
rc60=$?
diff_p60=0
diff -r "$snapshot_p60" "$p60/apex/apexlang/app60" >/dev/null 2>&1 || diff_p60=1
assert_test "TC-60" "Signal Safety: SIGTERM after backup restores target and exits 143" 143 "$rc60" \
  '[ "$diff_p60" -eq 0 ] && [ ! -d "$p60/tmp/export/app60.lock" ]'

echo "================================================================"
echo " Results:"
echo "   Total tests run   : $TESTS_RUN"
echo "   Passed            : $TESTS_PASSED"
echo "   Failed            : $TESTS_FAILED"
echo "   Skipped           : $TESTS_SKIPPED"
echo "================================================================"

if [ "$TESTS_FAILED" -eq 0 ]; then
  echo "SUCCESS: all WP-03 / SCR-003 hermetic tests passed."
  exit 0
else
  echo "FAILURE: $TESTS_FAILED test(s) failed."
  exit 1
fi
