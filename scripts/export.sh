#!/usr/bin/env bash
# export.sh — Hardened APEX application export runner (WP-03 / SCR-003)
#
# Foundation for the Export-First rule (CONSTITUTION.md Rule 1 & Rule 3):
# The AI only modifies files that were exported from APEX into Git.
#
# Guarantees:
# - Target containment within apex/apexlang/
# - Inbound deployment identity verification (SCR-002)
# - Scoped Git preservation (fail closed on dirty target)
# - Exclusive target concurrency locking with ownership tracking
# - Private staging workspace (tmp/export/)
# - Fail-closed APEXlang artifact & outbound identity validation
# - Two-phase publication with pristine backup and quarantine rollback
# - Durable evidence retention on RECOVERY_REQUIRED
# - Zero raw SQLcl log files on disk (secret isolation)

set -euo pipefail

ROOT="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." 2>/dev/null && pwd -P)" || {
  echo "ERROR [SCR-003]: Failed to determine repository root." >&2
  exit 1
}

# -----------------------------------------------------------------------------
# Phase A: CLI Argument Validation
# -----------------------------------------------------------------------------
if [ "$#" -gt 1 ]; then
  echo "ERROR [SCR-003]: export.sh accepts at most one argument (target application name)." >&2
  exit 1
fi

if [ "$#" -eq 1 ] && [[ "$1" == -* ]]; then
  echo "ERROR [SCR-003]: Invalid argument: '$1'. Flags are not supported." >&2
  exit 1
fi

# -----------------------------------------------------------------------------
# Source Environment and Path/Identity Libraries
# -----------------------------------------------------------------------------
source "$ROOT/scripts/env.sh" || exit $?
source "$ROOT/scripts/resolve_app_dir.sh" || exit $?

# -----------------------------------------------------------------------------
# Phase B: Export-Local Target Resolution
# -----------------------------------------------------------------------------
BASE_EXPORT_DIR="$ROOT/apex/apexlang"
if [ ! -d "$BASE_EXPORT_DIR" ]; then
  echo "ERROR [SCR-003]: Base APEX directory does not exist: $BASE_EXPORT_DIR" >&2
  exit 1
fi

can_base="$(cd -P "$BASE_EXPORT_DIR" 2>/dev/null && pwd -P)" || {
  echo "ERROR [SCR-003]: Failed to canonicalize base APEX directory: $BASE_EXPORT_DIR" >&2
  exit 1
}

TARGET_NAME=""
if [ "$#" -eq 1 ] && [ -n "$1" ]; then
  TARGET_NAME="$1"
elif [ -n "${APEX_APP_DIR:-}" ]; then
  TARGET_NAME="$APEX_APP_DIR"
else
  # Autodiscovery when exactly one candidate application exists
  found_apx=()
  while IFS= read -r -d '' apx_file; do
    found_apx+=("$apx_file")
  done < <(find "$can_base" -name .git -prune -o -type f -name "application.apx" -print0 2>/dev/null | sort -z)

  count="${#found_apx[@]}"
  if [ "$count" -eq 1 ]; then
    TARGET_NAME="$(basename "$(dirname "${found_apx[0]}")")"
  elif [ "$count" -gt 1 ]; then
    echo "ERROR [SCR-003]: Multiple candidate APEX applications found under $BASE_EXPORT_DIR ($count candidates)." >&2
    echo "Ambiguous target without explicit selection. Provide target name or set APEX_APP_DIR." >&2
    exit 1
  else
    echo "ERROR [SCR-003]: No existing APEX application found under $BASE_EXPORT_DIR." >&2
    echo "Explicit target name required for first-time export." >&2
    exit 1
  fi
fi

# Strict character set whitelist validation on target name
case "$TARGET_NAME" in
  ''|*[^a-zA-Z0-9_-]*)
    echo "ERROR [SCR-003]: Target name '$TARGET_NAME' contains invalid characters. Only alphanumeric, hyphen, and underscore allowed." >&2
    exit 1
    ;;
esac

if [ "$TARGET_NAME" = "." ] || [ "$TARGET_NAME" = ".." ]; then
  echo "ERROR [SCR-003]: Invalid target name: '$TARGET_NAME'." >&2
  exit 1
fi

TARGET_DIR="$BASE_EXPORT_DIR/$TARGET_NAME"

# Symlink rejection
if [ -L "$TARGET_DIR" ]; then
  echo "ERROR [SCR-003]: Target directory must not be a symlink: $TARGET_DIR" >&2
  exit 1
fi

# Canonical containment check
if [ -d "$TARGET_DIR" ]; then
  can_target="$(cd -P "$TARGET_DIR" 2>/dev/null && pwd -P)" || {
    echo "ERROR [SCR-003]: Failed to resolve target path: $TARGET_DIR" >&2
    exit 1
  }
  case "$can_target" in
    "$can_base"/*)
      ;;
    *)
      echo "ERROR [SCR-003]: Target path escapes permitted APEX root ($can_base): $TARGET_DIR" >&2
      exit 1
      ;;
  esac
fi

# -----------------------------------------------------------------------------
# Phase C: Inspect Filesystem for Unresolved Recovery / Lock Conditions
# -----------------------------------------------------------------------------
LOCK_DIR="$ROOT/tmp/export/${TARGET_NAME}.lock"

# Check for existing backups matching this target
shopt -s nullglob
existing_backups=("$BASE_EXPORT_DIR/.${TARGET_NAME}."*.bak)
shopt -u nullglob

if [ "${#existing_backups[@]}" -gt 0 ]; then
  if [ ! -d "$TARGET_DIR" ]; then
    echo "ERROR [SCR-003]: Target '$TARGET_NAME' is missing but backup exists (${existing_backups[0]})." >&2
    echo "Recovery required: restore target manually before exporting." >&2
    exit 1
  else
    echo "ERROR [SCR-003]: Both target '$TARGET_NAME' and backup (${existing_backups[0]}) exist." >&2
    echo "Manual inspection required: resolve existing backup before exporting." >&2
    exit 1
  fi
fi

if [ -d "$LOCK_DIR" ]; then
  if [ -f "$LOCK_DIR/RECOVERY_REQUIRED" ]; then
    echo "ERROR [SCR-003]: Target '$TARGET_NAME' has unresolved RECOVERY_REQUIRED state." >&2
    echo "Manual recovery required before exporting." >&2
    exit 1
  fi
  echo "ERROR [SCR-003]: Target '$TARGET_NAME' is locked ($LOCK_DIR exists). Concurrent export rejected." >&2
  exit 1
fi

# -----------------------------------------------------------------------------
# Git Cleanliness and Target Data Preservation Helper (R-01)
# -----------------------------------------------------------------------------
check_target_git_cleanliness() {
  local rel_target="$1"
  local git_err=0
  local output=""

  if ! git -C "$ROOT" rev-parse --git-dir >/dev/null 2>&1; then
    echo "ERROR [SCR-003]: Git repository not detected; export requires governed Git repository." >&2
    return 1
  fi

  # 1. Unstaged tracked modifications
  git -C "$ROOT" diff --quiet -- "$rel_target" 2>/dev/null
  local diff_rc=$?
  if [ "$diff_rc" -eq 1 ]; then
    echo "ERROR [SCR-003]: Uncommitted changes exist in $rel_target." >&2
    echo "Commit changes (git commit) or discard them before export." >&2
    return 1
  elif [ "$diff_rc" -ne 0 ]; then
    echo "ERROR [SCR-003]: Git command failure while inspecting unstaged changes in $rel_target." >&2
    return 1
  fi

  # 2. Staged tracked modifications
  git -C "$ROOT" diff --cached --quiet -- "$rel_target" 2>/dev/null
  local cached_rc=$?
  if [ "$cached_rc" -eq 1 ]; then
    echo "ERROR [SCR-003]: Staged changes exist in $rel_target." >&2
    echo "Commit changes (git commit) or unstage them before export." >&2
    return 1
  elif [ "$cached_rc" -ne 0 ]; then
    echo "ERROR [SCR-003]: Git command failure while inspecting staged changes in $rel_target." >&2
    return 1
  fi

  # 3. Untracked non-ignored files
  output="$(git -C "$ROOT" status --porcelain -- "$rel_target" 2>/dev/null)" || git_err=$?
  if [ "$git_err" -ne 0 ]; then
    echo "ERROR [SCR-003]: Git command failure while checking status in $rel_target." >&2
    return 1
  fi
  if [ -n "$output" ]; then
    echo "ERROR [SCR-003]: Untracked files exist in $rel_target." >&2
    echo "Clean untracked files before export." >&2
    return 1
  fi

  # 4. Ignored untracked files and directories (R-01: Target Data Preservation)
  output="$(git -C "$ROOT" ls-files --others --ignored --exclude-standard -- "$rel_target" 2>/dev/null)" || git_err=$?
  if [ "$git_err" -ne 0 ]; then
    echo "ERROR [SCR-003]: Git command failure while checking ignored files in $rel_target." >&2
    return 1
  fi
  if [ -n "$output" ]; then
    echo "ERROR [SCR-003]: Ignored files exist in $rel_target that would be destroyed during publication." >&2
    echo "Remove, relocate, or track ignored files before export." >&2
    return 1
  fi

  return 0
}

# -----------------------------------------------------------------------------
# Phase D: Pre-Lock Identity and Git Preservation Gates
# -----------------------------------------------------------------------------
IS_EXISTING_TARGET=0
if [ -d "$TARGET_DIR" ]; then
  IS_EXISTING_TARGET=1

  # Inbound identity safety gate
  verify_apex_app_identity "$TARGET_DIR" || exit $?

  # Scoped Git cleanliness and target data preservation gate (R-01)
  check_target_git_cleanliness "apex/apexlang/$TARGET_NAME" || exit $?
fi

# -----------------------------------------------------------------------------
# Phase E: Allocate Private Workspace & Acquire Concurrency Lock
# -----------------------------------------------------------------------------
CURRENT_STATE="INITIAL"
WORKSPACE_BASE="$ROOT/tmp/export"
mkdir -p "$WORKSPACE_BASE" || {
  echo "ERROR [SCR-003]: Failed to initialize workspace base directory: $WORKSPACE_BASE" >&2
  exit 1
}

WORKSPACE_DIR="$(mktemp -d "$WORKSPACE_BASE/${TARGET_NAME}.run_XXXXXX")" || {
  echo "ERROR [SCR-003]: Failed to allocate private operation workspace." >&2
  exit 1
}
chmod 700 "$WORKSPACE_DIR" 2>/dev/null || true
OP_ID="$(basename "$WORKSPACE_DIR")"
BACKUP_DIR="$BASE_EXPORT_DIR/.${TARGET_NAME}.${OP_ID}.bak"
CURRENT_STATE="WORKSPACE_ALLOCATED"

# -----------------------------------------------------------------------------
# Lock Ownership Verification and Release Helpers (R-02)
# -----------------------------------------------------------------------------
verify_lock_ownership() {
  local lock_dir="$1"
  local expected_op_id="$2"
  local expected_target="$3"

  # Reject empty, non-existent, or symlinked lock directory
  if [ -z "$lock_dir" ] || [ ! -d "$lock_dir" ] || [ -L "$lock_dir" ]; then
    return 1
  fi

  # Never release a lock if RECOVERY_REQUIRED is active
  if [ -f "$lock_dir/RECOVERY_REQUIRED" ]; then
    return 1
  fi

  local owner_file="$lock_dir/owner.json"
  if [ ! -f "$owner_file" ] || [ -L "$owner_file" ] || [ ! -r "$owner_file" ]; then
    return 1
  fi

  local file_content
  file_content="$(cat "$owner_file" 2>/dev/null)" || return 1

  local recorded_op_id=""
  local recorded_target=""

  if [[ "$file_content" =~ \"op_id\"[[:space:]]*:[[:space:]]*\"([^\"]+)\" ]]; then
    recorded_op_id="${BASH_REMATCH[1]}"
  else
    return 1
  fi

  if [[ "$file_content" =~ \"target_name\"[[:space:]]*:[[:space:]]*\"([^\"]+)\" ]]; then
    recorded_target="${BASH_REMATCH[1]}"
  else
    return 1
  fi

  if [ "$recorded_op_id" != "$expected_op_id" ] || [ "$recorded_target" != "$expected_target" ]; then
    return 1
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
    rm -f "$lock_dir/owner.json" 2>/dev/null || true
    if ! rmdir "$lock_dir" 2>/dev/null; then
      echo "WARNING [SCR-003]: Lock directory $lock_dir could not be fully removed (unexpected files present)." >&2
      return 1
    fi
  else
    # Not owned by this operation or recovery required: preserve lock untouched
    return 1
  fi
  return 0
}

# Register Idempotent, Signal-Safe Cleanup Trap
_CLEANUP_INVOKED=0
cleanup_handler() {
  local orig_rc=$?
  if [ "$_CLEANUP_INVOKED" -eq 1 ]; then
    return
  fi
  _CLEANUP_INVOKED=1
  trap '' INT TERM HUP
  set +e

  if [ "${CURRENT_STATE:-}" = "RECOVERY_REQUIRED" ]; then
    echo "CRITICAL [SCR-003]: Export failed in RECOVERY_REQUIRED state." >&2
    echo "  Target:  ${TARGET_DIR:-[UNKNOWN]}" >&2
    echo "  Backup:  ${BACKUP_DIR:-[UNKNOWN]}" >&2
    echo "  Control: ${WORKSPACE_DIR:-[UNKNOWN]}/control.json" >&2
    echo "  Lock:    ${LOCK_DIR:-[UNKNOWN]}" >&2
    exit 1
  fi

  # Rollback handling for existing target
  if [ "${CURRENT_STATE:-}" = "TARGET_BACKED_UP" ] || [ "${CURRENT_STATE:-}" = "TARGET_PROMOTED" ] || [ "${CURRENT_STATE:-}" = "POST_VERIFY_FAILED" ]; then
    if [ -n "${BACKUP_DIR:-}" ] && [ -d "$BACKUP_DIR" ]; then
      if [ -d "$TARGET_DIR" ]; then
        if ! mv "$TARGET_DIR" "$WORKSPACE_DIR/quarantine_${OP_ID}.bad" 2>/dev/null; then
          CURRENT_STATE="RECOVERY_REQUIRED"
          [ -n "${LOCK_DIR:-}" ] && [ -d "$LOCK_DIR" ] && echo "RECOVERY_REQUIRED" > "$LOCK_DIR/RECOVERY_REQUIRED"
          echo "CRITICAL [SCR-003]: RECOVERY_REQUIRED: Failed to quarantine defective target! Original backup preserved at $BACKUP_DIR" >&2
          exit 1
        fi
      fi
      if [ ! -d "$TARGET_DIR" ] && mv "$BACKUP_DIR" "$TARGET_DIR" 2>/dev/null; then
        if verify_apex_app_identity "$TARGET_DIR" 2>/dev/null && [ -s "$TARGET_DIR/application.apx" ]; then
          echo "WARNING [SCR-003]: Publication aborted; target successfully restored from backup." >&2
        else
          CURRENT_STATE="RECOVERY_REQUIRED"
          [ -n "${LOCK_DIR:-}" ] && [ -d "$LOCK_DIR" ] && echo "RECOVERY_REQUIRED" > "$LOCK_DIR/RECOVERY_REQUIRED"
          echo "CRITICAL [SCR-003]: RECOVERY_REQUIRED: Restored target failed identity verification!" >&2
          exit 1
        fi
      else
        CURRENT_STATE="RECOVERY_REQUIRED"
        [ -n "${LOCK_DIR:-}" ] && [ -d "$LOCK_DIR" ] && echo "RECOVERY_REQUIRED" > "$LOCK_DIR/RECOVERY_REQUIRED"
        echo "CRITICAL [SCR-003]: RECOVERY_REQUIRED: Rollback move failed! Backup preserved at $BACKUP_DIR" >&2
        exit 1
      fi
    fi
  fi

  # First-time export cleanup if verify failed
  if [ "${CURRENT_STATE:-}" = "FIRST_TIME_VERIFY_FAILED" ]; then
    if [ -d "$TARGET_DIR" ]; then
      mv "$TARGET_DIR" "$WORKSPACE_DIR/quarantine_${OP_ID}.bad" 2>/dev/null || rm -rf "$TARGET_DIR" 2>/dev/null || true
      echo "WARNING [SCR-003]: First-time export failed verification; invalid target unlinked." >&2
    fi
  fi

  # Purge backup if publication succeeded
  if [ "${CURRENT_STATE:-}" = "PUBLICATION_VERIFIED" ] || [ "${CURRENT_STATE:-}" = "COMPLETED" ]; then
    if [ -n "${BACKUP_DIR:-}" ] && [ -d "$BACKUP_DIR" ]; then
      if ! rm -rf "$BACKUP_DIR" 2>/dev/null; then
        echo "WARNING [SCR-003]: Publication succeeded but backup removal failed: $BACKUP_DIR" >&2
      fi
    fi
  fi

  # Purge workspace strictly owned by current OP_ID
  if [ -n "${WORKSPACE_DIR:-}" ] && [ -d "$WORKSPACE_DIR" ]; then
    rm -rf "$WORKSPACE_DIR" 2>/dev/null || true
  fi

  # Release lock strictly owned by current OP_ID (R-02)
  if [ -n "${LOCK_DIR:-}" ] && [ -d "$LOCK_DIR" ]; then
    release_exclusive_lock "$LOCK_DIR" "$OP_ID" "$TARGET_NAME" || true
  fi

  local final_rc=$orig_rc
  if [ "$CURRENT_STATE" != "COMPLETED" ] && [ "$orig_rc" -eq 0 ]; then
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
  echo "ERROR [SCR-003]: Target '$TARGET_NAME' is locked ($LOCK_DIR exists). Concurrent export rejected." >&2
  exit 1
fi
CURRENT_STATE="LOCK_ACQUIRED"

cat > "$LOCK_DIR/owner.json" <<OWNEREOF
{"op_id": "$OP_ID", "target_name": "$TARGET_NAME", "pid": $$, "created_at": "$(date -u +%FT%TZ 2>/dev/null || date)"}
OWNEREOF

# Revalidate Target State Under Active Lock (R-01 & R-02)
if [ "$IS_EXISTING_TARGET" -eq 1 ]; then
  verify_apex_app_identity "$TARGET_DIR" || exit $?
  check_target_git_cleanliness "apex/apexlang/$TARGET_NAME" || exit $?
else
  if [ -e "$TARGET_DIR" ]; then
    echo "ERROR [SCR-003]: Target appeared unexpectedly during lock window: $TARGET_DIR" >&2
    exit 1
  fi
fi

# Write Operation Control Record
cat > "$WORKSPACE_DIR/control.json" <<CTRLEOF
{"op_id": "$OP_ID", "target_name": "$TARGET_NAME", "target_path": "$TARGET_DIR", "backup_path": "$BACKUP_DIR", "app_id": "$APEX_APP_ID", "pid": $$, "state": "STAGING", "timestamp": "$(date -u +%FT%TZ 2>/dev/null || date)"}
CTRLEOF

# -----------------------------------------------------------------------------
# Phase F: SQLcl Execution in Isolated Staging (Zero Persistent Raw Logs)
# -----------------------------------------------------------------------------
STAGING_DIR="$WORKSPACE_DIR/staging"
mkdir -p "$STAGING_DIR"

echo "──────────────────────────────────────────────"
echo " APEXlang Export"
echo "  connection : [CONFIGURED]"
echo "  app id     : $APEX_APP_ID"
echo "  target     : $TARGET_DIR"
echo "──────────────────────────────────────────────"

sql_rc=0
sql -nolog > /dev/null 2>&1 <<SQLEOF || sql_rc=$?
whenever sqlerror exit failure rollback;
whenever oserror exit failure;
connect $SQLCL_CONNECTION
apex export -applicationid $APEX_APP_ID -exptype apexlang -dir "$STAGING_DIR" -overwrite-files
exit
SQLEOF

if [ "$sql_rc" -ne 0 ]; then
  if [ "$sql_rc" -eq 130 ] || [ "$sql_rc" -eq 143 ] || [ "$sql_rc" -eq 129 ]; then
    exit "$sql_rc"
  fi
  echo "ERROR [SCR-003]: SQLcl export process failed (exit code $sql_rc). Output withheld to protect connection secrets." >&2
  exit 1
fi

# -----------------------------------------------------------------------------
# Phase G: Fail-Closed Artifact & Deployment Identity Verification
# -----------------------------------------------------------------------------
found_bundles=()
if [ -f "$STAGING_DIR/application.apx" ]; then
  found_bundles+=("$STAGING_DIR")
fi
for sub in "$STAGING_DIR"/*; do
  if [ -d "$sub" ] && [ -f "$sub/application.apx" ]; then
    found_bundles+=("$sub")
  fi
done

if [ "${#found_bundles[@]}" -eq 0 ]; then
  echo "ERROR [SCR-003]: SQLcl completed successfully but failed to generate a valid APEXlang export for application $APEX_APP_ID (missing application.apx)." >&2
  exit 1
elif [ "${#found_bundles[@]}" -gt 1 ]; then
  echo "ERROR [SCR-003]: Ambiguous SQLcl output: multiple application bundles generated in staging (${#found_bundles[@]} bundles)." >&2
  exit 1
fi

PAYLOAD_DIR="${found_bundles[0]}"

# Validate application.apx
if [ -L "$PAYLOAD_DIR/application.apx" ] || [ ! -f "$PAYLOAD_DIR/application.apx" ]; then
  echo "ERROR [SCR-003]: Exported application.apx is invalid or a symlink." >&2
  exit 1
fi
if [ ! -s "$PAYLOAD_DIR/application.apx" ]; then
  echo "ERROR [SCR-003]: Exported application.apx is empty (0 bytes)." >&2
  exit 1
fi

# Validate deployment identity metadata
meta_file="$PAYLOAD_DIR/deployments/default.json"
if [ -L "$meta_file" ] || [ ! -f "$meta_file" ] || [ ! -r "$meta_file" ]; then
  echo "ERROR [SCR-003]: Exported deployment metadata is missing or a symlink: $meta_file" >&2
  exit 1
fi

verify_apex_app_identity "$PAYLOAD_DIR" || exit $?

# Reject any symlinks inside the export payload
if [ -n "$(find "$PAYLOAD_DIR" -type l 2>/dev/null)" ]; then
  echo "ERROR [SCR-003]: Export payload contains prohibited symbolic links." >&2
  exit 1
fi

# -----------------------------------------------------------------------------
# Phase H: Controlled Two-Phase Publication
# -----------------------------------------------------------------------------
if [ "$IS_EXISTING_TARGET" -eq 1 ]; then
  # Revalidate destructive preconditions immediately before target backup (R-01)
  check_target_git_cleanliness "apex/apexlang/$TARGET_NAME" || exit $?

  CURRENT_STATE="TARGET_BACKED_UP"
  mv "$TARGET_DIR" "$BACKUP_DIR" || {
    echo "ERROR [SCR-003]: Failed to move existing target to backup directory: $BACKUP_DIR" >&2
    exit 1
  }

  mv "$PAYLOAD_DIR" "$TARGET_DIR" || {
    echo "ERROR [SCR-003]: Failed to promote staging payload to target directory: $TARGET_DIR" >&2
    exit 1
  }
  CURRENT_STATE="TARGET_PROMOTED"

  # Post-publication verification on target directory
  if ! verify_apex_app_identity "$TARGET_DIR" 2>/dev/null || [ ! -s "$TARGET_DIR/application.apx" ]; then
    CURRENT_STATE="POST_VERIFY_FAILED"
    echo "ERROR [SCR-003]: Post-publication verification failed on target: $TARGET_DIR" >&2
    exit 1
  fi

  CURRENT_STATE="PUBLICATION_VERIFIED"
  if ! rm -rf "$BACKUP_DIR" 2>/dev/null; then
    echo "WARNING [SCR-003]: Publication succeeded but backup removal failed: $BACKUP_DIR" >&2
  fi
  CURRENT_STATE="COMPLETED"
else
  # First-time export (Target did not previously exist)
  CURRENT_STATE="TARGET_PROMOTED"
  mv "$PAYLOAD_DIR" "$TARGET_DIR" || {
    echo "ERROR [SCR-003]: Failed to promote staging payload to new target directory: $TARGET_DIR" >&2
    exit 1
  }

  # Post-publication verification on new target directory
  if ! verify_apex_app_identity "$TARGET_DIR" 2>/dev/null || [ ! -s "$TARGET_DIR/application.apx" ]; then
    CURRENT_STATE="FIRST_TIME_VERIFY_FAILED"
    echo "ERROR [SCR-003]: Post-publication verification failed on new target: $TARGET_DIR" >&2
    exit 1
  fi

  CURRENT_STATE="COMPLETED"
fi

echo
echo "✅ Export complete."
echo "   Next step:  git add apex/apexlang && git commit -m 'export: baseline'"
echo "   Then the BUILDER can modify these files."
exit 0
