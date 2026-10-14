#!/usr/bin/env bash
# test_env_loader.sh - isolated test suite for the declarative settings loader (WP-01-R2 / SCR-001)
#
# Note: these tests run exclusively on synthetic data inside an isolated temp dir.
# No database connection, no SQLcl execution, no access to the real scripts/env.local.sh.

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

# Extract load_declarative_env directly without executing the rest of env.sh,
# to avoid requiring the sql command during isolated test runs.
eval "$(sed -n '/^load_declarative_env() {/,/^}/p' "$ROOT/scripts/env.sh")"

TESTS_RUN=0
TESTS_PASSED=0
TESTS_FAILED=0
TESTS_SKIPPED=0
TESTS_MANDATORY_SKIPPED=0

# Temp dir for synthetic fixtures.
TEST_TMP=$(mktemp -d -t apex_test_env_XXXXXX 2>/dev/null)
trap 'rm -rf "$TEST_TMP"' EXIT INT TERM HUP

assert_test() {
  local test_id="$1"
  local description="$2"
  local expected_rc="$3"
  local actual_rc="$4"
  local env_check="${5:-}"

  TESTS_RUN=$((TESTS_RUN + 1))
  local ok=1

  if [ "$actual_rc" -ne "$expected_rc" ]; then
    echo "  FAIL [$test_id] $description - expected exit code $expected_rc but got $actual_rc"
    ok=0
  fi

  if [ -n "$env_check" ]; then
    if ! eval "$env_check"; then
      echo "  FAIL [$test_id] $description - environment state check failed: $env_check"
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

# skip_test <id> <description> <reason> [mandatory: 0|1]
# A skipped MANDATORY security test fails the gate (F-A4): it is reported
# separately and forces a nonzero suite result instead of a silent PASS.
skip_test() {
  local test_id="$1"
  local description="$2"
  local reason="$3"
  local mandatory="${4:-0}"

  TESTS_RUN=$((TESTS_RUN + 1))
  TESTS_SKIPPED=$((TESTS_SKIPPED + 1))
  if [ "$mandatory" -eq 1 ]; then
    TESTS_MANDATORY_SKIPPED=$((TESTS_MANDATORY_SKIPPED + 1))
    echo "  SKIP-MANDATORY [$test_id] skipped (counts as gate failure): $description - reason: $reason"
  else
    echo "  SKIP [$test_id] skipped: $description - reason: $reason"
  fi
}

echo "================================================================"
echo " Running WP-01-R2 / SCR-001 isolated tests"
echo "================================================================"

# TC-WP01-01: valid file with all three keys in double quotes
f="$TEST_TMP/tc01.sh"
cat << 'EOF' > "$f"
SQLCL_CONNECTION="test_conn"
APEX_WORKSPACE="TEST_WS"
APEX_APP_ID="200"
EOF
SQLCL_CONNECTION="def" APEX_WORKSPACE="def" APEX_APP_ID="def"
load_declarative_env "$f" >/dev/null 2>&1
rc=$?
assert_test "TC-WP01-01" "valid declarative file with correct keys" 0 "$rc" '[ "$SQLCL_CONNECTION" = "test_conn" ] && [ "$APEX_WORKSPACE" = "TEST_WS" ] && [ "$APEX_APP_ID" = "200" ]'

# TC-WP01-02: missing file (optional, leaves environment untouched, returns 0)
SQLCL_CONNECTION="orig_conn" APEX_WORKSPACE="orig_ws" APEX_APP_ID="999"
load_declarative_env "$TEST_TMP/non_existent_file.sh" >/dev/null 2>&1
rc=$?
assert_test "TC-WP01-02" "missing settings file (returns 0, values fully preserved)" 0 "$rc" '[ "$SQLCL_CONNECTION" = "orig_conn" ] && [ "$APEX_WORKSPACE" = "orig_ws" ] && [ "$APEX_APP_ID" = "999" ]'

# TC-WP01-03: empty 0-byte file (returns 0, values fully preserved)
f="$TEST_TMP/tc03.sh"
: > "$f"
SQLCL_CONNECTION="orig_conn" APEX_WORKSPACE="orig_ws" APEX_APP_ID="999"
load_declarative_env "$f" >/dev/null 2>&1
rc=$?
assert_test "TC-WP01-03" "empty 0-byte file (returns 0, values fully preserved)" 0 "$rc" '[ "$SQLCL_CONNECTION" = "orig_conn" ] && [ "$APEX_WORKSPACE" = "orig_ws" ] && [ "$APEX_APP_ID" = "999" ]'

# TC-WP01-04: disallowed key
f="$TEST_TMP/tc04.sh"
echo 'ORACLE_SID="FREE"' > "$f"
SQLCL_CONNECTION="orig"
load_declarative_env "$f" >/dev/null 2>&1
rc=$?
assert_test "TC-WP01-04" "reject disallowed key (code 2)" 2 "$rc" '[ "$SQLCL_CONNECTION" = "orig" ]'

# TC-WP01-05: duplicate key
f="$TEST_TMP/tc05.sh"
cat << 'EOF' > "$f"
APEX_APP_ID="100"
APEX_APP_ID="200"
EOF
load_declarative_env "$f" >/dev/null 2>&1
rc=$?
assert_test "TC-WP01-05" "reject duplicate key (code 2)" 2 "$rc"

# TC-WP01-06: value without double quotes
f="$TEST_TMP/tc06.sh"
echo 'SQLCL_CONNECTION=apexlab' > "$f"
load_declarative_env "$f" >/dev/null 2>&1
rc=$?
assert_test "TC-WP01-06" "reject value without double quotes (code 2)" 2 "$rc"

# TC-WP01-07: value in single quotes
f="$TEST_TMP/tc07.sh"
echo "SQLCL_CONNECTION='apexlab'" > "$f"
load_declarative_env "$f" >/dev/null 2>&1
rc=$?
assert_test "TC-WP01-07" "reject value in single quotes (code 2)" 2 "$rc"

# TC-WP01-08: accept # as a literal character inside a connection value
f="$TEST_TMP/tc08.sh"
echo 'SQLCL_CONNECTION="user/pass#word@host:1521/service"' > "$f"
load_declarative_env "$f" >/dev/null 2>&1
rc=$?
assert_test "TC-WP01-08" "accept # as literal data inside connection value" 0 "$rc" '[ "$SQLCL_CONNECTION" = "user/pass#word@host:1521/service" ]'

# TC-WP01-09: trailing inline comment
f="$TEST_TMP/tc09.sh"
echo 'SQLCL_CONNECTION="apexlab" # my connection' > "$f"
load_declarative_env "$f" >/dev/null 2>&1
rc=$?
assert_test "TC-WP01-09" "reject trailing inline comments (code 2)" 2 "$rc"

# TC-WP01-10: full-line comments and empty lines
f="$TEST_TMP/tc10.sh"
cat << 'EOF' > "$f"
# Full comment line
   # Indented comment line

SQLCL_CONNECTION="apexlab"

# Another comment line
APEX_WORKSPACE="APEXLAB"
EOF
load_declarative_env "$f" >/dev/null 2>&1
rc=$?
assert_test "TC-WP01-10" "support full-line comments and empty lines" 0 "$rc" '[ "$SQLCL_CONNECTION" = "apexlab" ] && [ "$APEX_WORKSPACE" = "APEXLAB" ]'

# TC-WP01-11: file with CRLF line endings
f="$TEST_TMP/tc11.sh"
printf 'SQLCL_CONNECTION="apexlab"\r\nAPEX_WORKSPACE="APEXLAB"\r\n' > "$f"
load_declarative_env "$f" >/dev/null 2>&1
rc=$?
assert_test "TC-WP01-11" "support CRLF line endings correctly" 0 "$rc" '[ "$SQLCL_CONNECTION" = "apexlab" ] && [ "$APEX_WORKSPACE" = "APEXLAB" ]'

# TC-WP01-12: embedded CR inside a value
f="$TEST_TMP/tc12.sh"
printf 'SQLCL_CONNECTION="apex\rlab"\n' > "$f"
load_declarative_env "$f" >/dev/null 2>&1
rc=$?
assert_test "TC-WP01-12" "reject embedded CR inside text (code 2)" 2 "$rc"

# TC-WP01-13: file starting with a UTF-8 BOM
f="$TEST_TMP/tc13.sh"
printf '\xef\xbb\xbfSQLCL_CONNECTION="apexlab"\n' > "$f"
load_declarative_env "$f" >/dev/null 2>&1
rc=$?
assert_test "TC-WP01-13" "reject UTF-8 BOM (code 1)" 1 "$rc"

# TC-WP01-14: file containing a NUL byte
f="$TEST_TMP/tc14.sh"
printf 'SQLCL_CONNECTION="apex\x00lab"\n' > "$f"
load_declarative_env "$f" >/dev/null 2>&1
rc=$?
assert_test "TC-WP01-14" "reject NUL byte inside file (code 1)" 1 "$rc"

# TC-WP01-15: file containing non-ASCII characters
f="$TEST_TMP/tc15.sh"
printf 'SQLCL_CONNECTION="apexlab_\xd9\x85"\n' > "$f"
load_declarative_env "$f" >/dev/null 2>&1
rc=$?
assert_test "TC-WP01-15" "reject non-ASCII characters (code 1)" 1 "$rc"

# TC-WP01-16: file larger than 4096 bytes
f="$TEST_TMP/tc16.sh"
pad=$(head -c 4097 /dev/zero | tr '\0' 'A')
echo "# $pad" > "$f"
load_declarative_env "$f" >/dev/null 2>&1
rc=$?
assert_test "TC-WP01-16" "reject file larger than 4096 bytes (code 1)" 1 "$rc"

# TC-WP01-17: line longer than 512 bytes
f="$TEST_TMP/tc17.sh"
pad=$(head -c 513 /dev/zero | tr '\0' 'x')
echo "# $pad" > "$f"
load_declarative_env "$f" >/dev/null 2>&1
rc=$?
assert_test "TC-WP01-17" "reject line longer than 512 bytes (code 2)" 2 "$rc"

# TC-WP01-18: value longer than 256 bytes
f="$TEST_TMP/tc18.sh"
pad=$(head -c 257 /dev/zero | tr '\0' 'a')
echo "SQLCL_CONNECTION=\"$pad\"" > "$f"
load_declarative_env "$f" >/dev/null 2>&1
rc=$?
assert_test "TC-WP01-18" "reject value longer than 256 bytes (code 2)" 2 "$rc"

# TC-WP01-19: empty value
f="$TEST_TMP/tc19.sh"
echo 'SQLCL_CONNECTION=""' > "$f"
load_declarative_env "$f" >/dev/null 2>&1
rc=$?
assert_test "TC-WP01-19" "reject empty value (code 2)" 2 "$rc"

# TC-WP01-20: shell command injection attempt via $(...)
f="$TEST_TMP/tc20.sh"
echo 'APEX_APP_ID="$(touch '"$TEST_TMP"'/pwned)"' > "$f"
load_declarative_env "$f" >/dev/null 2>&1
rc=$?
assert_test "TC-WP01-20" "reject command injection attempt and never execute it" 2 "$rc" '[ ! -f "$TEST_TMP/pwned" ]'

# TC-WP01-21: command chaining with a semicolon
f="$TEST_TMP/tc21.sh"
echo 'SQLCL_CONNECTION="db; echo evil"' > "$f"
load_declarative_env "$f" >/dev/null 2>&1
rc=$?
assert_test "TC-WP01-21" "reject special shell characters (code 2)" 2 "$rc"

# TC-WP01-22: backslash character
f="$TEST_TMP/tc22.sh"
echo 'SQLCL_CONNECTION="db\alias"' > "$f"
load_declarative_env "$f" >/dev/null 2>&1
rc=$?
assert_test "TC-WP01-22" "reject backslash character (code 2)" 2 "$rc"

# TC-WP01-23: symlink pointing at a real file (MANDATORY: must not skip silently)
real_target="$TEST_TMP/real_cfg.sh"
echo 'SQLCL_CONNECTION="real"' > "$real_target"
sym_link="$TEST_TMP/sym_link.sh"
ln -s "$real_target" "$sym_link" 2>/dev/null || true
if [ -L "$sym_link" ]; then
  load_declarative_env "$sym_link" >/dev/null 2>&1
  rc=$?
  assert_test "TC-WP01-23" "reject valid symlinks (code 1)" 1 "$rc"
else
  skip_test "TC-WP01-23" "reject valid symlinks" "filesystem does not support creating symlinks" 1
fi

# TC-WP01-24: dangling symlink (MANDATORY: must not skip silently)
dangling_sym="$TEST_TMP/dangling.sh"
ln -s "$TEST_TMP/missing_target.sh" "$dangling_sym" 2>/dev/null || true
if [ -L "$dangling_sym" ]; then
  load_declarative_env "$dangling_sym" >/dev/null 2>&1
  rc=$?
  assert_test "TC-WP01-24" "reject dangling symlinks (code 1)" 1 "$rc"
else
  skip_test "TC-WP01-24" "reject dangling symlinks" "filesystem does not support creating symlinks" 1
fi

# TC-WP01-25: directory path instead of a regular file
load_declarative_env "$TEST_TMP" >/dev/null 2>&1
rc=$?
assert_test "TC-WP01-25" "reject non-regular paths such as directories (code 1)" 1 "$rc"

# TC-WP01-26: unreadable file (MANDATORY: must not skip silently)
f="$TEST_TMP/tc26.sh"
echo 'SQLCL_CONNECTION="secret"' > "$f"
chmod 000 "$f" 2>/dev/null || true
if [ ! -r "$f" ]; then
  load_declarative_env "$f" >/dev/null 2>&1
  rc=$?
  assert_test "TC-WP01-26" "reject unreadable file (code 1)" 1 "$rc"
  chmod 600 "$f" 2>/dev/null || true
else
  skip_test "TC-WP01-26" "reject unreadable file" "chmod 000 has no effect in this environment (e.g. running as root)" 1
fi

# TC-WP01-27: caller environment preserved on failure
f="$TEST_TMP/tc27.sh"
echo 'SQLCL_CONNECTION="invalid;syntax"' > "$f"
APEX_APP_ID="999"
load_declarative_env "$f" >/dev/null 2>&1
rc=$?
assert_test "TC-WP01-27" "preserve original values when validation fails" 2 "$rc" '[ "$APEX_APP_ID" = "999" ]'

# TC-WP01-28: failure on the last line voids earlier lines (atomicity)
f="$TEST_TMP/tc28.sh"
cat << 'EOF' > "$f"
SQLCL_CONNECTION="valid_first"
APEX_APP_ID="invalid_second_abc"
EOF
SQLCL_CONNECTION="original_saved"
load_declarative_env "$f" >/dev/null 2>&1
rc=$?
assert_test "TC-WP01-28" "atomicity: error on last line voids earlier lines (code 2)" 2 "$rc" '[ "$SQLCL_CONNECTION" = "original_saved" ]'

# TC-WP01-29: LC_ALL value and export state preserved (strengthened: checks both)
orig_locale="${LC_ALL:-unset}"
orig_lc_export=0
if export -p | grep -q 'declare -x LC_ALL'; then orig_lc_export=1; fi
f="$TEST_TMP/tc29.sh"
echo 'SQLCL_CONNECTION="locale_test"' > "$f"
load_declarative_env "$f" >/dev/null 2>&1
rc=$?
curr_locale="${LC_ALL:-unset}"
curr_lc_export=0
if export -p | grep -q 'declare -x LC_ALL'; then curr_lc_export=1; fi
assert_test "TC-WP01-29" "preserve caller LC_ALL value and export state" 0 "$rc" '[ "$curr_locale" = "$orig_locale" ] && [ "$curr_lc_export" = "$orig_lc_export" ]'

# TC-WP01-30: error-message secrecy (no secret values on stderr)
f="$TEST_TMP/tc30.sh"
echo 'SQLCL_CONNECTION="secret_password#123;drop table"' > "$f"
rc=0
err_out=$(load_declarative_env "$f" 2>&1) || rc=$?
assert_test "TC-WP01-30" "error messages stay secret-safe and never echo values" 2 "$rc" '! echo "$err_out" | grep -q "secret_password"'

# TC-WP01-31: exit-code accuracy with a real check of both codes
f1="$TEST_TMP/tc31_1.sh"
printf '\xef\xbb\xbf' > "$f1" # BOM -> 1
f2="$TEST_TMP/tc31_2.sh"
echo 'INVALID_KEY="val"' > "$f2" # Grammar -> 2
load_declarative_env "$f1" >/dev/null 2>&1
rc1=$?
load_declarative_env "$f2" >/dev/null 2>&1
rc2=$?
assert_test "TC-WP01-31" "exit-code accuracy (1 for encoding, 2 for grammar)" 2 "$rc2" '[ "$rc1" -eq 1 ] && [ "$rc2" -eq 2 ]'

# TC-WP01-32: source file is never modified; exact values load from the snapshot.
# This tests the supported, observable snapshot properties: read-only
# treatment of the source plus exact staged values. True concurrent-mutation
# timing is out of scope by design (see report); no TOCTOU immunity is claimed.
f="$TEST_TMP/tc32.sh"
printf 'SQLCL_CONNECTION="snapshot_src"\nAPEX_APP_ID="321"\n' > "$f"
if command -v cksum >/dev/null 2>&1; then
  sum_before=$(cksum < "$f")
  SQLCL_CONNECTION="" APEX_APP_ID=""
  load_declarative_env "$f" >/dev/null 2>&1
  rc=$?
  sum_after=$(cksum < "$f")
  assert_test "TC-WP01-32" "source file untouched (checksum identical) and values applied" 0 "$rc" '[ "$SQLCL_CONNECTION" = "snapshot_src" ] && [ "$APEX_APP_ID" = "321" ] && [ "$sum_before" = "$sum_after" ]'
else
  skip_test "TC-WP01-32" "source file untouched and values applied" "cksum tool is not available" 0
fi

# TC-WP01-33: strict abort of a real sourcing caller under set -e via env.sh
sub_caller="$TEST_TMP/sub_caller.sh"
cat << EOF > "$sub_caller"
#!/usr/bin/env bash
set -e
# Build a fake repo with a stub for sql
PATH="$TEST_TMP/bin:\$PATH"
export PATH
mkdir -p "$TEST_TMP/bin"
echo '#!/usr/bin/env bash' > "$TEST_TMP/bin/sql"
echo 'exit 0' >> "$TEST_TMP/bin/sql"
chmod +x "$TEST_TMP/bin/sql"

ROOT="$TEST_TMP/repo"
mkdir -p "\$ROOT/scripts"
cp "$ROOT/scripts/env.sh" "\$ROOT/scripts/env.sh"

# Create a grammatically invalid env.local.sh
echo 'BAD="val"' > "\$ROOT/scripts/env.local.sh"

source "\$ROOT/scripts/env.sh"
touch "$TEST_TMP/side_effect_executed"
EOF
bash "$sub_caller" >/dev/null 2>&1
caller_rc=$?
assert_test "TC-WP01-33" "strict abort of sourcing script under set -e" 2 "$caller_rc" '[ ! -f "$TEST_TMP/side_effect_executed" ]'

# TC-WP01-34: a .disabled file never loads; defaults apply
f_disabled="$TEST_TMP/repo_dis/scripts/env.local.sh.disabled"
mkdir -p "$TEST_TMP/repo_dis/scripts"
echo 'SQLCL_CONNECTION="malicious_ignored"' > "$f_disabled"
cp "$ROOT/scripts/env.sh" "$TEST_TMP/repo_dis/scripts/env.sh"
sub_dis="$TEST_TMP/sub_dis.sh"
cat << EOF > "$sub_dis"
#!/usr/bin/env bash
set -e
PATH="$TEST_TMP/bin:\$PATH"
export PATH
unset SQLCL_CONNECTION
source "$TEST_TMP/repo_dis/scripts/env.sh"
if [ "\$SQLCL_CONNECTION" = "apexlab" ]; then
  touch "$TEST_TMP/disabled_ok"
  exit 0
else
  exit 50
fi
EOF
bash "$sub_dis" >/dev/null 2>&1
dis_rc=$?
assert_test "TC-WP01-34" ".disabled file is ignored and safe defaults apply" 0 "$dis_rc" '[ -f "$TEST_TMP/disabled_ok" ]'

# TC-WP01-35: abort in a real script without set -e via the explicit idiom.
# This test proves the '|| exit $?' idiom used by release.sh; TC-WP01-47
# asserts the idiom is present in the real caller files.
sub_rel="$TEST_TMP/sub_release_test.sh"
cat << EOF > "$sub_rel"
#!/usr/bin/env bash
set -uo pipefail # no -e, same as release.sh
PATH="$TEST_TMP/bin:\$PATH"
export PATH
ROOT="$TEST_TMP/repo_rel"
mkdir -p "\$ROOT/scripts"
cp "$ROOT/scripts/env.sh" "\$ROOT/scripts/env.sh"
echo 'DISALLOWED_KEY="val"' > "\$ROOT/scripts/env.local.sh"

source "\$ROOT/scripts/env.sh" || exit \$?
touch "$TEST_TMP/release_side_effect"
EOF
bash "$sub_rel" >/dev/null 2>&1
rel_rc=$?
assert_test "TC-WP01-35" "explicit '|| exit \$?' idiom aborts scripts without set -e" 2 "$rel_rc" '[ ! -f "$TEST_TMP/release_side_effect" ]'

# TC-WP01-36: exact 4096-byte boundary (4096 passes, 4097 is rejected)
f_4096="$TEST_TMP/tc36_4096.sh"
f_4097="$TEST_TMP/tc36_4097.sh"
: > "$f_4096"
printf 'SQLCL_CONNECTION="apexlab"\n' >> "$f_4096" # 27 bytes
pad98=$(printf '%98s' '' | tr ' ' 'x')
for _ in {1..40}; do
  printf '#%s\n' "$pad98" >> "$f_4096"
done
pad67=$(printf '%67s' '' | tr ' ' 'y')
printf '#%s\n' "$pad67" >> "$f_4096"

cp "$f_4096" "$f_4097"
printf 'Z' >> "$f_4097"

load_declarative_env "$f_4096" >/dev/null 2>&1
rc_4096=$?
load_declarative_env "$f_4097" >/dev/null 2>&1
rc_4097=$?
assert_test "TC-WP01-36" "exact size boundary: 4096 bytes pass, 4097 fail" 1 "$rc_4097" '[ "$rc_4096" -eq 0 ]'

# TC-WP01-37: valid file without a trailing LF on the last line
f="$TEST_TMP/tc37.sh"
printf 'SQLCL_CONNECTION="no_trailing_lf"' > "$f"
SQLCL_CONNECTION=""
load_declarative_env "$f" >/dev/null 2>&1
rc=$?
assert_test "TC-WP01-37" "accept valid last line without trailing LF" 0 "$rc" '[ "$SQLCL_CONNECTION" = "no_trailing_lf" ]'

# TC-WP01-38: unexported LC_ALL stays unexported
sub_locale="$TEST_TMP/sub_locale.sh"
cat << EOF > "$sub_locale"
#!/usr/bin/env bash
export -n LC_ALL 2>/dev/null || true
LC_ALL="C.utf8"
eval "\$(sed -n '/^load_declarative_env() {/,/^}/p' '$ROOT/scripts/env.sh')"
f="$TEST_TMP/tc38.sh"
echo 'SQLCL_CONNECTION="conn"' > "\$f"
load_declarative_env "\$f" >/dev/null 2>&1
if export -p | grep -q 'declare -x LC_ALL'; then
  exit 99 # wrongly exported
fi
[ "\$LC_ALL" = "C.utf8" ] || exit 98
exit 0
EOF
bash "$sub_locale" >/dev/null 2>&1
rc=$?
assert_test "TC-WP01-38" "unexported LC_ALL is never exported and keeps its value" 0 "$rc"

# TC-WP01-39: the real scripts/env.local.template.sh loads with exact values (F-01)
template_file="$ROOT/scripts/env.local.template.sh"
SQLCL_CONNECTION="" APEX_WORKSPACE="" APEX_APP_ID=""
load_declarative_env "$template_file" >/dev/null 2>&1
template_rc=$?
assert_test "TC-WP01-39" "real env.local.template.sh loads with rc=0 and exact values" 0 "$template_rc" '[ "$SQLCL_CONNECTION" = "apexlab" ] && [ "$APEX_WORKSPACE" = "APEXLAB" ] && [ "$APEX_APP_ID" = "100" ]'

# TC-WP01-40: snapshot/buffer cleanup across success and failure paths (F-A6).
# TMPDIR-aware, per-path, and non-vacuous: each case asserts both the
# expected return code AND that no loader-owned temp file remains.
snap_dir="${TMPDIR:-/tmp}"
snap_count() {
  find "$snap_dir" -maxdepth 1 \( -name 'apex_env_*' -o -name 'apex_tr_*' \) 2>/dev/null | wc -l
}
check_cleanup_case() {
  local case_desc="$1"
  local fixture="$2"
  local expected_rc="$3"
  local count_before count_after
  count_before=$(snap_count)
  count_before="${count_before//[[:space:]]/}"
  load_declarative_env "$fixture" >/dev/null 2>&1
  local got_rc=$?
  count_after=$(snap_count)
  count_after="${count_after//[[:space:]]/}"
  SNAP_BEFORE="$count_before" SNAP_AFTER="$count_after"
  assert_test "TC-WP01-40" "cleanup after $case_desc" "$expected_rc" "$got_rc" '[ "$SNAP_BEFORE" = "$SNAP_AFTER" ]'
}
f_ok="$TEST_TMP/tc40_ok.sh"
printf 'SQLCL_CONNECTION="cleanup_ok"\n' > "$f_ok"
check_cleanup_case "successful load (rc=0)" "$f_ok" 0
f_bad="$TEST_TMP/tc40_bad.sh"
echo 'BAD="syntax"' > "$f_bad"
check_cleanup_case "grammar failure (rc=2)" "$f_bad" 2
f_nul="$TEST_TMP/tc40_nul.sh"
printf 'SQLCL_CONNECTION="a\x00b"\n' > "$f_nul"
check_cleanup_case "NUL rejection (rc=1)" "$f_nul" 1
f_big="$TEST_TMP/tc40_big.sh"
pad_big=$(head -c 4097 /dev/zero | tr '\0' 'B')
echo "# $pad_big" > "$f_big"
check_cleanup_case "oversize rejection (rc=1)" "$f_big" 1

# TC-WP01-41: reject SQLCL_CONNECTION starting with a dash (F-07)
f_dash="$TEST_TMP/tc41.sh"
echo 'SQLCL_CONNECTION="-flag_like_connection"' > "$f_dash"
load_declarative_env "$f_dash" >/dev/null 2>&1
dash_rc=$?
assert_test "TC-WP01-41" "reject connection starting with dash (prevents SQLcl option injection, code 2)" 2 "$dash_rc"

# TC-WP01-42: APEX_WORKSPACE length boundary (128 passes, 129 rejected) (F-08)
f_ws128="$TEST_TMP/tc42_128.sh"
f_ws129="$TEST_TMP/tc42_129.sh"
ws128=$(head -c 128 /dev/zero | tr '\0' 'W')
ws129=$(head -c 129 /dev/zero | tr '\0' 'W')
echo "APEX_WORKSPACE=\"$ws128\"" > "$f_ws128"
echo "APEX_WORKSPACE=\"$ws129\"" > "$f_ws129"
load_declarative_env "$f_ws128" >/dev/null 2>&1
rc_ws128=$?
load_declarative_env "$f_ws129" >/dev/null 2>&1
rc_ws129=$?
assert_test "TC-WP01-42" "APEX_WORKSPACE boundary: 128 bytes pass (rc=0), 129 rejected (rc=2)" 2 "$rc_ws129" '[ "$rc_ws128" -eq 0 ]'

# TC-WP01-43: validation-tool failures fail closed (F-A3, extended beyond tr).
# Each sub-case shadows exactly one tool with a failing stub in an isolated
# subshell and requires rc=1 with no exported globals.
run_with_broken_tool() {
  local tool_name="$1"
  local fixture="$2"
  (
    eval "$(sed -n '/^load_declarative_env() {/,/^}/p' "$ROOT/scripts/env.sh")"
    case "$tool_name" in
      tr) tr() { return 1; } ;;
      wc) wc() { return 1; } ;;
      head) head() { return 1; } ;;
      od) od() { return 1; } ;;
    esac
    export -fn "$tool_name" 2>/dev/null || true
    SQLCL_CONNECTION="sentinel" APEX_WORKSPACE="sentinel" APEX_APP_ID="sentinel"
    load_declarative_env "$fixture" >/dev/null 2>&1
    rc=$?
    [ "$rc" -eq 1 ] || exit 10
    [ "$SQLCL_CONNECTION" = "sentinel" ] || exit 11
    [ "$APEX_WORKSPACE" = "sentinel" ] || exit 12
    [ "$APEX_APP_ID" = "sentinel" ] || exit 13
    exit 0
  )
}
f_tool="$TEST_TMP/tc43.sh"
echo 'SQLCL_CONNECTION="valid_conn"' > "$f_tool"
for broken in tr wc head od; do
  run_with_broken_tool "$broken" "$f_tool" >/dev/null 2>&1
  tool_rc=$?
  assert_test "TC-WP01-43" "broken $broken fails closed (code 1, nothing exported)" 0 "$tool_rc"
done

# TC-WP01-44: trap lifecycle in an isolated subshell (F-A1).
# Custom caller trap preserved, absent trap stays absent, ignored trap
# stays ignored, sequential reload works, no residue remains.
(
  custom_int44() { :; }
  trap 'custom_int44' INT
  trap - HUP
  trap '' TERM
  f44="$TEST_TMP/tc44.sh"
  printf 'SQLCL_CONNECTION="trap_ok"\n' > "$f44"
  load_declarative_env "$f44" >/dev/null 2>&1 || exit 40
  [ "$SQLCL_CONNECTION" = "trap_ok" ] || exit 41
  case "$(trap -p INT)" in *custom_int44*) ;; *) exit 42 ;; esac
  [ -z "$(trap -p HUP)" ] || exit 43
  case "$(trap -p TERM)" in *"''"*SIGTERM*) ;; *) exit 44 ;; esac
  load_declarative_env "$f44" >/dev/null 2>&1 || exit 45
  # The loader must not leave any helper behind (F-A1): no function whose
  # name belongs to the loader implementation may remain defined.
  if declare -F | grep -Eq 'declare -f (_apex_|_cleanup_snapshot)'; then exit 46; fi
  exit 0
)
rc=$?
assert_test "TC-WP01-44" "trap save/restore: custom kept, absent absent, ignored ignored, no residue" 0 "$rc"

# TC-WP01-45: nested invocation under real signals (F-A1/F-A2).
# A USR1 handler runs an inner load while outer loads repeat under a
# background signal source. Contract note (Case A): WP-01 guarantees
# per-invocation atomicity (validated values only, nothing on failure),
# but no cross-invocation serialization. A nested load that lands inside
# the outer apply window therefore lawfully leaves a triple composed of
# individually validated values from either fixture. The strict per-round
# invariant is: outer rc=0 (validation integrity under nesting) and every
# value is a member of the two-fixture legality set - never a sentinel
# (partial apply) and never a foreign string (corruption). Inconclusive
# (zero inner runs) fails loudly instead of passing vacuously.
(
  OUTER_F="$TEST_TMP/nest_outer.sh"
  INNER_F="$TEST_TMP/nest_inner.sh"
  printf 'SQLCL_CONNECTION="o_conn"\nAPEX_WORKSPACE="o_ws"\nAPEX_APP_ID="111"\n' > "$OUTER_F"
  printf 'SQLCL_CONNECTION="i_conn"\nAPEX_WORKSPACE="i_ws"\nAPEX_APP_ID="222"\n' > "$INNER_F"
  NEST_BUSY=0
  NEST_RUNS_FILE="$TEST_TMP/nest_runs.log"
  : > "$NEST_RUNS_FILE"
  nest_on_usr1() {
    if [ "$NEST_BUSY" = 1 ]; then return 0; fi
    NEST_BUSY=1
    load_declarative_env "$INNER_F" >/dev/null 2>&1
    echo "run rc=$? inner=$SQLCL_CONNECTION/$APEX_WORKSPACE/$APEX_APP_ID" >> "$NEST_RUNS_FILE"
    NEST_BUSY=0
  }
  trap 'nest_on_usr1' USR1
  MYPID=$BASHPID
  ( for ((i = 0; i < 400; i++)); do kill -USR1 "$MYPID" 2>/dev/null || true; sleep 0.005; done ) &
  KILLER=$!
  NEST_BEFORE=$(find "${TMPDIR:-/tmp}" -maxdepth 1 \( -name 'apex_env_*' -o -name 'apex_tr_*' \) 2>/dev/null | wc -l)
  NEST_BEFORE="${NEST_BEFORE//[[:space:]]/}"
  NEST_FAIL=0
  NEST_MIXED=0
  for ((round = 1; round <= 30; round++)); do
    SQLCL_CONNECTION="sentinel" APEX_WORKSPACE="sentinel" APEX_APP_ID="sentinel"
    load_declarative_env "$OUTER_F" >/dev/null 2>&1
    rc=$?
    if [ "$rc" -ne 0 ]; then NEST_FAIL=1; break; fi
    case "$SQLCL_CONNECTION" in o_conn|i_conn) ;; *) NEST_FAIL=1; break ;; esac
    case "$APEX_WORKSPACE" in o_ws|i_ws) ;; *) NEST_FAIL=1; break ;; esac
    case "$APEX_APP_ID" in 111|222) ;; *) NEST_FAIL=1; break ;; esac
    if [ "$SQLCL_CONNECTION" != "o_conn" ] || [ "$APEX_WORKSPACE" != "o_ws" ] || [ "$APEX_APP_ID" != "111" ]; then
      NEST_MIXED=$((NEST_MIXED + 1))
    fi
  done
  kill "$KILLER" 2>/dev/null || true
  wait "$KILLER" 2>/dev/null || true
  trap - USR1
  echo "  TC-WP01-45 info: rounds with lawful interleaved triple: $NEST_MIXED/30"
  NEST_AFTER=$(find "${TMPDIR:-/tmp}" -maxdepth 1 \( -name 'apex_env_*' -o -name 'apex_tr_*' \) 2>/dev/null | wc -l)
  NEST_AFTER="${NEST_AFTER//[[:space:]]/}"
  [ "$NEST_FAIL" -eq 0 ] || exit 20
  [ "$NEST_BEFORE" = "$NEST_AFTER" ] || exit 21
  RUNS=$(wc -l < "$NEST_RUNS_FILE")
  RUNS="${RUNS//[[:space:]]/}"
  [ -n "$RUNS" ] && [ "$RUNS" -ge 1 ] || exit 22
  if grep -qv 'run rc=0 inner=i_conn/i_ws/222' "$NEST_RUNS_FILE"; then exit 23; fi
  case "$(trap -p USR1)" in '') ;; *) exit 24 ;; esac
  exit 0
)
rc=$?
assert_test "TC-WP01-45" "nested load under signals: validation intact, values lawful, traps kept, no residue" 0 "$rc"

# TC-WP01-46: TERM interruption aborts without partial export (F-A2).
# Background SIGTERM source; per-round invariant: rc=0 implies valid
# values, rc=143 implies untouched sentinels, and rc=1 implies untouched
# sentinels as well: a signal-killed validation tool lawfully surfaces as
# fail-closed tool failure (the loader cannot distinguish it, and must
# not apply anything). Genuine tool failure cannot occur with this valid
# fixture and healthy tools. Zero observed 143-aborts fails loudly
# (inconclusive, not passing).
(
  TERM_F="$TEST_TMP/term_main.sh"
  printf 'SQLCL_CONNECTION="term_valid"\nAPEX_APP_ID="333"\n' > "$TERM_F"
  trap ':' TERM
  MYPID=$BASHPID
  ( for ((i = 0; i < 400; i++)); do kill -TERM "$MYPID" 2>/dev/null || true; sleep 0.005; done ) &
  KILLER=$!
  TERM_BEFORE=$(find "${TMPDIR:-/tmp}" -maxdepth 1 \( -name 'apex_env_*' -o -name 'apex_tr_*' \) 2>/dev/null | wc -l)
  TERM_BEFORE="${TERM_BEFORE//[[:space:]]/}"
  ABORTS=0
  TOOLKILLS=0
  TERM_BAD=0
  for ((round = 1; round <= 30; round++)); do
    SQLCL_CONNECTION="sentinel" APEX_WORKSPACE="sentinel" APEX_APP_ID="sentinel"
    load_declarative_env "$TERM_F" >/dev/null 2>&1
    rc=$?
    if [ "$rc" -eq 0 ]; then
      if [ "$SQLCL_CONNECTION" != "term_valid" ] || [ "$APEX_APP_ID" != "333" ]; then TERM_BAD=1; break; fi
    elif [ "$rc" -eq 143 ]; then
      ABORTS=$((ABORTS + 1))
      if [ "$SQLCL_CONNECTION" != "sentinel" ] || [ "$APEX_WORKSPACE" != "sentinel" ] || [ "$APEX_APP_ID" != "sentinel" ]; then TERM_BAD=1; break; fi
    elif [ "$rc" -eq 1 ]; then
      TOOLKILLS=$((TOOLKILLS + 1))
      if [ "$SQLCL_CONNECTION" != "sentinel" ] || [ "$APEX_WORKSPACE" != "sentinel" ] || [ "$APEX_APP_ID" != "sentinel" ]; then TERM_BAD=1; break; fi
    else
      TERM_BAD=1
      break
    fi
  done
  kill "$KILLER" 2>/dev/null || true
  wait "$KILLER" 2>/dev/null || true
  echo "  TC-WP01-46 info: 143-aborts=$ABORTS signal-killed-tool rc1=$TOOLKILLS"
  TERM_AFTER=$(find "${TMPDIR:-/tmp}" -maxdepth 1 \( -name 'apex_env_*' -o -name 'apex_tr_*' \) 2>/dev/null | wc -l)
  TERM_AFTER="${TERM_AFTER//[[:space:]]/}"
  [ "$TERM_BAD" -eq 0 ] || exit 30
  [ "$TERM_BEFORE" = "$TERM_AFTER" ] || exit 31
  [ "$ABORTS" -ge 1 ] || exit 32
  case "$(trap -p TERM)" in *"':'"*SIGTERM*) ;; *) exit 33 ;; esac
  exit 0
)
rc=$?
assert_test "TC-WP01-46" "SIGTERM aborts load (143) or fail-closed tool-kill (1) with zero partial export" 0 "$rc"

# TC-WP01-47: real caller files harden source failure explicitly (F-A7).
guard_ok=1
for cf in export.sh import.sh release.sh; do
  if ! grep -Fq 'source "$ROOT/scripts/env.sh" || exit $?' "$ROOT/scripts/$cf"; then
    guard_ok=0
  fi
done
if [ "$guard_ok" -eq 1 ]; then guard_rc=0; else guard_rc=1; fi
assert_test "TC-WP01-47" "export/import/release use explicit '|| exit \$?' on env.sh source" 0 "$guard_rc"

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
if [ "$TESTS_MANDATORY_SKIPPED" -ne 0 ]; then
  echo "FAILED: $TESTS_MANDATORY_SKIPPED mandatory security test(s) were skipped - gate is not green."
  exit 1
fi
echo "SUCCESS: all WP-01-R2 isolated tests passed."
exit 0
