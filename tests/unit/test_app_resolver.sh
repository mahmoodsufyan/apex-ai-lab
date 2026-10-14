#!/usr/bin/env bash
# test_app_resolver.sh - Hermetic test suite for APEX path resolution and
# deployment identity safety (WP-02 / SCR-002, remediations R1 and R2).
#
# Hermetic design:
# - Unit tests (resolver, structural identity validator) run against synthetic
#   fixture directories under a private mktemp tree, or read the real APEX
#   artifacts read-only. They never need local configuration.
# - Caller integration tests (validate.sh / import.sh) run COPIES of the real
#   scripts staged into a synthetic project tree, with a synthetic declarative
#   env.local.sh, a stubbed `sql` whose resolution is proven before each run,
#   and test-owned call logs. The real repository root is never used as a
#   fixture, and no real developer-local configuration is ever accessed.
# - Cleanup removes only the private temporary tree.
# Never connects to Oracle, never runs real SQLcl.

set -uo pipefail

ROOT="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
source "$ROOT/scripts/resolve_app_dir.sh"

# Neutralize ambient process state that could influence resolution or
# identity checks; every test below sets what it needs explicitly.
unset APEX_APP_DIR 2>/dev/null || true
unset RESOLVED_APP_DIR 2>/dev/null || true
unset VERIFIED_APP_ID 2>/dev/null || true

TESTS_RUN=0
TESTS_PASSED=0
TESTS_FAILED=0
TESTS_SKIPPED=0
TESTS_MANDATORY_SKIPPED=0

TEST_TMP=$(mktemp -d -t apex_test_res_XXXXXX 2>/dev/null)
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
    echo "  FAIL [$test_id] $description - expected exit code $expected_rc but got $actual_rc"
    ok=0
  fi

  if [ -n "$state_check" ]; then
    if ! eval "$state_check"; then
      echo "  FAIL [$test_id] $description - state check failed: $state_check"
      ok=0
    fi
  fi

  if [ $ok -eq 1 ]; then
    echo "  PASS [$test_id] $description"
    TESTS_PASSED=$((TESTS_PASSED + 1))
  else
    echo "  FAIL [$test_id] $description (failed)"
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

echo "================================================================"
echo " Running WP-02 / SCR-002 hermetic tests (R2)"
echo "================================================================"

# -----------------------------------------------------------------------------
# HDR-01: Harness hygiene guard. The suite must not reference the real
# developer-local configuration path and must not contain hide/restore logic.
# (Patterns are assembled without literals so this guard cannot match itself.)
# -----------------------------------------------------------------------------
SELF_FILE="${BASH_SOURCE[0]}"
hdr_bad1='scripts/env.local.sh'
hdr_t1='R1_'; hdr_t1+='ENVLOCAL'
hdr_t2='hide_'; hdr_t2+='envlocal'
hdr_t3='restore_'; hdr_t3+='envlocal'
rc_hdr01=0
if grep -Fq "\$ROOT/$hdr_bad1" "$SELF_FILE"; then
  echo "  (HDR-01: real local-config path referenced)"
  rc_hdr01=1
fi
if grep -Fq "$hdr_t1" "$SELF_FILE"; then
  echo "  (HDR-01: local-config backup variable present)"
  rc_hdr01=1
fi
if grep -Fq "$hdr_t2" "$SELF_FILE" || grep -Fq "$hdr_t3" "$SELF_FILE"; then
  echo "  (HDR-01: hide/restore helper present)"
  rc_hdr01=1
fi
if [ "$(grep -c '^trap ' "$SELF_FILE")" != "1" ]; then
  echo "  (HDR-01: unexpected trap configuration)"
  rc_hdr01=1
fi
assert_test "HDR-01" "Harness never touches real developer-local configuration" 0 "$rc_hdr01"

# -----------------------------------------------------------------------------
# WP02-01: Existing canonical application layout resolves correctly
# -----------------------------------------------------------------------------
# Canonical layout in real repository has apex/apexlang/test/application.apx
out_wp01="$(resolve_apex_app_dir "$ROOT" 2>/dev/null)"
rc_wp01=$?
assert_test "WP02-01" "Existing canonical application layout resolves correctly" 0 "$rc_wp01" \
  '[ -n "$out_wp01" ] && [ -d "$out_wp01" ] && [ -f "$out_wp01/application.apx" ] && case "$out_wp01" in */apex/apexlang/test) true ;; *) false ;; esac'

# -----------------------------------------------------------------------------
# WP02-02: Missing application directory fails closed
# -----------------------------------------------------------------------------
# Fixture with base apex/apexlang existing but containing 0 applications
f_wp02="$TEST_TMP/fixture_wp02"
mkdir -p "$f_wp02/apex/apexlang"
err_wp02="$TEST_TMP/err_wp02.log"
out_wp02="$(resolve_apex_app_dir "$f_wp02" 2>"$err_wp02")"
rc_wp02=$?
assert_test "WP02-02" "Missing application directory fails closed" 1 "$rc_wp02" \
  '[ -z "$out_wp02" ] && grep -Fq "No APEX application found" "$err_wp02"'

# -----------------------------------------------------------------------------
# WP02-03: Valid nested application directory resolves correctly
# -----------------------------------------------------------------------------
# Fixture with nested application directory
f_wp03="$TEST_TMP/fixture_wp03"
mkdir -p "$f_wp03/apex/apexlang/nested_app"
touch "$f_wp03/apex/apexlang/nested_app/application.apx"
out_wp03="$(resolve_apex_app_dir "$f_wp03" 2>/dev/null)"
rc_wp03=$?
assert_test "WP02-03" "Valid nested application directory resolves correctly" 0 "$rc_wp03" \
  '[ -d "$out_wp03" ] && case "$out_wp03" in */apex/apexlang/nested_app) true ;; *) false ;; esac'

# -----------------------------------------------------------------------------
# WP02-04: Wrong parent directory is not accepted as an application
# -----------------------------------------------------------------------------
# Explicitly passing the parent export root (apex/apexlang) without application.apx fails
err_wp04="$TEST_TMP/err_wp04.log"
out_wp04="$(resolve_apex_app_dir "$ROOT" "apex/apexlang" 2>"$err_wp04")"
rc_wp04=$?
assert_test "WP02-04" "Wrong parent directory is not accepted as an application" 1 "$rc_wp04" \
  '[ -z "$out_wp04" ] && grep -Fq "ERROR [SCR-002]" "$err_wp04"'

# -----------------------------------------------------------------------------
# WP02-05: Multiple candidate directories cause explicit failure
# -----------------------------------------------------------------------------
# Fixture containing multiple distinct applications under apex/apexlang
f_wp05="$TEST_TMP/fixture_wp05"
mkdir -p "$f_wp05/apex/apexlang/app_alpha" "$f_wp05/apex/apexlang/app_beta"
touch "$f_wp05/apex/apexlang/app_alpha/application.apx"
touch "$f_wp05/apex/apexlang/app_beta/application.apx"
err_wp05="$TEST_TMP/err_wp05.log"
out_wp05="$(resolve_apex_app_dir "$f_wp05" 2>"$err_wp05")"
rc_wp05=$?
assert_test "WP02-05" "Multiple candidate directories cause explicit failure" 1 "$rc_wp05" \
  '[ -z "$out_wp05" ] && grep -Fq "Multiple candidate APEX applications found" "$err_wp05"'

# -----------------------------------------------------------------------------
# WP02-06: Repository path containing spaces works
# -----------------------------------------------------------------------------
f_wp06="$TEST_TMP/fixture path with spaces/my repo"
mkdir -p "$f_wp06/apex/apexlang/app_test"
touch "$f_wp06/apex/apexlang/app_test/application.apx"
out_wp06="$(resolve_apex_app_dir "$f_wp06" 2>/dev/null)"
rc_wp06=$?
assert_test "WP02-06" "Repository path containing spaces works" 0 "$rc_wp06" \
  '[ -d "$out_wp06" ] && [ -f "$out_wp06/application.apx" ] && case "$out_wp06" in *"fixture path with spaces"*) true ;; *) false ;; esac'

# -----------------------------------------------------------------------------
# WP02-07: Path traversal or unsafe path input cannot escape the permitted root
# -----------------------------------------------------------------------------
f_wp07="$TEST_TMP/fixture_wp07"
mkdir -p "$f_wp07/apex/apexlang/app" "$f_wp07/external_secret"
touch "$f_wp07/apex/apexlang/app/application.apx"
touch "$f_wp07/external_secret/application.apx"

# Attempt 1: Path traversal with ..
err_wp07a="$TEST_TMP/err_wp07a.log"
out_wp07a="$(resolve_apex_app_dir "$f_wp07" "../../external_secret" 2>"$err_wp07a")"
rc_wp07a=$?

# Attempt 2: Absolute path escape
err_wp07b="$TEST_TMP/err_wp07b.log"
out_wp07b="$(resolve_apex_app_dir "$f_wp07" "$f_wp07/external_secret" 2>"$err_wp07b")"
rc_wp07b=$?

rc_wp07=0
if [ "$rc_wp07a" -ne 1 ] || [ "$rc_wp07b" -ne 1 ]; then rc_wp07=1; fi
assert_test "WP02-07" "Path traversal or unsafe path input cannot escape the permitted root" 0 "$rc_wp07" \
  '[ -z "$out_wp07a" ] && [ -z "$out_wp07b" ] && grep -Fq "escapes permitted APEX root" "$err_wp07a" && grep -Fq "escapes permitted APEX root" "$err_wp07b"'

# -----------------------------------------------------------------------------
# WP02-08: Existing WP-01 loader compatibility is preserved
# -----------------------------------------------------------------------------
# Sourcing env.sh loads cleanly and load_declarative_env is functional
eval "$(sed -n '/^load_declarative_env() {/,/^}/p' "$ROOT/scripts/env.sh")"
f_wp08="$TEST_TMP/fixture_wp08_env.sh"
cat << 'EOF' > "$f_wp08"
SQLCL_CONNECTION="wp02_test_conn"
APEX_WORKSPACE="WP02_WS"
APEX_APP_ID="123"
EOF
SQLCL_CONNECTION="def" APEX_WORKSPACE="def" APEX_APP_ID="def"
load_declarative_env "$f_wp08" >/dev/null 2>&1
rc_wp08=$?
assert_test "WP02-08" "Existing WP-01 loader compatibility is preserved" 0 "$rc_wp08" \
  '[ "$SQLCL_CONNECTION" = "wp02_test_conn" ] && [ "$APEX_WORKSPACE" = "WP02_WS" ] && [ "$APEX_APP_ID" = "123" ]'

# =============================================================================
# Hermetic caller-integration fixture.
# new_project builds a synthetic project tree: verbatim copies of the four
# shipped scripts (byte-compared), a synthetic declarative env.local.sh, one
# synthetic APEX app, and a recording `sql` stub. run_caller executes a staged
# script with the stub proven as the effective `sql` (exit 42 on failure).
# =============================================================================
new_project() {
  local tag="$1" meta_content="$2" cfg_id="$3"
  local p="$TEST_TMP/proj_$tag"
  rm -rf "$p"
  mkdir -p "$p/scripts" "$p/bin" "$p/apex/apexlang/app1/deployments" || return 1
  cp "$ROOT/scripts/env.sh" "$ROOT/scripts/resolve_app_dir.sh" \
    "$ROOT/scripts/validate.sh" "$ROOT/scripts/import.sh" "$p/scripts/" || return 1
  local f
  for f in env.sh resolve_app_dir.sh validate.sh import.sh; do
    cmp -s "$ROOT/scripts/$f" "$p/scripts/$f" || return 1
  done
  cat > "$p/scripts/env.local.sh" <<SYNCFG
SQLCL_CONNECTION="wp02r2_synthetic_conn"
APEX_WORKSPACE="SYNWS"
APEX_APP_ID="$cfg_id"
SYNCFG
  touch "$p/apex/apexlang/app1/application.apx" || return 1
  printf '%s' "$meta_content" > "$p/apex/apexlang/app1/deployments/default.json" || return 1
  cat > "$p/bin/sql" <<'STUBEOF'
#!/usr/bin/env bash
echo "CALLED $*" >> "$SQL_CALL_LOG"
exit "${SQL_STUB_RC:-0}"
STUBEOF
  chmod +x "$p/bin/sql" || return 1
  printf '%s\n' "$p"
  return 0
}

run_caller() {
  local p="$1" script="$2" out="$3" clog="$4"
  shift 4
  rm -f "$clog"
  : > "$out" || return 1
  (
    export PATH="$p/bin:$PATH"
    hash -r
    if [ "$(command -v sql)" != "$p/bin/sql" ]; then
      echo "STUB-RESOLUTION-FAILED: $(command -v sql)" >>"$out" 2>&1
      exit 42
    fi
    export SQL_CALL_LOG="$clog"
    unset APEX_APP_DIR
    bash "$p/scripts/$script" "$@" </dev/null >"$out" 2>&1
  )
  return "$?"
}

# -----------------------------------------------------------------------------
# WP02-09: Validate script does not proceed after resolver failure (repaired).
# Hermetic: staged fixture, proven stub, stage-specific evidence required.
# -----------------------------------------------------------------------------
p_wp09="$(new_project wp09 '{"app": {"id": 100}}' 100)"
out_wp09="$TEST_TMP/out_wp09.log"
sql_log_wp09="$TEST_TMP/sql_call_wp09.log"
run_caller "$p_wp09" "validate.sh" "$out_wp09" "$sql_log_wp09" "nonexistent_application_path_12345"
rc_wp09=$?
rc_wp09_ok=0
if [ "$rc_wp09" -eq 42 ]; then
  echo "  (WP02-09 harness failure: stub resolution)"
  rc_wp09_ok=1
elif [ "$rc_wp09" -eq 0 ]; then
  rc_wp09_ok=1
else
  if grep -Fq "SCR-001" "$out_wp09" 2>/dev/null; then
    echo "  (WP02-09 false positive: configuration loader failed)"
    rc_wp09_ok=1
  fi
  if ! grep -Fq "not found" "$out_wp09" 2>/dev/null; then
    echo "  (WP02-09 missing resolver-specific evidence)"
    rc_wp09_ok=1
  fi
  if [ -f "$sql_log_wp09" ]; then rc_wp09_ok=1; fi
fi
if [ ! -d "$p_wp09/scripts" ]; then
  echo "  (WP02-09 fixture setup failed)"
  rc_wp09_ok=1
fi
assert_test "WP02-09" "Validate script does not proceed after resolver failure" 0 "$rc_wp09_ok"

# -----------------------------------------------------------------------------
# WP02-10: Import script does not proceed after resolver failure (repaired).
# -----------------------------------------------------------------------------
p_wp10="$(new_project wp10 '{"app": {"id": 100}}' 100)"
out_wp10="$TEST_TMP/out_wp10.log"
sql_log_wp10="$TEST_TMP/sql_call_wp10.log"
run_caller "$p_wp10" "import.sh" "$out_wp10" "$sql_log_wp10" "nonexistent_application_path_12345"
rc_wp10=$?
rc_wp10_ok=0
if [ "$rc_wp10" -eq 42 ]; then
  echo "  (WP02-10 harness failure: stub resolution)"
  rc_wp10_ok=1
elif [ "$rc_wp10" -eq 0 ]; then
  rc_wp10_ok=1
else
  if grep -Fq "SCR-001" "$out_wp10" 2>/dev/null; then
    echo "  (WP02-10 false positive: configuration loader failed)"
    rc_wp10_ok=1
  fi
  if ! grep -Fq "not found" "$out_wp10" 2>/dev/null; then
    echo "  (WP02-10 missing resolver-specific evidence)"
    rc_wp10_ok=1
  fi
  if [ -f "$sql_log_wp10" ]; then rc_wp10_ok=1; fi
fi
if [ ! -d "$p_wp10/scripts" ]; then
  echo "  (WP02-10 fixture setup failed)"
  rc_wp10_ok=1
fi
assert_test "WP02-10" "Import script does not proceed after resolver failure" 0 "$rc_wp10_ok"

# -----------------------------------------------------------------------------
# WP02-11: Resolver does not print secrets
# -----------------------------------------------------------------------------
secret_str="SECRET_SQLCL_PASSWORD_98765"
out_wp11_log="$TEST_TMP/secret_check.log"
(
  export SQLCL_CONNECTION="$secret_str"
  resolve_apex_app_dir "$ROOT" "../../invalid_path" >"$out_wp11_log" 2>&1
) || true
grep -Fq "$secret_str" "$out_wp11_log"
leak_rc=$?
# leak_rc must be 1 (grep found no match = no secret leaked)
assert_test "WP02-11" "Resolver does not print secrets" 1 "$leak_rc" \
  '! grep -Fq "$secret_str" "$out_wp11_log"'

# -----------------------------------------------------------------------------
# WP02-12: Explicit override with a valid input resolves unchanged (override path preserved)
# -----------------------------------------------------------------------------
# Test with explicit valid input "test"
out_wp12="$(resolve_apex_app_dir "$ROOT" "test" 2>/dev/null)"
rc_wp12=$?
assert_test "WP02-12" "Explicit override with a valid input resolves unchanged (override path preserved)" 0 "$rc_wp12" \
  '[ -d "$out_wp12" ] && [ -f "$out_wp12/application.apx" ] && case "$out_wp12" in */apex/apexlang/test) true ;; *) false ;; esac'

# =============================================================================
# JSON-R2 structural validation matrix (WP-02-R2 / SCR-002 Remediation A).
# Synthetic, nonsecret fixtures; direct structural validator exercise.
# =============================================================================
JSON_N=0
JSON_ERR=""
json_check() {
  JSON_N=$((JSON_N + 1))
  local d="$TEST_TMP/jsoncase_$JSON_N"
  rm -rf "$d"
  mkdir -p "$d/deployments" || return 2
  touch "$d/application.apx" || return 2
  printf '%s' "$1" > "$d/deployments/default.json" || return 2
  JSON_ERR="$TEST_TMP/json_err_$JSON_N.log"
  : > "$JSON_ERR" || return 2
  APEX_APP_ID="$2" verify_apex_app_identity "$d" 2>>"$JSON_ERR"
  return "$?"
}

# JSON-R2-01: Canonical document succeeds
json_check '{"app":{"id":100}}' "100"
rc_j01=$?
assert_test "JSON-R2-01" "Canonical identity document succeeds" 0 "$rc_j01" \
  '[ "$VERIFIED_APP_ID" = "100" ]'

# JSON-R2-02: Valid whitespace and multiline JSON succeeds
json_check "$(printf '{\n  "app" : {\n    "id" : 100\n  }\n}')" "100"
rc_j02=$?
assert_test "JSON-R2-02" "Valid whitespace and multiline JSON succeeds" 0 "$rc_j02" \
  '[ "$VERIFIED_APP_ID" = "100" ]'

# JSON-R2-03: Invalid trailing garbage fails
rc_j03=0
json_check '{"app":{"id":100}} trailing' "100"
if [ "$?" -eq 0 ]; then rc_j03=1; fi
if ! grep -Fq "trailing content" "$JSON_ERR" 2>/dev/null; then rc_j03=1; fi
json_check '{"app":{"id":100}} {"extra":1}' "100"
if [ "$?" -eq 0 ]; then rc_j03=1; fi
if ! grep -Fq "ERROR [SCR-002]" "$JSON_ERR" 2>/dev/null; then rc_j03=1; fi
assert_test "JSON-R2-03" "Invalid trailing garbage fails" 0 "$rc_j03"

# JSON-R2-04: Missing closing braces fails
rc_j04=0
json_check '{"app": {"id": 100}' "100"
if [ "$?" -eq 0 ]; then rc_j04=1; fi
if ! grep -Fq "ERROR [SCR-002]" "$JSON_ERR" 2>/dev/null; then rc_j04=1; fi
json_check '{"app": {"id": 100' "100"
if [ "$?" -eq 0 ]; then rc_j04=1; fi
if ! grep -Fq "ERROR [SCR-002]" "$JSON_ERR" 2>/dev/null; then rc_j04=1; fi
assert_test "JSON-R2-04" "Missing closing braces fails" 0 "$rc_j04"

# JSON-R2-05: Multiple JSON documents fail
rc_j05=0
json_check '{"app":{"id":100}}{"app":{"id":100}}' "100"
if [ "$?" -eq 0 ]; then rc_j05=1; fi
if ! grep -Fq "ERROR [SCR-002]" "$JSON_ERR" 2>/dev/null; then rc_j05=1; fi
json_check '{"app":{"id":100}} [1]' "100"
if [ "$?" -eq 0 ]; then rc_j05=1; fi
if ! grep -Fq "ERROR [SCR-002]" "$JSON_ERR" 2>/dev/null; then rc_j05=1; fi
assert_test "JSON-R2-05" "Multiple JSON documents fail" 0 "$rc_j05"

# JSON-R2-06: id in unrelated object fails
rc_j06=0
json_check '{"app":{"id":100},"other":{"id":100}}' "100"
if [ "$?" -eq 0 ]; then rc_j06=1; fi
if ! grep -Fq "ERROR [SCR-002]" "$JSON_ERR" 2>/dev/null; then rc_j06=1; fi
json_check '{"other":{"id":100},"app":{"id":100}}' "100"
if [ "$?" -eq 0 ]; then rc_j06=1; fi
if ! grep -Fq "ERROR [SCR-002]" "$JSON_ERR" 2>/dev/null; then rc_j06=1; fi
assert_test "JSON-R2-06" "id in unrelated object fails" 0 "$rc_j06"

# JSON-R2-07: Nested app under another object fails
rc_j07=0
json_check '{"wrap":{"app":{"id":100}}}' "100"
if [ "$?" -eq 0 ]; then rc_j07=1; fi
if ! grep -Fq "ERROR [SCR-002]" "$JSON_ERR" 2>/dev/null; then rc_j07=1; fi
json_check '{"a":{"b":{"app":{"id":100}}}}' "100"
if [ "$?" -eq 0 ]; then rc_j07=1; fi
if ! grep -Fq "ERROR [SCR-002]" "$JSON_ERR" 2>/dev/null; then rc_j07=1; fi
assert_test "JSON-R2-07" "Nested app under another object fails" 0 "$rc_j07"

# JSON-R2-08: Duplicate top-level app keys fail
rc_j08=0
json_check '{"app":{"id":100},"app":{"id":100}}' "100"
if [ "$?" -eq 0 ]; then rc_j08=1; fi
if ! grep -Fq "ERROR [SCR-002]" "$JSON_ERR" 2>/dev/null; then rc_j08=1; fi
json_check '{"app":{"id":100},"x":{"app":1}}' "100"
if [ "$?" -eq 0 ]; then rc_j08=1; fi
if ! grep -Fq "ERROR [SCR-002]" "$JSON_ERR" 2>/dev/null; then rc_j08=1; fi
assert_test "JSON-R2-08" "Duplicate top-level app keys fail" 0 "$rc_j08"

# JSON-R2-09: Duplicate direct app.id keys fail
json_check '{"app":{"id":100,"id":100}}' "100"
rc_j09=$?
assert_test "JSON-R2-09" "Duplicate direct app.id keys fail" 1 "$rc_j09" \
  'grep -Fq "ERROR [SCR-002]" "$JSON_ERR"'

# JSON-R2-10: Quoted string id fails
json_check '{"app":{"id":"100"}}' "100"
rc_j10=$?
assert_test "JSON-R2-10" "Quoted string id fails" 1 "$rc_j10" \
  'grep -Fq "ERROR [SCR-002]" "$JSON_ERR"'

# JSON-R2-11: Fractional or exponential ID fails
rc_j11=0
json_check '{"app":{"id":100.0}}' "100"
if [ "$?" -eq 0 ]; then rc_j11=1; fi
if ! grep -Fq "ERROR [SCR-002]" "$JSON_ERR" 2>/dev/null; then rc_j11=1; fi
json_check '{"app":{"id":1e2}}' "100"
if [ "$?" -eq 0 ]; then rc_j11=1; fi
if ! grep -Fq "ERROR [SCR-002]" "$JSON_ERR" 2>/dev/null; then rc_j11=1; fi
assert_test "JSON-R2-11" "Fractional or exponential ID fails" 0 "$rc_j11"

# JSON-R2-12: ID mismatch fails
json_check '{"app":{"id":200}}' "100"
rc_j12=$?
assert_test "JSON-R2-12" "ID mismatch fails" 1 "$rc_j12" \
  'grep -Fq "identity mismatch" "$JSON_ERR"'

# JSON-R2-13: Missing app.id fails
rc_j13=0
json_check '{"app":{}}' "100"
if [ "$?" -eq 0 ]; then rc_j13=1; fi
if ! grep -Fq "ERROR [SCR-002]" "$JSON_ERR" 2>/dev/null; then rc_j13=1; fi
json_check '{"other":1}' "100"
if [ "$?" -eq 0 ]; then rc_j13=1; fi
if ! grep -Fq "ERROR [SCR-002]" "$JSON_ERR" 2>/dev/null; then rc_j13=1; fi
assert_test "JSON-R2-13" "Missing app.id fails" 0 "$rc_j13"

# JSON-R2-14: Strings containing fake tokens cannot influence extraction
json_check '{"app":{"id":100},"note":"tokens \"id\": 999, \"app\": 1 inside string"}' "100"
rc_j14=$?
assert_test "JSON-R2-14" "Fake tokens inside strings are ignored" 0 "$rc_j14" \
  '[ "$VERIFIED_APP_ID" = "100" ]'

# JSON-R2-15: Extra unrelated properties are permitted per documented schema
json_check '{"app":{"id":100},"version":3,"tags":["a",1,true,null]}' "100"
rc_j15=$?
assert_test "JSON-R2-15" "Extra unrelated properties are permitted" 0 "$rc_j15" \
  '[ "$VERIFIED_APP_ID" = "100" ]'

# JSON-R2-16: Unicode-escaped key names are recognized consistently
# Contract: ASCII-range escapes decode before comparison, so escaped "app"/"id"
# spellings are the same keys (never silently misinterpreted).
rc_j16=0
j16_bs='\'
json_check '{"'"$j16_bs"'u0061pp":{"id":100}}' "100"
if [ "$?" -ne 0 ]; then rc_j16=1; fi
if [ "$VERIFIED_APP_ID" != "100" ]; then rc_j16=1; fi
json_check '{"app":{"'"$j16_bs"'u0069d":100}}' "100"
if [ "$?" -ne 0 ]; then rc_j16=1; fi
if [ "$VERIFIED_APP_ID" != "100" ]; then rc_j16=1; fi
assert_test "JSON-R2-16" "Unicode-escaped key names are recognized consistently" 0 "$rc_j16"

# JSON-R2-17: Invalid control characters fail
rc_j17=0
json_check "$(printf '{"app": {"id": 100}, "n": "a\tb"}')" "100"
if [ "$?" -eq 0 ]; then rc_j17=1; fi
if ! grep -Fq "ERROR [SCR-002]" "$JSON_ERR" 2>/dev/null; then rc_j17=1; fi
json_check "$(printf '{"app": {"id": 100}, "n": "a\nb"}')" "100"
if [ "$?" -eq 0 ]; then rc_j17=1; fi
if ! grep -Fq "ERROR [SCR-002]" "$JSON_ERR" 2>/dev/null; then rc_j17=1; fi
json_check "$(printf '{"app":\x0b{"id": 100}}')" "100"
if [ "$?" -eq 0 ]; then rc_j17=1; fi
if ! grep -Fq "ERROR [SCR-002]" "$JSON_ERR" 2>/dev/null; then rc_j17=1; fi
assert_test "JSON-R2-17" "Invalid control characters fail" 0 "$rc_j17"

# JSON-R2-18: Oversized metadata fails safely (8192-byte valid passes, 8193 fails)
f_r218="$TEST_TMP/fixture_r218"
mkdir -p "$f_r218/deployments"
touch "$f_r218/application.apx"
pad_ok="$(printf '%8161s' '')"
printf '{"app": {"id": 100}, "pad": "%s"}' "$pad_ok" > "$f_r218/deployments/default.json"
size_ok="$(wc -c < "$f_r218/deployments/default.json")"
size_ok="${size_ok//[[:space:]]/}"
rc_j18=0
if [ "$size_ok" != "8192" ]; then
  echo "  (JSON-R2-18 boundary precondition failed: size=$size_ok)"
  rc_j18=1
else
  if ! APEX_APP_ID="100" verify_apex_app_identity "$f_r218" 2>"$TEST_TMP/json_err_218a.log"; then
    echo "  (JSON-R2-18 exact-limit document unexpectedly rejected)"
    rc_j18=1
  fi
  printf '{"app": {"id": 100}, "pad": "%s!"}' "$pad_ok" > "$f_r218/deployments/default.json"
  if APEX_APP_ID="100" verify_apex_app_identity "$f_r218" 2>"$TEST_TMP/json_err_218b.log"; then
    echo "  (JSON-R2-18 oversized document unexpectedly accepted)"
    rc_j18=1
  elif ! grep -Fq "ERROR [SCR-002]" "$TEST_TMP/json_err_218b.log" 2>/dev/null; then
    echo "  (JSON-R2-18 oversized rejection missing diagnostic)"
    rc_j18=1
  fi
fi
assert_test "JSON-R2-18" "Oversized metadata fails safely" 0 "$rc_j18"

# JSON-R2-19: Empty or unreadable metadata fails
rc_j19=0
f_r219a="$TEST_TMP/fixture_r219a"
mkdir -p "$f_r219a/deployments"
touch "$f_r219a/application.apx"
: > "$f_r219a/deployments/default.json"
if APEX_APP_ID="100" verify_apex_app_identity "$f_r219a" 2>"$TEST_TMP/json_err_219a.log"; then
  echo "  (JSON-R2-19 empty document unexpectedly accepted)"
  rc_j19=1
elif ! grep -Fq "ERROR [SCR-002]" "$TEST_TMP/json_err_219a.log" 2>/dev/null; then
  rc_j19=1
fi
f_r219b="$TEST_TMP/fixture_r219b"
mkdir -p "$f_r219b/deployments"
touch "$f_r219b/application.apx"
printf '{"app": {"id": 100}}' > "$f_r219b/deployments/default.json"
chmod 000 "$f_r219b/deployments/default.json" 2>/dev/null || true
if [ -r "$f_r219b/deployments/default.json" ]; then
  TESTS_RUN=$((TESTS_RUN + 1))
  TESTS_SKIPPED=$((TESTS_SKIPPED + 1))
  echo "  SKIP [JSON-R2-19-unreadable] unreadable-file sub-case (permission bits not effective for this identity)"
else
  if APEX_APP_ID="100" verify_apex_app_identity "$f_r219b" 2>"$TEST_TMP/json_err_219b.log"; then
    echo "  (JSON-R2-19 unreadable document unexpectedly accepted)"
    rc_j19=1
  elif ! grep -Fq "ERROR [SCR-002]" "$TEST_TMP/json_err_219b.log" 2>/dev/null; then
    rc_j19=1
  fi
  chmod 644 "$f_r219b/deployments/default.json" 2>/dev/null || true
fi
assert_test "JSON-R2-19" "Empty or unreadable metadata fails" 0 "$rc_j19"

# JSON-R2-20: Numeric range limits are handled exactly
rc_j20=0
json_check '{"app":{"id":1}}' "1"
if [ "$?" -ne 0 ] || [ "$VERIFIED_APP_ID" != "1" ]; then
  echo "  (JSON-R2-20 minimum id rejected)"
  rc_j20=1
fi
json_check '{"app":{"id":9999999999}}' "9999999999"
if [ "$?" -ne 0 ] || [ "$VERIFIED_APP_ID" != "9999999999" ]; then
  echo "  (JSON-R2-20 maximum id rejected)"
  rc_j20=1
fi
json_check '{"app":{"id":10000000000}}' "10000000000"
if [ "$?" -eq 0 ]; then
  echo "  (JSON-R2-20 over-limit id accepted)"
  rc_j20=1
fi
json_check '{"app":{"id":0}}' "0"
if [ "$?" -eq 0 ]; then
  echo "  (JSON-R2-20 zero id accepted)"
  rc_j20=1
fi
assert_test "JSON-R2-20" "Numeric range limits are handled exactly" 0 "$rc_j20"

# =============================================================================
# META-R2 deployment metadata path safety (WP-02-R2 / SCR-002 Remediation B).
# =============================================================================

# META-R2-01: Symlinked deployment metadata is rejected
f_rmeta1="$TEST_TMP/fixture_rmeta1"
mkdir -p "$f_rmeta1/deployments" "$TEST_TMP/rmeta1_outside"
touch "$f_rmeta1/application.apx"
printf '{"app": {"id": 100}}' > "$TEST_TMP/rmeta1_outside/default.json"
if ln -s "$TEST_TMP/rmeta1_outside/default.json" "$f_rmeta1/deployments/default.json" 2>/dev/null \
  && [ -L "$f_rmeta1/deployments/default.json" ]; then
  err_rmeta1="$TEST_TMP/err_rmeta1.log"
  if APEX_APP_ID="100" verify_apex_app_identity "$f_rmeta1" 2>"$err_rmeta1"; then
    rc_rmeta1=1
  else
    rc_rmeta1=0
  fi
  assert_test "META-R2-01" "Symlinked deployment metadata is rejected" 0 "$rc_rmeta1" \
    'grep -Fq "must not be a symlink" "$err_rmeta1"'
else
  skip_test "META-R2-01" "Symlinked deployment metadata is rejected" "filesystem does not support symlinks"
fi

# META-R2-02: Non-regular deployment metadata is rejected
f_rmeta2="$TEST_TMP/fixture_rmeta2"
mkdir -p "$f_rmeta2/deployments/default.json"
touch "$f_rmeta2/application.apx"
err_rmeta2="$TEST_TMP/err_rmeta2.log"
if APEX_APP_ID="100" verify_apex_app_identity "$f_rmeta2" 2>"$err_rmeta2"; then
  rc_rmeta2=1
else
  rc_rmeta2=0
fi
assert_test "META-R2-02" "Non-regular deployment metadata is rejected" 0 "$rc_rmeta2" \
  'grep -Fq "readable regular file" "$err_rmeta2"'

# META-R2-03: Deployments directory symlinked outside is rejected
f_rmeta3="$TEST_TMP/fixture_rmeta3"
mkdir -p "$f_rmeta3" "$TEST_TMP/rmeta3_outside/deployments"
touch "$f_rmeta3/application.apx"
printf '{"app": {"id": 100}}' > "$TEST_TMP/rmeta3_outside/deployments/default.json"
if ln -s "$TEST_TMP/rmeta3_outside/deployments" "$f_rmeta3/deployments" 2>/dev/null \
  && [ -L "$f_rmeta3/deployments" ]; then
  err_rmeta3="$TEST_TMP/err_rmeta3.log"
  if APEX_APP_ID="100" verify_apex_app_identity "$f_rmeta3" 2>"$err_rmeta3"; then
    rc_rmeta3=1
  else
    rc_rmeta3=0
  fi
  assert_test "META-R2-03" "Deployments directory symlinked outside is rejected" 0 "$rc_rmeta3" \
    'grep -Fq "ERROR [SCR-002]" "$err_rmeta3"'
else
  skip_test "META-R2-03" "Deployments directory symlinked outside is rejected" "filesystem does not support symlinks"
fi

# META-R2-04: Canonical equivalent path inside the app directory is accepted
f_rmeta4="$TEST_TMP/fixture_rmeta4"
mkdir -p "$f_rmeta4/apex/apexlang/realapp/deployments"
touch "$f_rmeta4/apex/apexlang/realapp/application.apx"
printf '{"app": {"id": 100}}' > "$f_rmeta4/apex/apexlang/realapp/deployments/default.json"
err_rmeta4="$TEST_TMP/err_rmeta4.log"
if APEX_APP_ID="100" verify_apex_app_identity "$f_rmeta4/apex/../apex/apexlang/realapp" 2>"$err_rmeta4"; then
  rc_rmeta4=0
else
  rc_rmeta4=1
fi
assert_test "META-R2-04" "Canonical equivalent path inside the app directory is accepted" 0 "$rc_rmeta4"

# =============================================================================
# R1 identity safety gate tests, preserved on the hermetic harness.
# =============================================================================

R1_N=0
R1_DIR=""
R1_ERR=""

# Helper: resolve (auto-discovery when override is __AUTO__) then verify the
# deployment identity against the given APEX_APP_ID. Sets R1_DIR/R1_ERR.
# Returns the combined status without leaking APEX_APP_ID/APEX_APP_DIR.
r1_check() {
  local r_root="$1"
  local r_override="$2"
  local r_appid="$3"
  R1_N=$((R1_N + 1))
  R1_ERR="$TEST_TMP/r1_err_$R1_N.log"
  : > "$R1_ERR"
  R1_DIR=""
  local rc=0
  if [ "$r_override" = "__AUTO__" ]; then
    R1_DIR="$(APEX_APP_DIR= resolve_apex_app_dir "$r_root" 2>"$R1_ERR")"
    rc=$?
  else
    R1_DIR="$(APEX_APP_DIR= resolve_apex_app_dir "$r_root" "$r_override" 2>"$R1_ERR")"
    rc=$?
  fi
  if [ "$rc" -ne 0 ]; then
    R1_DIR=""
    return "$rc"
  fi
  APEX_APP_ID="$r_appid" verify_apex_app_identity "$R1_DIR" 2>>"$R1_ERR"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    R1_DIR=""
    return "$rc"
  fi
  return 0
}

# Helper: create a synthetic application with optional deployment identity.
# Spec is a JSON number (e.g. 100) or raw:<literal file content>.
# An empty spec means no deployments/default.json.
r1_mkapp() {
  local m_root="$1"
  local m_name="$2"
  local m_spec="${3:-}"
  mkdir -p "$m_root/apex/apexlang/$m_name"
  touch "$m_root/apex/apexlang/$m_name/application.apx"
  if [ -n "$m_spec" ]; then
    mkdir -p "$m_root/apex/apexlang/$m_name/deployments"
    case "$m_spec" in
      raw:*)
        printf '%s' "${m_spec#raw:}" > "$m_root/apex/apexlang/$m_name/deployments/default.json"
        ;;
      *)
        printf '{"app": {"id": %s}}' "$m_spec" > "$m_root/apex/apexlang/$m_name/deployments/default.json"
        ;;
    esac
  fi
}

# -----------------------------------------------------------------------------
# R1-01: Canonical app with matching identity resolves successfully
# -----------------------------------------------------------------------------
r1_check "$ROOT" "__AUTO__" "100"
rc_r101=$?
assert_test "R1-01" "Canonical app with matching identity resolves successfully" 0 "$rc_r101" \
  '[ -n "$R1_DIR" ] && [ -f "$R1_DIR/application.apx" ] && [ "$VERIFIED_APP_ID" = "100" ]'

# -----------------------------------------------------------------------------
# R1-02: Matching identity through explicit override succeeds
# -----------------------------------------------------------------------------
r1_check "$ROOT" "test" "100"
rc_r102=$?
assert_test "R1-02" "Matching identity through explicit override succeeds" 0 "$rc_r102" \
  '[ -n "$R1_DIR" ] && case "$R1_DIR" in */apex/apexlang/test) true ;; *) false ;; esac'

# -----------------------------------------------------------------------------
# R1-03: Matching identity through auto-discovery succeeds (synthetic fixture)
# -----------------------------------------------------------------------------
f_r103="$TEST_TMP/fixture_r103"
r1_mkapp "$f_r103" "solo_app" "100"
r1_check "$f_r103" "__AUTO__" "100"
rc_r103=$?
assert_test "R1-03" "Matching identity through auto-discovery succeeds" 0 "$rc_r103" \
  '[ -n "$R1_DIR" ] && case "$R1_DIR" in */apex/apexlang/solo_app) true ;; *) false ;; esac'

# -----------------------------------------------------------------------------
# R1-04: Override to app with different identity fails
# -----------------------------------------------------------------------------
f_r104="$TEST_TMP/fixture_r104"
r1_mkapp "$f_r104" "good_app" "100"
r1_mkapp "$f_r104" "other_app" "200"
r1_check "$f_r104" "other_app" "100"
rc_r104=$?
assert_test "R1-04" "Override to app with different identity fails" 1 "$rc_r104" \
  '[ -z "$R1_DIR" ] && grep -Fq "identity mismatch" "$R1_ERR"'

# -----------------------------------------------------------------------------
# R1-05: Unique automatically discovered app with different identity fails
# -----------------------------------------------------------------------------
f_r105="$TEST_TMP/fixture_r105"
r1_mkapp "$f_r105" "foreign_app" "200"
r1_check "$f_r105" "__AUTO__" "100"
rc_r105=$?
assert_test "R1-05" "Unique automatically discovered app with different identity fails" 1 "$rc_r105" \
  '[ -z "$R1_DIR" ] && grep -Fq "identity mismatch" "$R1_ERR"'

# -----------------------------------------------------------------------------
# R1-06: Missing required deployment identity fails closed
# -----------------------------------------------------------------------------
f_r106="$TEST_TMP/fixture_r106"
r1_mkapp "$f_r106" "nodeploy_app" ""
r1_check "$f_r106" "__AUTO__" "100"
rc_r106=$?
assert_test "R1-06" "Missing required deployment identity fails closed" 1 "$rc_r106" \
  '[ -z "$R1_DIR" ] && grep -Fq "deployment identity is missing" "$R1_ERR"'

# -----------------------------------------------------------------------------
# R1-07: Malformed metadata fails closed (5 variants, all must fail)
# -----------------------------------------------------------------------------
f_r107="$TEST_TMP/fixture_r107"
r1_mkapp "$f_r107" "bad_notjson" "raw:{not valid json"
r1_mkapp "$f_r107" "bad_noid" "raw:{\"app\": {}}"
r1_mkapp "$f_r107" "bad_stringid" "raw:{\"app\": {\"id\": \"100\"}}"
r1_mkapp "$f_r107" "bad_floatid" "raw:{\"app\": {\"id\": 100.0}}"
r1_mkapp "$f_r107" "bad_dupapp" "raw:{\"app\": {\"id\": 100}, \"app\": {\"id\": 100}}"
rc_r107=0
for bad_app in bad_notjson bad_noid bad_stringid bad_floatid bad_dupapp; do
  if r1_check "$f_r107" "$bad_app" "100"; then
    echo "  (R1-07 sub-case unexpectedly passed: $bad_app)"
    rc_r107=1
  else
    if ! grep -Fq "ERROR [SCR-002]" "$R1_ERR"; then
      echo "  (R1-07 sub-case missing SCR-002 diagnostic: $bad_app)"
      rc_r107=1
    fi
  fi
done
assert_test "R1-07" "Malformed metadata fails closed" 0 "$rc_r107"

# -----------------------------------------------------------------------------
# R1-08: Invalid configured APEX_APP_ID fails closed (7 variants)
# -----------------------------------------------------------------------------
rc_r108=0
if [ -z "${out_wp01:-}" ] || [ ! -d "$out_wp01" ]; then
  echo "  (R1-08 precondition failed: canonical app dir unavailable)"
  rc_r108=1
else
  for bad_id in "" "abc" "0" "00" "0100" "-5" "10000000000"; do
    if APEX_APP_ID="$bad_id" verify_apex_app_identity "$out_wp01" 2>"$TEST_TMP/r1_err_108.log"; then
      echo "  (R1-08 sub-case unexpectedly passed: APEX_APP_ID='$bad_id')"
      rc_r108=1
    else
      if ! grep -Fq "ERROR [SCR-002]" "$TEST_TMP/r1_err_108.log"; then
        echo "  (R1-08 sub-case missing SCR-002 diagnostic: APEX_APP_ID='$bad_id')"
        rc_r108=1
      fi
    fi
  done
fi
assert_test "R1-08" "Invalid configured APEX_APP_ID fails closed" 0 "$rc_r108"

# -----------------------------------------------------------------------------
# R1-09: APEX_APP_ID with valid but mismatched numeric identity fails
# -----------------------------------------------------------------------------
r1_check "$ROOT" "__AUTO__" "200"
rc_r109=$?
assert_test "R1-09" "APEX_APP_ID with valid but mismatched numeric identity fails" 1 "$rc_r109" \
  '[ -z "$R1_DIR" ] && grep -Fq "identity mismatch" "$R1_ERR"'

# -----------------------------------------------------------------------------
# R1-10: validate.sh aborts before SQLcl on identity mismatch (repaired).
# Hermetic staged fixture; stage-specific evidence; zero SQLcl calls.
# -----------------------------------------------------------------------------
p_r110="$(new_project r110 '{"app": {"id": 999}}' 100)"
out_r110="$TEST_TMP/out_r110.log"
sql_log_r110="$TEST_TMP/sql_call_r110.log"
run_caller "$p_r110" "validate.sh" "$out_r110" "$sql_log_r110" "app1"
rc_r110=$?
rc_r110_ok=0
if [ "$rc_r110" -eq 42 ]; then
  echo "  (R1-10 harness failure: stub resolution)"
  rc_r110_ok=1
elif [ "$rc_r110" -eq 0 ]; then
  rc_r110_ok=1
else
  if grep -Fq "SCR-001" "$out_r110" 2>/dev/null; then
    echo "  (R1-10 false positive: configuration loader failed)"
    rc_r110_ok=1
  fi
  if ! grep -Fq "identity mismatch" "$out_r110" 2>/dev/null; then
    echo "  (R1-10 missing identity-mismatch evidence)"
    rc_r110_ok=1
  fi
  if [ -f "$sql_log_r110" ]; then rc_r110_ok=1; fi
fi
if [ ! -d "$p_r110/scripts" ]; then
  echo "  (R1-10 fixture setup failed)"
  rc_r110_ok=1
fi
assert_test "R1-10" "validate.sh aborts before SQLcl on identity mismatch" 0 "$rc_r110_ok"

# -----------------------------------------------------------------------------
# R1-11: import.sh aborts before SQLcl on identity mismatch (repaired).
# Identity failure precedes the Git gate, so no repository is required.
# -----------------------------------------------------------------------------
p_r111="$(new_project r111 '{"app": {"id": 999}}' 100)"
out_r111="$TEST_TMP/out_r111.log"
sql_log_r111="$TEST_TMP/sql_call_r111.log"
run_caller "$p_r111" "import.sh" "$out_r111" "$sql_log_r111" "app1"
rc_r111=$?
rc_r111_ok=0
if [ "$rc_r111" -eq 42 ]; then
  echo "  (R1-11 harness failure: stub resolution)"
  rc_r111_ok=1
elif [ "$rc_r111" -eq 0 ]; then
  rc_r111_ok=1
else
  if grep -Fq "SCR-001" "$out_r111" 2>/dev/null; then
    echo "  (R1-11 false positive: configuration loader failed)"
    rc_r111_ok=1
  fi
  if ! grep -Fq "identity mismatch" "$out_r111" 2>/dev/null; then
    echo "  (R1-11 missing identity-mismatch evidence)"
    rc_r111_ok=1
  fi
  if [ -f "$sql_log_r111" ]; then rc_r111_ok=1; fi
fi
if [ ! -d "$p_r111/scripts" ]; then
  echo "  (R1-11 fixture setup failed)"
  rc_r111_ok=1
fi
assert_test "R1-11" "import.sh aborts before SQLcl on identity mismatch" 0 "$rc_r111_ok"

# -----------------------------------------------------------------------------
# R1-17: Extra positional arguments do not silently change selection (repaired).
# Argument rejection precedes configuration loading; stub is never called.
# -----------------------------------------------------------------------------
p_r117="$(new_project r117 '{"app": {"id": 100}}' 100)"
out_r117a="$TEST_TMP/out_r117a.log"
out_r117b="$TEST_TMP/out_r117b.log"
sql_log_r117a="$TEST_TMP/sql_call_r117a.log"
sql_log_r117b="$TEST_TMP/sql_call_r117b.log"
run_caller "$p_r117" "validate.sh" "$out_r117a" "$sql_log_r117a" "app1" "extra_arg"
rc_r117a=$?
run_caller "$p_r117" "import.sh" "$out_r117b" "$sql_log_r117b" "app1" "extra_arg"
rc_r117b=$?
rc_r117_ok=0
if [ "$rc_r117a" -eq 42 ] || [ "$rc_r117b" -eq 42 ]; then
  echo "  (R1-17 harness failure: stub resolution)"
  rc_r117_ok=1
else
  if [ "$rc_r117a" -eq 0 ] || [ "$rc_r117b" -eq 0 ]; then rc_r117_ok=1; fi
  if ! grep -Fq "at most one argument" "$out_r117a" 2>/dev/null; then rc_r117_ok=1; fi
  if ! grep -Fq "at most one argument" "$out_r117b" 2>/dev/null; then rc_r117_ok=1; fi
  if [ -f "$sql_log_r117a" ] || [ -f "$sql_log_r117b" ]; then rc_r117_ok=1; fi
fi
if [ ! -d "$p_r117/scripts" ]; then
  echo "  (R1-17 fixture setup failed)"
  rc_r117_ok=1
fi
assert_test "R1-17" "Extra positional arguments do not silently change selection" 0 "$rc_r117_ok"

# -----------------------------------------------------------------------------
# POS-01: Positive control - matching identity reaches SQLcl stub via validate.
# Proves configuration loading, resolution, and verification all succeed.
# -----------------------------------------------------------------------------
p_pos01="$(new_project pos01 '{"app": {"id": 100}}' 100)"
out_pos01="$TEST_TMP/out_pos01.log"
sql_log_pos01="$TEST_TMP/sql_call_pos01.log"
run_caller "$p_pos01" "validate.sh" "$out_pos01" "$sql_log_pos01" "app1"
rc_pos01=$?
rc_pos01_ok=0
if [ "$rc_pos01" -eq 42 ]; then
  echo "  (POS-01 harness failure: stub resolution)"
  rc_pos01_ok=1
elif [ "$rc_pos01" -ne 0 ]; then
  echo "  (POS-01 staged validate unexpectedly failed)"
  rc_pos01_ok=1
else
  if grep -Fq "SCR-001" "$out_pos01" 2>/dev/null; then
    echo "  (POS-01 configuration loader failed)"
    rc_pos01_ok=1
  fi
  if ! grep -Fq "verified" "$out_pos01" 2>/dev/null; then
    echo "  (POS-01 missing verification evidence)"
    rc_pos01_ok=1
  fi
  if ! grep -Fq "CALLED" "$sql_log_pos01" 2>/dev/null; then
    echo "  (POS-01 stub was not called)"
    rc_pos01_ok=1
  fi
fi
if [ ! -d "$p_pos01/scripts" ]; then
  echo "  (POS-01 fixture setup failed)"
  rc_pos01_ok=1
fi
assert_test "POS-01" "Matching identity reaches SQLcl stub via validate" 0 "$rc_pos01_ok"

# -----------------------------------------------------------------------------
# POS-02: Positive control - clean synthetic Git repo passes the import gate.
# Import reaches inner validation (one stub call), then cancels at the prompt.
# Local throwaway identity is used; no global Git configuration is touched.
# -----------------------------------------------------------------------------
p_pos02="$(new_project pos02 '{"app": {"id": 100}}' 100)"
out_pos02="$TEST_TMP/out_pos02.log"
sql_log_pos02="$TEST_TMP/sql_call_pos02.log"
rc_pos02_setup=0
if [ ! -d "$p_pos02/scripts" ]; then
  rc_pos02_setup=1
else
  git -C "$p_pos02" init -q 2>/dev/null || rc_pos02_setup=1
  git -C "$p_pos02" add -A 2>/dev/null || rc_pos02_setup=1
  git -C "$p_pos02" -c user.name=wp02r2 -c user.email=wp02r2@test.invalid commit -qm init 2>/dev/null || rc_pos02_setup=1
fi
rc_pos02_ok=0
if [ "$rc_pos02_setup" -ne 0 ]; then
  echo "  (POS-02 fixture Git setup failed)"
  rc_pos02_ok=1
else
  # Explicit non-IMPORT answer: read succeeds, the prompt cancels with exit 0.
  # (EOF stdin would make `read` itself fail under `set -e`; that is the
  # shipped caller behavior for non-interactive use, not a test path.)
  rm -f "$sql_log_pos02"
  : > "$out_pos02"
  (
    export PATH="$p_pos02/bin:$PATH"
    hash -r
    if [ "$(command -v sql)" != "$p_pos02/bin/sql" ]; then
      echo "STUB-RESOLUTION-FAILED" >>"$out_pos02" 2>&1
      exit 42
    fi
    export SQL_CALL_LOG="$sql_log_pos02"
    unset APEX_APP_DIR
    printf 'cancel\n' | bash "$p_pos02/scripts/import.sh" "app1" >"$out_pos02" 2>&1
  )
  rc_pos02=$?
  if [ "$rc_pos02" -eq 42 ]; then
    echo "  (POS-02 harness failure: stub resolution)"
    rc_pos02_ok=1
  elif [ "$rc_pos02" -ne 0 ]; then
    echo "  (POS-02 staged import unexpectedly failed with rc=$rc_pos02)"
    rc_pos02_ok=1
  else
    if grep -Fq "SCR-001" "$out_pos02" 2>/dev/null; then
      echo "  (POS-02 configuration loader failed)"
      rc_pos02_ok=1
    fi
    if ! grep -Fq "Git" "$out_pos02" 2>/dev/null; then
      echo "  (POS-02 missing Git gate evidence)"
      rc_pos02_ok=1
    fi
    calls_pos02=0
    if [ -f "$sql_log_pos02" ]; then
      calls_pos02=$(wc -l < "$sql_log_pos02" 2>/dev/null)
      calls_pos02="${calls_pos02//[[:space:]]/}"
    fi
    if [ "$calls_pos02" != "1" ]; then
      echo "  (POS-02 expected exactly one stub call, got ${calls_pos02:-0})"
      rc_pos02_ok=1
    fi
  fi
fi
assert_test "POS-02" "Clean synthetic Git repo passes the import gate" 0 "$rc_pos02_ok"

# -----------------------------------------------------------------------------
# R1-12: Multiple candidates remain ambiguous and fail
# -----------------------------------------------------------------------------
f_r112="$TEST_TMP/fixture_r112"
r1_mkapp "$f_r112" "app_alpha" "100"
r1_mkapp "$f_r112" "app_beta" "100"
err_r112="$TEST_TMP/err_r112.log"
out_r112="$(APEX_APP_DIR= resolve_apex_app_dir "$f_r112" 2>"$err_r112")"
rc_r112=$?
assert_test "R1-12" "Multiple candidates remain ambiguous and fail" 1 "$rc_r112" \
  '[ -z "$out_r112" ] && grep -Fq "Multiple candidate APEX applications found" "$err_r112"'

# -----------------------------------------------------------------------------
# R1-13: Path traversal and outside-root rejection remain intact
# -----------------------------------------------------------------------------
f_r113="$TEST_TMP/fixture_r113"
r1_mkapp "$f_r113" "good" "100"
mkdir -p "$f_r113/external_secret"
touch "$f_r113/external_secret/application.apx"
err_r113a="$TEST_TMP/err_r113a.log"
out_r113a="$(APEX_APP_DIR= resolve_apex_app_dir "$f_r113" "../../external_secret" 2>"$err_r113a")"
rc_r113a=$?
err_r113b="$TEST_TMP/err_r113b.log"
out_r113b="$(APEX_APP_DIR= resolve_apex_app_dir "$f_r113" "$f_r113/external_secret" 2>"$err_r113b")"
rc_r113b=$?
rc_r113=0
if [ "$rc_r113a" -ne 1 ] || [ "$rc_r113b" -ne 1 ]; then rc_r113=1; fi
assert_test "R1-13" "Path traversal and outside-root rejection remain intact" 0 "$rc_r113" \
  '[ -z "$out_r113a" ] && [ -z "$out_r113b" ] && grep -Fq "escapes permitted APEX root" "$err_r113a" && grep -Fq "escapes permitted APEX root" "$err_r113b"'

# -----------------------------------------------------------------------------
# R1-14: Paths with spaces remain supported by the resolver (with identity)
# -----------------------------------------------------------------------------
f_r114="$TEST_TMP/fixture path r114/my repo"
r1_mkapp "$f_r114" "app_test" "100"
r1_check "$f_r114" "__AUTO__" "100"
rc_r114=$?
assert_test "R1-14" "Paths with spaces remain supported by the resolver" 0 "$rc_r114" \
  '[ -n "$R1_DIR" ] && [ -f "$R1_DIR/application.apx" ] && case "$R1_DIR" in *"fixture path r114"*) true ;; *) false ;; esac'

# -----------------------------------------------------------------------------
# R1-15: WP-01 configuration loading remains intact
# -----------------------------------------------------------------------------
eval "$(sed -n '/^load_declarative_env() {/,/^}/p' "$ROOT/scripts/env.sh")"
f_r115="$TEST_TMP/fixture_r115_env.sh"
cat << 'CFGEOF' > "$f_r115"
SQLCL_CONNECTION="r1_check_conn"
APEX_WORKSPACE="R1_WS"
APEX_APP_ID="100"
CFGEOF
SQLCL_CONNECTION="def" APEX_WORKSPACE="def" APEX_APP_ID="def"
load_declarative_env "$f_r115" >/dev/null 2>&1
rc_r115=$?
assert_test "R1-15" "WP-01 configuration loading remains intact" 0 "$rc_r115" \
  '[ "$SQLCL_CONNECTION" = "r1_check_conn" ] && [ "$APEX_WORKSPACE" = "R1_WS" ] && [ "$APEX_APP_ID" = "100" ]'

# -----------------------------------------------------------------------------
# R1-16: Error diagnostics disclose no credentials
# -----------------------------------------------------------------------------
old_r116_conn="${SQLCL_CONNECTION:-}"
export SQLCL_CONNECTION="SECRET_R1_PASSWORD_24680"
f_r116="$TEST_TMP/fixture_r116"
r1_mkapp "$f_r116" "foreign_app" "200"
out_r116="$TEST_TMP/out_r116.log"
APEX_APP_ID="100" verify_apex_app_identity "$f_r116/apex/apexlang/foreign_app" >"$out_r116" 2>&1
rc_r116=$?
leak_r116=0
if grep -Fq "SECRET_R1_PASSWORD_24680" "$out_r116" 2>/dev/null; then leak_r116=1; fi
if grep -Fq "SECRET_R1_PASSWORD_24680" "$R1_ERR" 2>/dev/null; then leak_r116=1; fi
SQLCL_CONNECTION="$old_r116_conn"
export SQLCL_CONNECTION
rc_r116_ok=0
if [ "$rc_r116" -eq 0 ]; then rc_r116_ok=1; fi
if [ "$leak_r116" -ne 0 ]; then rc_r116_ok=1; fi
assert_test "R1-16" "Error diagnostics disclose no credentials" 0 "$rc_r116_ok"

# -----------------------------------------------------------------------------
# R1-18: Explicit empty override is handled according to documented contract
# (empty override means no override: identical to auto-discovery)
# -----------------------------------------------------------------------------
out_r118a="$(APEX_APP_DIR= resolve_apex_app_dir "$ROOT" "" 2>/dev/null)"
rc_r118a=$?
out_r118b="$(APEX_APP_DIR= resolve_apex_app_dir "$ROOT" 2>/dev/null)"
rc_r118b=$?
rc_r118=0
if [ "$rc_r118a" -ne 0 ] || [ "$rc_r118b" -ne 0 ]; then rc_r118=1; fi
assert_test "R1-18" "Explicit empty override matches auto-discovery" 0 "$rc_r118" \
  '[ -n "$out_r118a" ] && [ "$out_r118a" = "$out_r118b" ]'

# -----------------------------------------------------------------------------
# R1-19: Symlink pointing outside allowed root fails
# -----------------------------------------------------------------------------
f_r119="$TEST_TMP/fixture_r119"
mkdir -p "$f_r119/apex/apexlang"
mkdir -p "$TEST_TMP/r119_outside/real_app"
touch "$TEST_TMP/r119_outside/real_app/application.apx"
if ln -s "$TEST_TMP/r119_outside/real_app" "$f_r119/apex/apexlang/linkapp" 2>/dev/null \
  && [ -L "$f_r119/apex/apexlang/linkapp" ]; then
  err_r119="$TEST_TMP/err_r119.log"
  out_r119="$(APEX_APP_DIR= resolve_apex_app_dir "$f_r119" "linkapp" 2>"$err_r119")"
  rc_r119=$?
  assert_test "R1-19" "Symlink pointing outside allowed root fails" 1 "$rc_r119" \
    '[ -z "$out_r119" ] && grep -Fq "escapes permitted APEX root" "$err_r119"'
else
  skip_test "R1-19" "Symlink pointing outside allowed root fails" "filesystem does not support symlinks"
fi

# -----------------------------------------------------------------------------
# R1-20: Valid existing override behavior remains preserved (with identity file present)
# -----------------------------------------------------------------------------
out_r120="$(APEX_APP_DIR= resolve_apex_app_dir "$ROOT" "test" 2>/dev/null)"
rc_r120=$?
assert_test "R1-20" "Valid existing override behavior remains preserved" 0 "$rc_r120" \
  '[ -d "$out_r120" ] && [ -f "$out_r120/application.apx" ] && [ -f "$out_r120/deployments/default.json" ] && grep -Fq "\"id\": 100" "$out_r120/deployments/default.json"'

echo "================================================================"
echo " Results:"
echo "   Total tests run   : $TESTS_RUN"
echo "   Passed            : $TESTS_PASSED"
echo "   Failed            : $TESTS_FAILED"
echo "   Skipped           : $TESTS_SKIPPED"
echo "   Mandatory skipped : $TESTS_MANDATORY_SKIPPED"
echo "================================================================"

if [ "$TESTS_FAILED" -ne 0 ]; then
  echo "FAILED: $TESTS_FAILED test(s) failed."
  exit 1
fi
echo "SUCCESS: all WP-02 isolated tests passed."
exit 0
