#!/usr/bin/env bash
# test_validate_runner.sh — Hermetic unit tests for scripts/validate.sh (WP-04 / SCR-004)
#
# Covers:
# - VAL-01..VAL-13 (CLI validation, public resolver integration, F-01 constrained
#   --snapshot grammar & lock linkage, P-03 strict flat-JSON metadata validation
#   including duplicate/unknown keys & NUL bytes, symlink rejection, missing SQLcl,
#   F-04 stdout/stderr credential suppression, and clean validation success).
#
# Hermetic design:
# - All tests execute in isolated synthetic workspaces under mktemp.
# - Mock `sql` binary intercepts all SQLcl calls; zero real SQLcl/Oracle access.
# - Zero developer-local configuration or credentials accessed.

set -uo pipefail

ROOT="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"

TESTS_RUN=0
TESTS_PASSED=0
TESTS_FAILED=0
TESTS_SKIPPED=0

TEST_TMP="$(mktemp -d -t apex_test_val_XXXXXX 2>/dev/null)"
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
# Fixture Builder: creates an isolated synthetic project with mock sql
# -----------------------------------------------------------------------------
create_val_project() {
  local tag="$1" app_name="${2:-test}" app_id="${3:-100}" meta_id="${4:-100}"
  local p="$TEST_TMP/proj_$tag"
  rm -rf "$p"
  mkdir -p "$p/scripts" "$p/bin" "$p/apex/apexlang" "$p/tmp/export" "$p/tmp/import"

  cp "$ROOT/scripts/env.sh" "$ROOT/scripts/resolve_app_dir.sh" "$ROOT/scripts/validate.sh" "$p/scripts/"
  chmod +x "$p/scripts/"*.sh

  cat > "$p/scripts/env.local.sh" <<ENVAL
SQLCL_CONNECTION="syn_secret_user/Sup3rS3cretP@ss@dbhost:1521/FREEPDB1"
APEX_WORKSPACE="SYN_WS"
APEX_APP_ID="$app_id"
ENVAL

  if [ -n "$app_name" ]; then
    mkdir -p "$p/apex/apexlang/$app_name/deployments" "$p/apex/apexlang/$app_name/pages"
    cat > "$p/apex/apexlang/$app_name/application.apx" <<'APXEOF'
app TEST (
    name: test
)
APXEOF
    cat > "$p/apex/apexlang/$app_name/deployments/default.json" <<JSONEOF
{
  "app": {
    "id": $meta_id
  }
}
JSONEOF
  fi

  cat > "$p/bin/sql" <<'SQLEOF'
#!/usr/bin/env bash
cat >> "${SQL_STDIN_LOG:-/dev/null}"
echo "CALLED $*" >> "${SQL_CALL_LOG:-/dev/null}"
echo "STDOUT_SECRET: syn_secret_user/Sup3rS3cretP@ss@dbhost:1521/FREEPDB1"
echo "STDERR_SECRET: syn_secret_user/Sup3rS3cretP@ss@dbhost:1521/FREEPDB1" >&2
exit "${MOCK_SQL_RC:-0}"
SQLEOF
  chmod +x "$p/bin/sql"

  printf '%s\n' "$p"
}

populate_valid_snapshot_fixture() {
  local p="$1" target_name="${2:-test}" op_suffix="${3:-run_AbCd12}" app_id="${4:-100}"
  local op_id="${target_name}.${op_suffix}"
  local op_dir="$p/tmp/import/$op_id"
  local snap_dir="$op_dir/frozen_source"
  local lock_dir="$p/tmp/export/${target_name}.lock"

  mkdir -p "$snap_dir/deployments" "$lock_dir"
  cat > "$snap_dir/application.apx" <<'APXEOF'
app TEST (
    name: test
)
APXEOF
  cat > "$snap_dir/deployments/default.json" <<JSONEOF
{
  "app": {
    "id": $app_id
  }
}
JSONEOF

  cat > "$op_dir/control.json" <<CTRLEOF
{"op_id": "$op_id", "target_name": "$target_name", "app_id": "$app_id", "operation": "import", "pinned_commit": "0123456789abcdef0123456789abcdef01234567", "expected_tree_oid": "89abcdef0123456789abcdef0123456789abcdef", "snapshot_digest": "fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210", "pid": 12345, "state": "SOURCE_MATERIALIZED", "created_at": "2026-10-16T03:00:00Z"}
CTRLEOF

  cat > "$lock_dir/owner.json" <<OWNEOF
{"op_id": "$op_id", "target_name": "$target_name", "operation": "import", "pid": 12345, "created_at": "2026-10-16T03:00:00Z"}
OWNEOF

  printf '%s\n' "$snap_dir"
}

run_val() {
  local p="$1"
  shift
  CURRENT_OUT="$TEST_TMP/val_out_$$_${TESTS_RUN}.log"
  CURRENT_CALL_LOG="$TEST_TMP/val_calls_$$_${TESTS_RUN}.log"
  CURRENT_STDIN_LOG="$TEST_TMP/val_stdin_$$_${TESTS_RUN}.log"
  rm -f "$CURRENT_OUT" "$CURRENT_CALL_LOG" "$CURRENT_STDIN_LOG"
  (
    export PATH="$p/bin:$PATH"
    hash -r
    export SQL_CALL_LOG="$CURRENT_CALL_LOG"
    export SQL_STDIN_LOG="$CURRENT_STDIN_LOG"
    unset APEX_APP_DIR
    bash "$p/scripts/validate.sh" "$@" >"$CURRENT_OUT" 2>&1
  )
  return $?
}

echo "================================================================"
echo " WP-04 / SCR-004 — Hermetic Unit Tests: scripts/validate.sh"
echo "================================================================"

# -----------------------------------------------------------------------------
# VAL-01: Extra positional argument rejected
# -----------------------------------------------------------------------------
p="$(create_val_project val01)"
run_val "$p" "test" "extra_arg"
rc=$?
assert_test "VAL-01" "Reject extra positional argument before SQLcl" 1 "$rc" \
  'grep -Fq "at most one argument" "$CURRENT_OUT" && [ ! -f "$CURRENT_CALL_LOG" ]'

# -----------------------------------------------------------------------------
# VAL-02: Unsupported flags and malformed --snapshot argument counts rejected
# -----------------------------------------------------------------------------
p="$(create_val_project val02)"
run_val "$p" "--force"
rc1=$?
run_val "$p" "--snapshot"
rc2=$?
run_val "$p" "--snapshot" "$p/tmp/import/test.run_AbCd12/frozen_source" "extra"
rc3=$?
val02_ok=1
if [ "$rc1" -eq 0 ] || [ "$rc2" -eq 0 ] || [ "$rc3" -eq 0 ] || [ -f "$CURRENT_CALL_LOG" ]; then
  val02_ok=0
fi
assert_test "VAL-02" "Reject unsupported flags and invalid --snapshot arg counts" 1 "$val02_ok"

# -----------------------------------------------------------------------------
# VAL-03: Missing public target directory rejected
# -----------------------------------------------------------------------------
p="$(create_val_project val03)"
run_val "$p" "nonexistent_target"
rc=$?
assert_test "VAL-03" "Reject missing target directory in public mode" 1 "$rc" \
  'grep -Fq "not found" "$CURRENT_OUT" && [ ! -f "$CURRENT_CALL_LOG" ]'

# -----------------------------------------------------------------------------
# VAL-04: Public target identity mismatch rejected before SQLcl
# -----------------------------------------------------------------------------
p="$(create_val_project val04 test 100 999)"
run_val "$p" "test"
rc=$?
assert_test "VAL-04" "Reject application identity mismatch in public mode" 1 "$rc" \
  'grep -Fq "identity mismatch" "$CURRENT_OUT" && [ ! -f "$CURRENT_CALL_LOG" ]'

# -----------------------------------------------------------------------------
# VAL-05: Symlinked target directory and internal symlinks rejected
# -----------------------------------------------------------------------------
p="$(create_val_project val05)"
ln -s "$p/apex/apexlang/test/application.apx" "$p/apex/apexlang/test/pages/symlink_page.apx"
run_val "$p" "test"
rc_inner=$?
rm -f "$p/apex/apexlang/test/pages/symlink_page.apx"
ln -s "$p/apex/apexlang/test" "$p/apex/apexlang/sym_app"
run_val "$p" "sym_app"
rc_outer=$?
assert_test "VAL-05" "Reject symlinked target directory and internal symlinks" 1 "$rc_inner" \
  '[ "$rc_outer" -eq 1 ] && [ ! -f "$CURRENT_CALL_LOG" ]'

# -----------------------------------------------------------------------------
# VAL-06: F-01 Snapshot path escaping tmp/import/ or invalid OP_ID grammar rejected
# -----------------------------------------------------------------------------
p="$(create_val_project val06)"
snap_valid="$(populate_valid_snapshot_fixture "$p" "test" "run_AbCd12" "100")"
# 6a: Point --snapshot at public apex/apexlang/test directory
run_val "$p" "--snapshot" "$p/apex/apexlang/test"
rc_6a=$?
# 6b: Point --snapshot at wrong leaf name inside tmp/import/<OP_ID>/other_dir
mkdir -p "$p/tmp/import/test.run_AbCd12/other_dir"
cp -R "$snap_valid/"* "$p/tmp/import/test.run_AbCd12/other_dir/"
run_val "$p" "--snapshot" "$p/tmp/import/test.run_AbCd12/other_dir"
rc_6b=$?
# 6c: Invalid OP_ID directory grammar (missing .run_XXXXXX)
mkdir -p "$p/tmp/import/bad_op_id/frozen_source"
run_val "$p" "--snapshot" "$p/tmp/import/bad_op_id/frozen_source"
rc_6c=$?
assert_test "VAL-06" "Reject --snapshot outside tmp/import/<OP_ID>/frozen_source grammar" 1 "$rc_6a" \
  '[ "$rc_6b" -eq 1 ] && [ "$rc_6c" -eq 1 ] && [ ! -f "$CURRENT_CALL_LOG" ]'

# -----------------------------------------------------------------------------
# VAL-07: F-01 Snapshot rejected when control.json or active lock is missing/foreign/RECOVERY_REQUIRED
# -----------------------------------------------------------------------------
p="$(create_val_project val07)"
snap="$(populate_valid_snapshot_fixture "$p" "test" "run_AbCd12" "100")"
# 7a: Foreign lock owner
cat > "$p/tmp/export/test.lock/owner.json" <<'EOF'
{"op_id": "test.run_FOREIGN", "target_name": "test", "operation": "import", "pid": 12345, "created_at": "2026-10-16T03:00:00Z"}
EOF
run_val "$p" "--snapshot" "$snap"
rc_7a=$?
# 7b: RECOVERY_REQUIRED latch present on lock
snap="$(populate_valid_snapshot_fixture "$p" "test" "run_AbCd12" "100")"
echo "RECOVERY_REQUIRED" > "$p/tmp/export/test.lock/RECOVERY_REQUIRED"
run_val "$p" "--snapshot" "$snap"
rc_7b=$?
# 7c: Missing control.json
rm -f "$p/tmp/export/test.lock/RECOVERY_REQUIRED"
rm -f "$p/tmp/import/test.run_AbCd12/control.json"
run_val "$p" "--snapshot" "$snap"
rc_7c=$?
assert_test "VAL-07" "Reject --snapshot when control.json or lock ownership is missing/foreign/latched" 1 "$rc_7a" \
  '[ "$rc_7b" -eq 1 ] && [ "$rc_7c" -eq 1 ] && [ ! -f "$CURRENT_CALL_LOG" ]'

# -----------------------------------------------------------------------------
# VAL-08: F-01 Snapshot containing internal symlink rejected
# -----------------------------------------------------------------------------
p="$(create_val_project val08)"
snap="$(populate_valid_snapshot_fixture "$p" "test" "run_AbCd12" "100")"
ln -s "$snap/application.apx" "$snap/evil_link.apx"
run_val "$p" "--snapshot" "$snap"
rc=$?
assert_test "VAL-08" "Reject --snapshot containing internal symbolic link" 1 "$rc" \
  '[ ! -f "$CURRENT_CALL_LOG" ]'

# -----------------------------------------------------------------------------
# VAL-09: Valid --snapshot with matching control.json and lock succeeds
# -----------------------------------------------------------------------------
p="$(create_val_project val09)"
snap="$(populate_valid_snapshot_fixture "$p" "test" "run_AbCd12" "100")"
run_val "$p" "--snapshot" "$snap"
rc=$?
assert_test "VAL-09" "Accept valid lock-bound --snapshot and invoke SQLcl validate" 0 "$rc" \
  '[ -f "$CURRENT_CALL_LOG" ] && grep -Fq "apex validate -input \"$snap\"" "$CURRENT_STDIN_LOG"'

# -----------------------------------------------------------------------------
# VAL-10: Missing SQLcl binary in PATH fails closed
# -----------------------------------------------------------------------------
p="$(create_val_project val10)"
rm -f "$p/bin/sql"
(
  export PATH="/usr/bin:/bin"
  bash "$p/scripts/validate.sh" "test" >"$TEST_TMP/val10.out" 2>&1
)
rc=$?
assert_test "VAL-10" "Fail closed when sql executable is unavailable" 1 "$rc" \
  'grep -Fq "not found in PATH" "$TEST_TMP/val10.out"'

# -----------------------------------------------------------------------------
# VAL-11: F-04 SQLcl failure suppresses stdout/stderr secrets and fails closed
# -----------------------------------------------------------------------------
p="$(create_val_project val11)"
MOCK_SQL_RC=2 run_val "$p" "test"
rc=$?
assert_test "VAL-11" "Suppress SQLcl stdout/stderr secrets and fail closed on nonzero exit" 1 "$rc" \
  '! grep -Fq "Sup3rS3cretP@ss" "$CURRENT_OUT" && ! grep -Fq "syn_secret_user" "$CURRENT_OUT" && grep -Fq "Output withheld to protect connection secrets" "$CURRENT_OUT"'

# -----------------------------------------------------------------------------
# VAL-12: Public mode validation succeeds cleanly without secrets in output
# -----------------------------------------------------------------------------
p="$(create_val_project val12)"
run_val "$p" "test"
rc=$?
assert_test "VAL-12" "Public mode validation succeeds with verified identity and secret suppression" 0 "$rc" \
  'grep -Fq "Validation succeeded" "$CURRENT_OUT" && ! grep -Fq "Sup3rS3cretP@ss" "$CURRENT_OUT" && [ -f "$CURRENT_CALL_LOG" ]'

# -----------------------------------------------------------------------------
# VAL-13: P-03 Strict flat-JSON metadata validation (duplicate keys, unknown keys, NUL bytes, symlinked metadata)
# -----------------------------------------------------------------------------
p="$(create_val_project val13)"
snap="$(populate_valid_snapshot_fixture "$p" "test" "run_AbCd12" "100")"
# 13a: Duplicate key in control.json
cat > "$p/tmp/import/test.run_AbCd12/control.json" <<'EOF'
{"op_id": "test.run_AbCd12", "op_id": "test.run_AbCd12", "target_name": "test", "app_id": "100", "operation": "import", "pinned_commit": "0123456789abcdef0123456789abcdef01234567", "expected_tree_oid": "89abcdef0123456789abcdef0123456789abcdef", "snapshot_digest": "fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210", "pid": 12345, "state": "SOURCE_MATERIALIZED", "created_at": "2026-10-16T03:00:00Z"}
EOF
run_val "$p" "--snapshot" "$snap"
rc_13a=$?

# 13b: Duplicate key in owner.json
snap="$(populate_valid_snapshot_fixture "$p" "test" "run_AbCd12" "100")"
cat > "$p/tmp/export/test.lock/owner.json" <<'EOF'
{"op_id": "test.run_AbCd12", "target_name": "test", "target_name": "other", "operation": "import", "pid": 12345, "created_at": "2026-10-16T03:00:00Z"}
EOF
run_val "$p" "--snapshot" "$snap"
rc_13b=$?

# 13c: Unknown key in owner.json
snap="$(populate_valid_snapshot_fixture "$p" "test" "run_AbCd12" "100")"
cat > "$p/tmp/export/test.lock/owner.json" <<'EOF'
{"op_id": "test.run_AbCd12", "target_name": "test", "operation": "import", "pid": 12345, "created_at": "2026-10-16T03:00:00Z", "extra_key": "bad"}
EOF
run_val "$p" "--snapshot" "$snap"
rc_13c=$?

# 13d: Embedded NUL byte in owner.json
snap="$(populate_valid_snapshot_fixture "$p" "test" "run_AbCd12" "100")"
printf '{"op_id": "test.run_AbCd12", "target_name": "test", "operation": "import", "pid": 12345, "created_at": "2026\0"}\n' > "$p/tmp/export/test.lock/owner.json"
run_val "$p" "--snapshot" "$snap"
rc_13d=$?

# 13e: Symlinked owner.json
snap="$(populate_valid_snapshot_fixture "$p" "test" "run_AbCd12" "100")"
mv "$p/tmp/export/test.lock/owner.json" "$p/tmp/export/test.lock/owner_real.json"
ln -s "$p/tmp/export/test.lock/owner_real.json" "$p/tmp/export/test.lock/owner.json"
run_val "$p" "--snapshot" "$snap"
rc_13e=$?

assert_test "VAL-13" "Reject duplicate keys, unknown keys, NUL bytes, and symlinked metadata in P-03 parser" 1 "$rc_13a" \
  '[ "$rc_13b" -eq 1 ] && [ "$rc_13c" -eq 1 ] && [ "$rc_13d" -eq 1 ] && [ "$rc_13e" -eq 1 ] && [ ! -f "$CURRENT_CALL_LOG" ]'

echo "================================================================"
echo " Results:"
echo "   Total tests run : $TESTS_RUN"
echo "   Passed          : $TESTS_PASSED"
echo "   Failed          : $TESTS_FAILED"
echo "   Skipped         : $TESTS_SKIPPED"
echo "================================================================"

if [ "$TESTS_FAILED" -ne 0 ]; then
  exit 1
fi
exit 0
