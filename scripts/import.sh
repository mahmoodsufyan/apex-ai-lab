#!/usr/bin/env bash
# import.sh — Hardened APEXlang import runner (WP-04 / SCR-004)
#
# Architecture A3:
#   Private Recovery Export + Shared Target Lock + Pinned Git Source Snapshot +
#   Fail-Closed Import State Machine.
#
# Guarantees:
# - Shared target lock ($ROOT/tmp/export/<TARGET_NAME>.lock) compatible with WP-03
# - Pinned Git subtree materialization (P-01) & bijective Git-to-snapshot parity
# - Fail-closed NUL-delimited file enumeration & SHA-256 manifest digest (P-02)
# - Strict flat-JSON metadata validation & SHA-256 tamper detection (P-03)
# - Isolated pre-import recovery export & Level 2 structural verification (C-04)
# - Option H1 confirmation semantics (--yes / -y bypasses TTY prompt only) (F-03)
# - Secret-safe SQLcl execution (> /dev/null 2>&1) (F-04)
# - Conservative RECOVERY_REQUIRED latch on any post-initiation failure/signal

set -euo pipefail

ROOT="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." 2>/dev/null && pwd -P)" || {
  echo "ERROR [SCR-004]: Failed to determine repository root." >&2
  exit 1
}

# -----------------------------------------------------------------------------
# Phase A: CLI Argument Validation (Option H1)
# -----------------------------------------------------------------------------
AUTO_CONFIRM=0
TARGET_ARG=""
positional_count=0

for arg in "$@"; do
  case "$arg" in
    --yes|-y)
      if [ "$AUTO_CONFIRM" -eq 1 ]; then
        echo "ERROR [SCR-004]: Duplicate confirmation flag '$arg'." >&2
        exit 1
      fi
      AUTO_CONFIRM=1
      ;;
    -*)
      echo "ERROR [SCR-004]: Invalid option '$arg'. Only --yes (-y) and at most one argument (application directory override) are supported." >&2
      exit 1
      ;;
    *)
      positional_count=$((positional_count + 1))
      if [ "$positional_count" -gt 1 ]; then
        echo "ERROR [SCR-002]: import.sh accepts at most one argument (application directory override)." >&2
        exit 1
      fi
      TARGET_ARG="$arg"
      ;;
  esac
done

# -----------------------------------------------------------------------------
# Source Frozen Environment and Resolver Baselines (WP-01 & WP-02)
# -----------------------------------------------------------------------------
source "$ROOT/scripts/env.sh" || exit $?
source "$ROOT/scripts/resolve_app_dir.sh" || exit $?

# -----------------------------------------------------------------------------
# Strict Flat-JSON Metadata Validator & Helpers (P-03)
# -----------------------------------------------------------------------------
_META_OP_ID=""
_META_TARGET_NAME=""
_META_APP_ID=""
_META_OPERATION=""
_META_PINNED_COMMIT=""
_META_EXPECTED_TREE_OID=""
_META_SNAPSHOT_DIGEST=""
_META_PID=""
_META_STATE=""
_META_CREATED_AT=""

_reset_meta_fields() {
  _META_OP_ID=""
  _META_TARGET_NAME=""
  _META_APP_ID=""
  _META_OPERATION=""
  _META_PINNED_COMMIT=""
  _META_EXPECTED_TREE_OID=""
  _META_SNAPSHOT_DIGEST=""
  _META_PID=""
  _META_STATE=""
  _META_CREATED_AT=""
}

parse_flat_json_metadata() {
  local meta_file="$1"
  local allowed_keys_space="$2"
  local required_keys_space="$3"

  _reset_meta_fields

  if [ -z "$meta_file" ] || [ -L "$meta_file" ] || [ ! -f "$meta_file" ] || [ ! -r "$meta_file" ]; then
    return 1
  fi

  local file_bytes stripped_bytes
  file_bytes="$(wc -c < "$meta_file" 2>/dev/null)" || return 1
  file_bytes="${file_bytes//[[:space:]]/}"
  case "$file_bytes" in
    ''|*[!0-9]*) return 1 ;;
  esac
  if [ "$file_bytes" -le 0 ] || [ "$file_bytes" -gt 4096 ]; then
    return 1
  fi

  stripped_bytes="$(tr -d '\0' < "$meta_file" 2>/dev/null | wc -c)" || return 1
  stripped_bytes="${stripped_bytes//[[:space:]]/}"
  if [ "$stripped_bytes" != "$file_bytes" ]; then
    return 1
  fi

  local src
  src="$(cat "$meta_file" 2>/dev/null)" || return 1
  local len="${#src}"
  local pos=0 ch="" ord=0
  local seen_keys=()

  _skip_ws() {
    while [ "$pos" -lt "$len" ]; do
      ch="${src:$pos:1}"
      case "$ch" in
        ' '|$'\t'|$'\n'|$'\r') pos=$((pos + 1)) ;;
        *) break ;;
      esac
    done
  }

  _skip_ws
  if [ "$pos" -ge "$len" ] || [ "${src:$pos:1}" != "{" ]; then
    return 1
  fi
  pos=$((pos + 1))

  _skip_ws
  if [ "$pos" -ge "$len" ] || [ "${src:$pos:1}" = "}" ]; then
    return 1
  fi

  while :; do
    _skip_ws
    if [ "$pos" -ge "$len" ] || [ "${src:$pos:1}" != '"' ]; then
      return 1
    fi
    pos=$((pos + 1))

    local key=""
    while :; do
      if [ "$pos" -ge "$len" ]; then
        return 1
      fi
      ch="${src:$pos:1}"
      pos=$((pos + 1))
      if [ "$ch" = '"' ]; then
        break
      fi
      case "$ch" in
        [a-z_]) key+="$ch" ;;
        *) return 1 ;;
      esac
    done

    if [ -z "$key" ]; then
      return 1
    fi

    case " $allowed_keys_space " in
      *" $key "*) ;;
      *) return 1 ;;
    esac

    local k
    for k in "${seen_keys[@]}"; do
      if [ "$k" = "$key" ]; then
        return 1
      fi
    done
    seen_keys+=("$key")

    _skip_ws
    if [ "$pos" -ge "$len" ] || [ "${src:$pos:1}" != ":" ]; then
      return 1
    fi
    pos=$((pos + 1))
    _skip_ws
    if [ "$pos" -ge "$len" ]; then
      return 1
    fi

    local val=""
    if [ "$key" = "pid" ]; then
      local num_start="$pos"
      while [ "$pos" -lt "$len" ]; do
        ch="${src:$pos:1}"
        case "$ch" in
          [0-9]) pos=$((pos + 1)) ;;
          *) break ;;
        esac
      done
      val="${src:$num_start:$((pos - num_start))}"
      case "$val" in
        ''|0*|*[!0-9]*) return 1 ;;
      esac
      if [ "${#val}" -gt 10 ]; then
        return 1
      fi
    else
      if [ "${src:$pos:1}" != '"' ]; then
        return 1
      fi
      pos=$((pos + 1))
      while :; do
        if [ "$pos" -ge "$len" ]; then
          return 1
        fi
        ch="${src:$pos:1}"
        pos=$((pos + 1))
        if [ "$ch" = '"' ]; then
          break
        fi
        if [ "$ch" = '\' ]; then
          return 1
        fi
        LC_ALL=C printf -v ord '%d' "'$ch" 2>/dev/null || return 1
        if [ "$ord" -lt 32 ] || [ "$ord" -gt 126 ]; then
          return 1
        fi
        val+="$ch"
      done
    fi

    case "$key" in
      op_id) _META_OP_ID="$val" ;;
      target_name) _META_TARGET_NAME="$val" ;;
      app_id) _META_APP_ID="$val" ;;
      operation) _META_OPERATION="$val" ;;
      pinned_commit) _META_PINNED_COMMIT="$val" ;;
      expected_tree_oid) _META_EXPECTED_TREE_OID="$val" ;;
      snapshot_digest) _META_SNAPSHOT_DIGEST="$val" ;;
      pid) _META_PID="$val" ;;
      state) _META_STATE="$val" ;;
      created_at) _META_CREATED_AT="$val" ;;
    esac

    _skip_ws
    if [ "$pos" -ge "$len" ]; then
      return 1
    fi
    ch="${src:$pos:1}"
    if [ "$ch" = "," ]; then
      pos=$((pos + 1))
      continue
    elif [ "$ch" = "}" ]; then
      pos=$((pos + 1))
      break
    else
      return 1
    fi
  done

  _skip_ws
  if [ "$pos" -ne "$len" ]; then
    return 1
  fi

  local req found
  for req in $required_keys_space; do
    found=0
    for k in "${seen_keys[@]}"; do
      if [ "$k" = "$req" ]; then
        found=1
        break
      fi
    done
    if [ "$found" -ne 1 ]; then
      return 1
    fi
  done

  return 0
}

compute_file_sha256() {
  local f="$1"
  [ -n "$f" ] && [ -f "$f" ] && [ ! -L "$f" ] && [ -r "$f" ] || return 1
  local raw sha
  raw="$(sha256sum < "$f" 2>/dev/null)" || return 1
  sha="${raw%% *}"
  case "$sha" in
    ''|*[!0-9a-fA-F]*) return 1 ;;
  esac
  [ "${#sha}" -eq 64 ] || return 1
  printf '%s\n' "$sha"
  return 0
}

reject_symlinks_and_special_files() {
  local dir="$1"
  if [ -z "$dir" ] || [ -L "$dir" ] || [ ! -d "$dir" ]; then
    return 1
  fi
  local bad_entry=""
  bad_entry="$(find "$dir" \( -type l -o -type b -o -type c -o -type p -o -type s \) -print -quit 2>/dev/null)" || return 1
  if [ -n "$bad_entry" ]; then
    return 1
  fi
  return 0
}

# -----------------------------------------------------------------------------
# Phase B: Target Resolution & Identity Safety Gate (TARGET_RESOLVED)
# -----------------------------------------------------------------------------
CURRENT_STATE="INITIALIZED"

if [ -n "$TARGET_ARG" ]; then
  if [ -L "$ROOT/apex/apexlang/$TARGET_ARG" ] || [ -L "$ROOT/$TARGET_ARG" ] || [ -L "$TARGET_ARG" ]; then
    echo "ERROR [SCR-004]: Target application directory must not be a symlink: $TARGET_ARG" >&2
    exit 1
  fi
fi

APP_DIR="$(resolve_apex_app_dir "$ROOT" "${TARGET_ARG:-${APEX_APP_DIR:-}}")" || exit $?
verify_apex_app_identity "$APP_DIR" || exit $?

if ! reject_symlinks_and_special_files "$APP_DIR"; then
  echo "ERROR [SCR-004]: Target application directory contains prohibited symlinks or special files: $APP_DIR" >&2
  exit 1
fi

TARGET_NAME="$(basename "$APP_DIR")"
case "$TARGET_NAME" in
  ''|.|..|*[^a-zA-Z0-9_-]*)
    echo "ERROR [SCR-004]: Invalid resolved target name: '$TARGET_NAME'." >&2
    exit 1
    ;;
esac

CURRENT_STATE="TARGET_RESOLVED"

echo "══════════════════════════════════════════════"
echo " ⚠️  APEXlang IMPORT — Replaces the entire application"
echo "══════════════════════════════════════════════"
echo "  connection : [CONFIGURED]"
echo "  workspace  : $APEX_WORKSPACE"
echo "  app id     : $APEX_APP_ID"
echo "  app id (verified deployment target) : $VERIFIED_APP_ID"
echo "  source     : $APP_DIR"
echo

# -----------------------------------------------------------------------------
# Phase C: Scoped Git Cleanliness & Provenance Verification (GIT_VERIFIED)
# -----------------------------------------------------------------------------
check_target_git_cleanliness() {
  local rel_target="$1"
  local git_err=0
  local output=""

  if ! git -C "$ROOT" rev-parse --git-dir >/dev/null 2>&1; then
    echo "ERROR [SCR-004]: Git repository not detected; import requires governed Git repository." >&2
    return 1
  fi

  # 1. Unstaged tracked modifications in target
  git -C "$ROOT" diff --quiet -- "$rel_target" 2>/dev/null
  local diff_rc=$?
  if [ "$diff_rc" -eq 1 ]; then
    echo "ERROR [SCR-004]: Uncommitted changes exist in $rel_target." >&2
    echo "   Importing without a commit means losing the ability to rollback." >&2
    echo "   Run: git add $rel_target && git commit -m '...'" >&2
    return 1
  elif [ "$diff_rc" -ne 0 ]; then
    echo "ERROR [SCR-004]: Git command failure while inspecting unstaged changes in $rel_target." >&2
    return 1
  fi

  # 2. Staged tracked modifications in target
  git -C "$ROOT" diff --cached --quiet -- "$rel_target" 2>/dev/null
  local cached_rc=$?
  if [ "$cached_rc" -eq 1 ]; then
    echo "ERROR [SCR-004]: Staged uncommitted changes exist in $rel_target." >&2
    echo "   Commit changes before running import." >&2
    return 1
  elif [ "$cached_rc" -ne 0 ]; then
    echo "ERROR [SCR-004]: Git command failure while inspecting staged changes in $rel_target." >&2
    return 1
  fi

  # 3. Untracked non-ignored files in target
  output="$(git -C "$ROOT" status --porcelain -- "$rel_target" 2>/dev/null)" || git_err=$?
  if [ "$git_err" -ne 0 ]; then
    echo "ERROR [SCR-004]: Git command failure while checking status in $rel_target." >&2
    return 1
  fi
  if [ -n "$output" ]; then
    echo "ERROR [SCR-004]: Untracked files exist in $rel_target." >&2
    return 1
  fi

  # 4. Ignored untracked files in target
  output="$(git -C "$ROOT" ls-files --others --ignored --exclude-standard -- "$rel_target" 2>/dev/null)" || git_err=$?
  if [ "$git_err" -ne 0 ]; then
    echo "ERROR [SCR-004]: Git command failure while checking ignored files in $rel_target." >&2
    return 1
  fi
  if [ -n "$output" ]; then
    echo "ERROR [SCR-004]: Ignored untracked files exist in $rel_target." >&2
    return 1
  fi

  # 5. Check for unrelated working-tree modifications outside target
  local repo_status=""
  repo_status="$(git -C "$ROOT" status --porcelain 2>/dev/null)" || return 1
  if [ -n "$repo_status" ]; then
    echo "WARNING [SCR-004]: Uncommitted changes exist outside '$rel_target'. Import will materialize strictly from committed HEAD." >&2
  fi

  return 0
}

REL_TARGET="apex/apexlang/$TARGET_NAME"
check_target_git_cleanliness "$REL_TARGET" || exit $?

PINNED_COMMIT="$(git -C "$ROOT" rev-parse --verify "HEAD^{commit}" 2>/dev/null)" || {
  echo "ERROR [SCR-004]: Failed to resolve HEAD commit in Git repository." >&2
  exit 1
}

EXPECTED_TREE_OID="$(git -C "$ROOT" rev-parse --verify "${PINNED_COMMIT}:${REL_TARGET}" 2>/dev/null)" || {
  echo "ERROR [SCR-004]: Target '$REL_TARGET' does not exist in committed HEAD ($PINNED_COMMIT)." >&2
  exit 1
}

if [ "$(git -C "$ROOT" cat-file -t "$EXPECTED_TREE_OID" 2>/dev/null)" != "tree" ]; then
  echo "ERROR [SCR-004]: Committed object for '$REL_TARGET' is not a Git tree ($EXPECTED_TREE_OID)." >&2
  exit 1
fi

SHORT_COMMIT="$(git -C "$ROOT" rev-parse --short "$PINNED_COMMIT" 2>/dev/null || printf '%s' "$PINNED_COMMIT")"
echo "✅ Clean Git tree — latest commit: $SHORT_COMMIT"
CURRENT_STATE="GIT_VERIFIED"

# -----------------------------------------------------------------------------
# Phase D: Pre-Lock Inspection & Exclusive Target Lock Acquisition (LOCK_ACQUIRED)
# -----------------------------------------------------------------------------
for base_sub in "$ROOT/tmp" "$ROOT/tmp/export" "$ROOT/tmp/import" "$ROOT/tmp/backups" "$ROOT/tmp/backups/$TARGET_NAME"; do
  if [ -L "$base_sub" ]; then
    echo "ERROR [SCR-004]: Workspace directory path must not be a symlink: $base_sub" >&2
    exit 1
  fi
done

mkdir -p "$ROOT/tmp/export" "$ROOT/tmp/import" "$ROOT/tmp/backups/$TARGET_NAME" || {
  echo "ERROR [SCR-004]: Failed to initialize operation directories under $ROOT/tmp." >&2
  exit 1
}

# Check for unresolved WP-03 export backups matching this target
shopt -s nullglob
existing_exp_backups=("$ROOT/apex/apexlang/.${TARGET_NAME}."*.bak)
shopt -u nullglob
if [ "${#existing_exp_backups[@]}" -gt 0 ]; then
  echo "ERROR [SCR-004]: Unresolved export backup exists for '$TARGET_NAME' (${existing_exp_backups[0]})." >&2
  exit 1
fi

LOCK_DIR="$ROOT/tmp/export/${TARGET_NAME}.lock"
if [ -L "$LOCK_DIR" ]; then
  echo "ERROR [SCR-004]: Lock path is a symbolic link: $LOCK_DIR" >&2
  exit 1
fi

if [ -d "$LOCK_DIR" ]; then
  if [ -e "$LOCK_DIR/RECOVERY_REQUIRED" ] || [ -L "$LOCK_DIR/RECOVERY_REQUIRED" ]; then
    echo "ERROR [SCR-004]: Target '$TARGET_NAME' has unresolved RECOVERY_REQUIRED state ($LOCK_DIR/RECOVERY_REQUIRED)." >&2
    echo "Manual recovery required before importing." >&2
    exit 1
  fi
  echo "ERROR [SCR-004]: Target '$TARGET_NAME' is locked ($LOCK_DIR exists). Concurrent export or import rejected." >&2
  exit 1
fi

WORKSPACE_DIR="$(mktemp -d "$ROOT/tmp/import/${TARGET_NAME}.run_XXXXXX" 2>/dev/null)" || {
  echo "ERROR [SCR-004]: Failed to allocate private import workspace." >&2
  exit 1
}
chmod 700 "$WORKSPACE_DIR" 2>/dev/null || true
OP_ID="$(basename "$WORKSPACE_DIR")"
SNAPSHOT_DIR="$WORKSPACE_DIR/frozen_source"
CONTROL_FILE="$WORKSPACE_DIR/control.json"
BACKUP_OP_DIR="$ROOT/tmp/backups/$TARGET_NAME/$OP_ID"
RECOVERY_STAGE_DIR="$BACKUP_OP_DIR/recovery_export"
MANIFEST_FILE="$BACKUP_OP_DIR/manifest.json"
CREATED_AT="$(date -u +%FT%TZ 2>/dev/null || echo "2026-10-16T00:00:00Z")"

OWNER_SHA256=""
CONTROL_SHA256=""
SNAPSHOT_DIGEST_INITIAL=""
LOCK_TAMPERED=0
RECOVERY_STATUS="NONE"

verify_lock_ownership() {
  local lock_dir="$1"
  local expected_op_id="$2"
  local expected_target="$3"

  if [ "$LOCK_TAMPERED" -eq 1 ]; then
    return 1
  fi
  if [ -z "$lock_dir" ] || [ ! -d "$lock_dir" ] || [ -L "$lock_dir" ]; then
    return 1
  fi
  if [ -e "$lock_dir/RECOVERY_REQUIRED" ] || [ -L "$lock_dir/RECOVERY_REQUIRED" ]; then
    return 1
  fi

  local owner_file="$lock_dir/owner.json"
  if ! parse_flat_json_metadata "$owner_file" \
    "op_id target_name operation pid created_at" \
    "op_id target_name operation pid created_at"; then
    return 1
  fi

  if [ "$_META_OP_ID" != "$expected_op_id" ] || [ "$_META_TARGET_NAME" != "$expected_target" ] || [ "$_META_OPERATION" != "import" ] || [ "$_META_PID" != "$$" ]; then
    return 1
  fi

  if [ -n "$OWNER_SHA256" ]; then
    local curr_sha=""
    curr_sha="$(compute_file_sha256 "$owner_file")" || return 1
    if [ "$curr_sha" != "$OWNER_SHA256" ]; then
      return 1
    fi
  fi

  return 0
}

write_control_record() {
  local state_val="$1"
  local digest_val="${2:-$SNAPSHOT_DIGEST_INITIAL}"
  if [ -n "$CONTROL_SHA256" ] && [ "$state_val" != "RECOVERY_REQUIRED" ]; then
    verify_operation_metadata "$digest_val" || return 1
  fi
  cat > "$CONTROL_FILE" <<CTRLEOF || return 1
{"op_id": "$OP_ID", "target_name": "$TARGET_NAME", "app_id": "$APEX_APP_ID", "operation": "import", "pinned_commit": "$PINNED_COMMIT", "expected_tree_oid": "$EXPECTED_TREE_OID", "snapshot_digest": "$digest_val", "pid": $$, "state": "$state_val", "created_at": "$CREATED_AT"}
CTRLEOF
  CONTROL_SHA256="$(compute_file_sha256 "$CONTROL_FILE")" || return 1
  return 0
}

verify_operation_metadata() {
  local expected_digest="$1"

  if ! verify_lock_ownership "$LOCK_DIR" "$OP_ID" "$TARGET_NAME"; then
    LOCK_TAMPERED=1
    echo "ERROR [SCR-004]: Target lock ownership metadata missing, malformed, or tampered: $LOCK_DIR/owner.json" >&2
    return 1
  fi

  if ! parse_flat_json_metadata "$CONTROL_FILE" \
    "op_id target_name app_id operation pinned_commit expected_tree_oid snapshot_digest pid state created_at" \
    "op_id target_name app_id operation pinned_commit expected_tree_oid snapshot_digest pid state created_at"; then
    LOCK_TAMPERED=1
    echo "ERROR [SCR-004]: Operation control metadata missing or malformed: $CONTROL_FILE" >&2
    return 1
  fi

  if [ "$_META_OP_ID" != "$OP_ID" ] || [ "$_META_TARGET_NAME" != "$TARGET_NAME" ] || [ "$_META_APP_ID" != "$APEX_APP_ID" ] || [ "$_META_OPERATION" != "import" ] || [ "$_META_PINNED_COMMIT" != "$PINNED_COMMIT" ] || [ "$_META_EXPECTED_TREE_OID" != "$EXPECTED_TREE_OID" ] || [ "$_META_SNAPSHOT_DIGEST" != "$expected_digest" ] || [ "$_META_PID" != "$$" ]; then
    LOCK_TAMPERED=1
    echo "ERROR [SCR-004]: Operation control.json field mismatch detected." >&2
    return 1
  fi

  if [ -n "$CONTROL_SHA256" ]; then
    local curr_ctrl_sha=""
    curr_ctrl_sha="$(compute_file_sha256 "$CONTROL_FILE")" || {
      LOCK_TAMPERED=1
      return 1
    }
    if [ "$curr_ctrl_sha" != "$CONTROL_SHA256" ]; then
      LOCK_TAMPERED=1
      echo "ERROR [SCR-004]: Operation control.json digest mismatch (tampering detected)." >&2
      return 1
    fi
  fi

  return 0
}

release_exclusive_lock() {
  local lock_dir="$1"
  local expected_op_id="$2"
  local expected_target="$3"

  if [ -z "$lock_dir" ] || [ ! -d "$lock_dir" ]; then
    return 0
  fi

  if verify_lock_ownership "$lock_dir" "$expected_op_id" "$expected_target"; then
    if ! rm -f "$lock_dir/owner.json" 2>/dev/null; then
      echo "WARNING [SCR-004]: Failed to remove lock owner.json: $lock_dir/owner.json" >&2
      return 1
    fi
    if ! rmdir "$lock_dir" 2>/dev/null; then
      echo "WARNING [SCR-004]: Lock directory $lock_dir could not be removed (unexpected files present)." >&2
      return 1
    fi
    return 0
  fi

  return 1
}

# Register Idempotent, Signal-Safe Cleanup & Recovery Latch Handler
_CLEANUP_INVOKED=0
cleanup_handler() {
  local orig_rc=$?
  if [ "$_CLEANUP_INVOKED" -eq 1 ]; then
    return
  fi
  _CLEANUP_INVOKED=1
  trap '' INT TERM HUP
  set +e

  # Post-mutation failure or interruption: database state is uncertain -> latch RECOVERY_REQUIRED
  if [ "${CURRENT_STATE:-}" = "IMPORT_INITIATED" ] || [ "${CURRENT_STATE:-}" = "RECOVERY_REQUIRED" ]; then
    CURRENT_STATE="RECOVERY_REQUIRED"
    write_control_record "RECOVERY_REQUIRED" "${SNAPSHOT_DIGEST_INITIAL:-0000000000000000000000000000000000000000000000000000000000000000}" 2>/dev/null || true

    local latch_ok=0
    if [ -n "${LOCK_DIR:-}" ] && [ -d "$LOCK_DIR" ] && [ ! -L "$LOCK_DIR" ]; then
      if printf 'RECOVERY_REQUIRED\n' > "$LOCK_DIR/RECOVERY_REQUIRED" 2>/dev/null && [ -s "$LOCK_DIR/RECOVERY_REQUIRED" ]; then
        latch_ok=1
      fi
    fi

    if [ "$latch_ok" -eq 1 ]; then
      echo "CRITICAL [SCR-004]: Import failed or was interrupted after initiation (RECOVERY_REQUIRED latched)." >&2
    else
      echo "CRITICAL [SCR-004]: Import failed in uncertain database state AND failed to write RECOVERY_REQUIRED latch! Retaining lock directory." >&2
    fi
    echo "  Target          : ${APP_DIR:-[UNKNOWN]}" >&2
    echo "  Recovery Backup : ${RECOVERY_STAGE_DIR:-[UNKNOWN]}" >&2
    echo "  Control Record  : ${CONTROL_FILE:-[UNKNOWN]}" >&2
    echo "  Lock Directory  : ${LOCK_DIR:-[UNKNOWN]}" >&2

    if [ "$orig_rc" -eq 130 ] || [ "$orig_rc" -eq 143 ] || [ "$orig_rc" -eq 129 ]; then
      exit "$orig_rc"
    fi
    exit 1
  fi

  # Pre-mutation user cancellation or pre-mutation error
  if [ "${CURRENT_STATE:-}" != "COMPLETED" ] && [ "${CURRENT_STATE:-}" != "IMPORT_SUCCEEDED" ]; then
    # Remove uncommitted pre-import backup directory on clean user cancel or pre-backup failure
    if [ "${CURRENT_STATE:-}" = "USER_CANCELLED" ] || [ "${RECOVERY_STATUS:-}" = "NONE" ]; then
      if [ -n "${BACKUP_OP_DIR:-}" ] && [ -d "$BACKUP_OP_DIR" ]; then
        rm -rf "$BACKUP_OP_DIR" 2>/dev/null || true
      fi
    fi
  fi

  local cleanup_err=0

  # Purge temporary import workspace
  if [ -n "${WORKSPACE_DIR:-}" ] && [ -d "$WORKSPACE_DIR" ]; then
    chmod -R u+w "$WORKSPACE_DIR" 2>/dev/null || true
    if [ "$LOCK_TAMPERED" -eq 0 ]; then
      if ! rm -rf "$WORKSPACE_DIR" 2>/dev/null; then
        echo "WARNING [SCR-004]: Failed to remove temporary import workspace: $WORKSPACE_DIR" >&2
        cleanup_err=1
      fi
    fi
  fi

  # Release lock strictly if owned by this operation and untampered
  if [ -n "${LOCK_DIR:-}" ] && [ -d "$LOCK_DIR" ]; then
    if [ "$LOCK_TAMPERED" -eq 1 ]; then
      echo "CRITICAL [SCR-004]: Lock or control metadata was tampered with; preserving lock for manual inspection: $LOCK_DIR" >&2
      cleanup_err=1
    else
      if ! release_exclusive_lock "$LOCK_DIR" "$OP_ID" "$TARGET_NAME"; then
        echo "WARNING [SCR-004]: Failed to release target lock cleanly: $LOCK_DIR" >&2
        cleanup_err=1
      fi
    fi
  fi

  local final_rc=$orig_rc
  if [ "${CURRENT_STATE:-}" = "USER_CANCELLED" ]; then
    final_rc=0
  elif [ "${CURRENT_STATE:-}" != "COMPLETED" ] && [ "$orig_rc" -eq 0 ]; then
    final_rc=1
  fi
  if [ "$cleanup_err" -ne 0 ] && [ "$final_rc" -eq 0 ]; then
    final_rc=1
  fi
  exit "$final_rc"
}

trap 'cleanup_handler' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

# Atomic Lock Acquisition
if ! mkdir "$LOCK_DIR" 2>/dev/null; then
  echo "ERROR [SCR-004]: Target '$TARGET_NAME' is locked ($LOCK_DIR exists). Concurrent export or import rejected." >&2
  exit 1
fi
CURRENT_STATE="LOCK_ACQUIRED"

cat > "$LOCK_DIR/owner.json" <<OWNEREOF
{"op_id": "$OP_ID", "target_name": "$TARGET_NAME", "operation": "import", "pid": $$, "created_at": "$CREATED_AT"}
OWNEREOF
OWNER_SHA256="$(compute_file_sha256 "$LOCK_DIR/owner.json")" || {
  echo "ERROR [SCR-004]: Failed to compute digest for lock owner.json." >&2
  exit 1
}

# Revalidate Target State Under Active Lock
verify_apex_app_identity "$APP_DIR" || exit $?
check_target_git_cleanliness "$REL_TARGET" || exit $?
post_lock_commit="$(git -C "$ROOT" rev-parse --verify "HEAD^{commit}" 2>/dev/null)" || exit 1
if [ "$post_lock_commit" != "$PINNED_COMMIT" ]; then
  echo "ERROR [SCR-004]: Git HEAD changed during lock acquisition window ($PINNED_COMMIT -> $post_lock_commit)." >&2
  exit 1
fi

# -----------------------------------------------------------------------------
# Phase E: Pinned Git Source Materialization & P-01 / P-02 Parity Engine
# -----------------------------------------------------------------------------
verify_and_hash_snapshot() {
  local snap_dir="$1"
  local expected_tree_oid="$2"
  local git_tree_file="$WORKSPACE_DIR/expected_tree.nul"
  local bad_fs_file="$WORKSPACE_DIR/bad_fs.nul"
  local fs_unsorted="$WORKSPACE_DIR/fs_unsorted.nul"
  local fs_sorted="$WORKSPACE_DIR/fs_sorted.nul"
  local fs_manifest="$WORKSPACE_DIR/fs_manifest.bin"

  [ -n "$snap_dir" ] && [ -d "$snap_dir" ] && [ ! -L "$snap_dir" ] || return 1
  [ -n "$expected_tree_oid" ] || return 1

  # 1. Dump NUL-delimited Git tree directly to file (preserves git ls-tree exit status)
  git -C "$ROOT" ls-tree -r -z --full-tree "$expected_tree_oid" > "$git_tree_file" 2>/dev/null || {
    rm -f "$git_tree_file"
    return 1
  }

  # 2. Parse Git tree records and verify every expected blob exists on disk with exact Git blob OID
  local git_count=0 rec meta rel_path mode type blob_oid disk_path actual_oid
  while IFS= read -r -d '' rec; do
    meta="${rec%%$'\t'*}"
    rel_path="${rec#*$'\t'}"
    if [ "$meta" = "$rec" ] || [ -z "$rel_path" ]; then
      rm -f "$git_tree_file"
      return 1
    fi
    read -r mode type blob_oid <<< "$meta"
    if [ "$type" != "blob" ]; then
      rm -f "$git_tree_file"
      return 1
    fi
    case "$mode" in
      100644|100755) ;;
      *)
        rm -f "$git_tree_file"
        return 1
        ;;
    esac
    case "$rel_path" in
      /*|../*|*/../*|*/..|..)
        rm -f "$git_tree_file"
        return 1
        ;;
    esac

    disk_path="$snap_dir/$rel_path"
    if [ ! -f "$disk_path" ] || [ -L "$disk_path" ] || [ ! -r "$disk_path" ]; then
      rm -f "$git_tree_file"
      return 1
    fi

    actual_oid="$(git -C "$ROOT" hash-object --no-filters -- "$disk_path" 2>/dev/null)" || {
      rm -f "$git_tree_file"
      return 1
    }
    if [ "$actual_oid" != "$blob_oid" ]; then
      rm -f "$git_tree_file"
      return 1
    fi

    git_count=$((git_count + 1))
  done < "$git_tree_file"
  rm -f "$git_tree_file"

  if [ "$git_count" -le 0 ]; then
    return 1
  fi

  # 3. Scan snapshot for any prohibited symlinks or special files (preserves find exit status)
  (cd "$snap_dir" && find . \( -type l -o -type b -o -type c -o -type p -o -type s \) -print0) > "$bad_fs_file" 2>/dev/null || {
    rm -f "$bad_fs_file"
    return 1
  }
  if [ -s "$bad_fs_file" ]; then
    rm -f "$bad_fs_file"
    return 1
  fi
  rm -f "$bad_fs_file"

  # 4. Enumerate all regular files in snapshot directly to file (preserves find exit status)
  (cd "$snap_dir" && find . -type f -print0) > "$fs_unsorted" 2>/dev/null || {
    rm -f "$fs_unsorted"
    return 1
  }

  # 5. Sort NUL-delimited relative paths directly from file to file (preserves sort exit status)
  LC_ALL=C sort -z < "$fs_unsorted" > "$fs_sorted" 2>/dev/null || {
    rm -f "$fs_unsorted" "$fs_sorted"
    return 1
  }
  rm -f "$fs_unsorted"

  # 6. Build deterministic digest manifest over sorted filesystem files
  rm -f "$fs_manifest" 2>/dev/null || true
  printf 'TREE:%s\0' "$expected_tree_oid" > "$fs_manifest" || {
    rm -f "$fs_sorted" "$fs_manifest"
    return 1
  }

  local fs_count=0 clean_rel file_sha
  while IFS= read -r -d '' rel_path; do
    clean_rel="${rel_path#./}"
    if [ -z "$clean_rel" ]; then
      rm -f "$fs_sorted" "$fs_manifest"
      return 1
    fi
    disk_path="$snap_dir/$clean_rel"
    if [ ! -f "$disk_path" ] || [ -L "$disk_path" ] || [ ! -r "$disk_path" ]; then
      rm -f "$fs_sorted" "$fs_manifest"
      return 1
    fi

    actual_oid="$(git -C "$ROOT" hash-object --no-filters -- "$disk_path" 2>/dev/null)" || {
      rm -f "$fs_sorted" "$fs_manifest"
      return 1
    }
    file_sha="$(compute_file_sha256 "$disk_path")" || {
      rm -f "$fs_sorted" "$fs_manifest"
      return 1
    }

    printf 'REC:%s:%s\0%s\0%s\0' "${#clean_rel}" "$clean_rel" "$actual_oid" "$file_sha" >> "$fs_manifest" || {
      rm -f "$fs_sorted" "$fs_manifest"
      return 1
    }
    fs_count=$((fs_count + 1))
  done < "$fs_sorted"
  rm -f "$fs_sorted"

  # 7. Bijective completeness check: every Git blob is in snap_dir AND fs_count == git_count
  if [ "$fs_count" -ne "$git_count" ]; then
    rm -f "$fs_manifest"
    return 1
  fi
  printf 'COUNT:%s\0' "$fs_count" >> "$fs_manifest" || {
    rm -f "$fs_manifest"
    return 1
  }

  local final_sha=""
  final_sha="$(compute_file_sha256 "$fs_manifest")" || {
    rm -f "$fs_manifest"
    return 1
  }
  rm -f "$fs_manifest"

  printf '%s\n' "$final_sha"
  return 0
}

materialize_frozen_source() {
  local tar_file="$WORKSPACE_DIR/source_archive.tar"
  mkdir -p "$SNAPSHOT_DIR" || return 1

  if ! git -C "$ROOT" archive --format=tar -o "$tar_file" "$EXPECTED_TREE_OID" 2>/dev/null; then
    echo "ERROR [SCR-004]: Failed to create Git subtree archive for $EXPECTED_TREE_OID." >&2
    return 1
  fi

  if [ ! -f "$tar_file" ] || [ ! -s "$tar_file" ]; then
    echo "ERROR [SCR-004]: Git archive produced an empty or missing archive file." >&2
    return 1
  fi

  if ! tar -xf "$tar_file" -C "$SNAPSHOT_DIR" 2>/dev/null; then
    echo "ERROR [SCR-004]: Failed to extract Git subtree archive into frozen snapshot." >&2
    rm -f "$tar_file" 2>/dev/null || true
    return 1
  fi
  rm -f "$tar_file" || return 1

  CURRENT_STATE="SOURCE_MATERIALIZED"

  if [ ! -f "$SNAPSHOT_DIR/application.apx" ] || [ -L "$SNAPSHOT_DIR/application.apx" ] || [ ! -r "$SNAPSHOT_DIR/application.apx" ]; then
    echo "ERROR [SCR-004]: Materialized snapshot is missing readable application.apx." >&2
    return 1
  fi

  verify_apex_app_identity "$SNAPSHOT_DIR" || return 1

  SNAPSHOT_DIGEST_INITIAL="$(verify_and_hash_snapshot "$SNAPSHOT_DIR" "$EXPECTED_TREE_OID")" || {
    echo "ERROR [SCR-004]: Materialized snapshot failed Git tree parity or deterministic digest verification." >&2
    return 1
  }

  chmod -R a-w "$SNAPSHOT_DIR" 2>/dev/null || true
  write_control_record "SNAPSHOT_VERIFIED" "$SNAPSHOT_DIGEST_INITIAL" || return 1
  CURRENT_STATE="SNAPSHOT_VERIFIED"
  return 0
}

materialize_frozen_source || exit $?

# -----------------------------------------------------------------------------
# Phase F: Snapshot Validation via validate.sh --snapshot (SNAPSHOT_VALIDATED)
# -----------------------------------------------------------------------------
verify_operation_metadata "$SNAPSHOT_DIGEST_INITIAL" || exit $?

echo
echo "▶ Running validation first..."
if ! bash "$ROOT/scripts/validate.sh" --snapshot "$SNAPSHOT_DIR"; then
  echo "❌ Validation failed. Import cancelled." >&2
  exit 1
fi

# Checkpoint 2: Re-verify metadata and snapshot parity immediately after validation
verify_operation_metadata "$SNAPSHOT_DIGEST_INITIAL" || exit $?
digest_post_val="$(verify_and_hash_snapshot "$SNAPSHOT_DIR" "$EXPECTED_TREE_OID")" || {
  echo "ERROR [SCR-004]: Snapshot failed Git parity or digest check after validation." >&2
  exit 1
}
if [ "$digest_post_val" != "$SNAPSHOT_DIGEST_INITIAL" ]; then
  echo "ERROR [SCR-004]: Snapshot digest changed during validation ($SNAPSHOT_DIGEST_INITIAL -> $digest_post_val)." >&2
  exit 1
fi

write_control_record "SNAPSHOT_VALIDATED" "$SNAPSHOT_DIGEST_INITIAL" || exit $?
CURRENT_STATE="SNAPSHOT_VALIDATED"

# -----------------------------------------------------------------------------
# Phase G: Private Pre-Import Recovery Export & Level 2 Verification Helper
# -----------------------------------------------------------------------------
create_and_verify_recovery_export() {
  CURRENT_STATE="RECOVERY_EXPORTING"
  write_control_record "RECOVERY_EXPORTING" "$SNAPSHOT_DIGEST_INITIAL" || return 1

  if [ -e "$BACKUP_OP_DIR" ] || [ -L "$BACKUP_OP_DIR" ]; then
    echo "ERROR [SCR-004]: Recovery backup directory already exists: $BACKUP_OP_DIR" >&2
    return 1
  fi
  mkdir -p "$RECOVERY_STAGE_DIR" || {
    echo "ERROR [SCR-004]: Failed to create recovery backup staging directory: $RECOVERY_STAGE_DIR" >&2
    return 1
  }
  chmod 700 "$BACKUP_OP_DIR" 2>/dev/null || true

  case "$RECOVERY_STAGE_DIR" in
    *\"*|*\\*|*$'\n'*|*$'\r'*|*$'\t'*)
      echo "ERROR [SCR-004]: Recovery backup path contains unsafe characters for SQLcl invocation." >&2
      return 1
      ;;
  esac

  if ! command -v sql >/dev/null 2>&1; then
    echo "ERROR [SCR-004]: SQLcl ('sql') executable not found in PATH." >&2
    return 1
  fi

  local exp_rc=0
  sql -nolog > /dev/null 2>&1 <<SQLEOF || exp_rc=$?
whenever sqlerror exit failure rollback;
whenever oserror exit failure;
connect $SQLCL_CONNECTION
apex export -applicationid $APEX_APP_ID -exptype apexlang -dir "$RECOVERY_STAGE_DIR" -overwrite-files
exit
SQLEOF

  if [ "$exp_rc" -ne 0 ]; then
    if [ "$exp_rc" -eq 130 ] || [ "$exp_rc" -eq 143 ] || [ "$exp_rc" -eq 129 ]; then
      exit "$exp_rc"
    fi
    echo "ERROR [SCR-004]: Pre-import recovery export failed (exit code $exp_rc). Output withheld to protect connection secrets." >&2
    return 1
  fi

  RECOVERY_STATUS="RECOVERY_EXPORT_CREATED"

  # Level 2 Structural Verification (C-04)
  if ! reject_symlinks_and_special_files "$RECOVERY_STAGE_DIR"; then
    echo "ERROR [SCR-004]: Pre-import recovery export contains prohibited symlinks or special files." >&2
    return 1
  fi

  local found_bundles=()
  if [ -f "$RECOVERY_STAGE_DIR/application.apx" ]; then
    found_bundles+=("$RECOVERY_STAGE_DIR")
  fi
  local sub
  for sub in "$RECOVERY_STAGE_DIR"/*; do
    if [ -d "$sub" ] && [ -f "$sub/application.apx" ]; then
      found_bundles+=("$sub")
    fi
  done

  if [ "${#found_bundles[@]}" -eq 0 ]; then
    echo "ERROR [SCR-004]: Pre-import recovery export failed Level 2 structural verification (missing application.apx)." >&2
    return 1
  elif [ "${#found_bundles[@]}" -gt 1 ]; then
    echo "ERROR [SCR-004]: Pre-import recovery export produced ambiguous multiple bundles (${#found_bundles[@]})." >&2
    return 1
  fi

  local rec_payload="${found_bundles[0]}"
  if [ -L "$rec_payload/application.apx" ] || [ ! -f "$rec_payload/application.apx" ] || [ ! -s "$rec_payload/application.apx" ]; then
    echo "ERROR [SCR-004]: Pre-import recovery export application.apx is missing, empty, or a symlink." >&2
    return 1
  fi

  local rec_meta="$rec_payload/deployments/default.json"
  if [ -L "$rec_meta" ] || [ ! -f "$rec_meta" ] || [ ! -r "$rec_meta" ] || [ ! -s "$rec_meta" ]; then
    echo "ERROR [SCR-004]: Pre-import recovery export deployments/default.json is missing, empty, or a symlink." >&2
    return 1
  fi

  verify_apex_app_identity "$rec_payload" || {
    echo "ERROR [SCR-004]: Pre-import recovery export failed application identity verification." >&2
    return 1
  }

  cat > "$MANIFEST_FILE" <<MANEOF || return 1
{"op_id": "$OP_ID", "target_name": "$TARGET_NAME", "app_id": "$APEX_APP_ID", "pinned_commit": "$PINNED_COMMIT", "expected_tree_oid": "$EXPECTED_TREE_OID", "snapshot_digest": "$SNAPSHOT_DIGEST_INITIAL", "recovery_level": "RECOVERY_EXPORT_STRUCTURALLY_VERIFIED", "import_outcome": "PENDING", "created_at": "$CREATED_AT"}
MANEOF

  RECOVERY_STATUS="RECOVERY_EXPORT_STRUCTURALLY_VERIFIED"
  CURRENT_STATE="RECOVERY_VERIFIED"
  write_control_record "RECOVERY_VERIFIED" "$SNAPSHOT_DIGEST_INITIAL" || return 1
  return 0
}

# -----------------------------------------------------------------------------
# Phase H: Option H1 Confirmation & Recovery Export Execution (AUTHORIZED)
# -----------------------------------------------------------------------------
if [ "$AUTO_CONFIRM" -eq 1 ]; then
  echo
  echo "▶ Creating pre-import recovery export..."
  create_and_verify_recovery_export || exit $?
  echo "✅ Pre-import recovery export verified ($RECOVERY_STATUS)."
  echo "▶ Headless confirmation active (--yes): bypassing terminal prompt only."
else
  echo
  echo "══════════════════════════════════════════════"
  echo " Application $APEX_APP_ID ($TARGET_NAME) will be completely replaced."
  echo " Pinned Git commit : $SHORT_COMMIT ($PINNED_COMMIT)"
  echo " Snapshot digest   : $SNAPSHOT_DIGEST_INITIAL"
  echo " Type  IMPORT  to confirm, or anything else to cancel."
  echo "══════════════════════════════════════════════"
  confirm=""
  if ! read -r -p "> " confirm; then
    echo "ERROR [SCR-004]: Non-interactive stdin (EOF) detected without --yes confirmation flag." >&2
    exit 1
  fi
  if [ "$confirm" != "IMPORT" ]; then
    CURRENT_STATE="USER_CANCELLED"
    echo "Cancelled."
    exit 0
  fi

  echo
  echo "▶ Creating pre-import recovery export..."
  create_and_verify_recovery_export || exit $?
  echo "✅ Pre-import recovery export verified ($RECOVERY_STATUS)."
fi

CURRENT_STATE="AUTHORIZED"
write_control_record "AUTHORIZED" "$SNAPSHOT_DIGEST_INITIAL" || exit $?

# -----------------------------------------------------------------------------
# Phase I: Checkpoint 3 — Final Pre-Import Snapshot, Metadata & Lock Recheck
# -----------------------------------------------------------------------------
verify_operation_metadata "$SNAPSHOT_DIGEST_INITIAL" || exit $?

digest_pre_imp="$(verify_and_hash_snapshot "$SNAPSHOT_DIR" "$EXPECTED_TREE_OID")" || {
  echo "ERROR [SCR-004]: Snapshot failed Git parity or digest check immediately before import!" >&2
  exit 1
}
if [ "$digest_pre_imp" != "$SNAPSHOT_DIGEST_INITIAL" ]; then
  echo "ERROR [SCR-004]: Snapshot digest mismatch detected before import ($SNAPSHOT_DIGEST_INITIAL -> $digest_pre_imp)!" >&2
  exit 1
fi

if [ ! -d "$RECOVERY_STAGE_DIR" ] || [ ! -f "$MANIFEST_FILE" ] || [ "$RECOVERY_STATUS" != "RECOVERY_EXPORT_STRUCTURALLY_VERIFIED" ]; then
  echo "ERROR [SCR-004]: Pre-import recovery export evidence is missing or unverified before import!" >&2
  exit 1
fi

case "$SNAPSHOT_DIR" in
  *\"*|*\\*|*$'\n'*|*$'\r'*|*$'\t'*)
    echo "ERROR [SCR-004]: Snapshot path contains unsafe characters for SQLcl invocation." >&2
    exit 1
    ;;
esac

CURRENT_STATE="PRE_IMPORT_VERIFIED"
write_control_record "PRE_IMPORT_VERIFIED" "$SNAPSHOT_DIGEST_INITIAL" || exit $?

# -----------------------------------------------------------------------------
# Phase J: Destructive SQLcl Import Execution (IMPORT_INITIATED)
# -----------------------------------------------------------------------------
CURRENT_STATE="IMPORT_INITIATED"
write_control_record "IMPORT_INITIATED" "$SNAPSHOT_DIGEST_INITIAL" || exit $?

imp_rc=0
sql -nolog > /dev/null 2>&1 <<SQLEOF || imp_rc=$?
whenever sqlerror exit failure rollback;
whenever oserror exit failure;
connect $SQLCL_CONNECTION
-- Prevent requiring login after every import during development
exec apex_application_install.keep_sessions(true);
apex import -input "$SNAPSHOT_DIR"
exit
SQLEOF

if [ "$imp_rc" -ne 0 ]; then
  CURRENT_STATE="RECOVERY_REQUIRED"
  if [ "$imp_rc" -eq 130 ] || [ "$imp_rc" -eq 143 ] || [ "$imp_rc" -eq 129 ]; then
    exit "$imp_rc"
  fi
  echo "ERROR [SCR-004]: SQLcl import process failed (exit code $imp_rc). Output withheld to protect connection secrets." >&2
  exit 1
fi

CURRENT_STATE="IMPORT_SUCCEEDED"
write_control_record "IMPORT_SUCCEEDED" "$SNAPSHOT_DIGEST_INITIAL" || exit $?

cat > "$MANIFEST_FILE" <<MANEOF || exit 1
{"op_id": "$OP_ID", "target_name": "$TARGET_NAME", "app_id": "$APEX_APP_ID", "pinned_commit": "$PINNED_COMMIT", "expected_tree_oid": "$EXPECTED_TREE_OID", "snapshot_digest": "$SNAPSHOT_DIGEST_INITIAL", "recovery_level": "RECOVERY_EXPORT_STRUCTURALLY_VERIFIED", "import_outcome": "IMPORT_SUCCEEDED", "created_at": "$CREATED_AT"}
MANEOF

CURRENT_STATE="COMPLETED"

echo
echo "✅ Import complete (SQLcl reported success)."
echo "   Recovery backup retained at: $BACKUP_OP_DIR"
echo "   Verify the application in the browser before continuing."
exit 0
