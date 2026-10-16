#!/usr/bin/env bash
# validate.sh — Hardened APEXlang validation runner (WP-04 / SCR-004)
#
# Supports:
#   1. Public validation mode:
#        bash scripts/validate.sh [target]
#      Resolves target inside apex/apexlang/ via frozen WP-02 resolver.
#   2. Constrained internal snapshot mode:
#        bash scripts/validate.sh --snapshot <snapshot_dir>
#      Validates only an active, lock-bound import snapshot at:
#        $ROOT/tmp/import/<OP_ID>/frozen_source
#
# Security & safety guarantees:
# - Preserves WP-01 (env.sh) and WP-02 (resolve_app_dir.sh) contracts
# - Enforces F-01 snapshot path grammar, control.json, and active lock linkage
# - Enforces P-03 strict flat-JSON metadata parsing (rejects duplicate/unknown keys)
# - Rejects symlinks and special files in target/snapshot path and tree
# - Suppresses raw SQLcl stdout/stderr to prevent credential leakage (F-04)

set -euo pipefail

ROOT="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." 2>/dev/null && pwd -P)" || {
  echo "ERROR [SCR-004]: Failed to determine repository root." >&2
  exit 1
}

# -----------------------------------------------------------------------------
# Phase A: CLI Argument Validation
# -----------------------------------------------------------------------------
IS_SNAPSHOT_MODE=0
SNAPSHOT_ARG=""
TARGET_ARG=""

if [ "$#" -eq 0 ]; then
  IS_SNAPSHOT_MODE=0
elif [ "$1" = "--snapshot" ]; then
  if [ "$#" -ne 2 ] || [ -z "${2:-}" ]; then
    echo "ERROR [SCR-004]: validate.sh --snapshot requires exactly one snapshot directory argument (at most one argument after --snapshot)." >&2
    exit 1
  fi
  IS_SNAPSHOT_MODE=1
  SNAPSHOT_ARG="$2"
elif [[ "$1" == -* ]]; then
  echo "ERROR [SCR-004]: Invalid option '$1'. validate.sh accepts at most one argument (application directory override) or --snapshot <dir>." >&2
  exit 1
elif [ "$#" -gt 1 ]; then
  echo "ERROR [SCR-002]: validate.sh accepts at most one argument (application directory override)." >&2
  exit 1
else
  IS_SNAPSHOT_MODE=0
  TARGET_ARG="$1"
fi

# -----------------------------------------------------------------------------
# Source Frozen Environment and Resolver Baselines (WP-01 & WP-02)
# -----------------------------------------------------------------------------
source "$ROOT/scripts/env.sh" || exit $?
source "$ROOT/scripts/resolve_app_dir.sh" || exit $?

# -----------------------------------------------------------------------------
# Strict Flat-JSON Metadata Validator (P-03)
# -----------------------------------------------------------------------------
# Parses a flat JSON object {"key": "str" | int, ...} from a regular non-symlink
# file (1..4096 bytes, no NUL bytes). Rejects duplicate keys, unknown keys,
# nested structures, trailing commas, unescaped control chars, and syntax errors.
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

    # Check allowed keys
    case " $allowed_keys_space " in
      *" $key "*) ;;
      *) return 1 ;;
    esac

    # Reject duplicate keys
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

  # Check required keys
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

# -----------------------------------------------------------------------------
# Tree Safety Helper (Reject Symlinks and Special Files)
# -----------------------------------------------------------------------------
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
# Phase B: Target / Snapshot Resolution & Ownership Verification
# -----------------------------------------------------------------------------
APP_DIR=""

if [ "$IS_SNAPSHOT_MODE" -eq 1 ]; then
  # F-01: Constrained Snapshot Validation Mode
  # Must match exact grammar: $ROOT/tmp/import/<OP_ID>/frozen_source
  if [ -L "$ROOT/tmp" ] || [ ! -d "$ROOT/tmp" ] || [ -L "$ROOT/tmp/import" ] || [ ! -d "$ROOT/tmp/import" ]; then
    echo "ERROR [SCR-004]: Import workspace base directory is missing or a symlink." >&2
    exit 1
  fi

  if [ -L "$SNAPSHOT_ARG" ] || [ ! -d "$SNAPSHOT_ARG" ]; then
    echo "ERROR [SCR-004]: Snapshot directory does not exist or is a symlink: $SNAPSHOT_ARG" >&2
    exit 1
  fi

  parent_arg="$(dirname "$SNAPSHOT_ARG")"
  if [ -L "$parent_arg" ] || [ ! -d "$parent_arg" ]; then
    echo "ERROR [SCR-004]: Snapshot operation directory is invalid or a symlink: $parent_arg" >&2
    exit 1
  fi

  can_import_base="$(cd -P "$ROOT/tmp/import" 2>/dev/null && pwd -P)" || {
    echo "ERROR [SCR-004]: Failed to canonicalize import workspace base." >&2
    exit 1
  }
  can_snap="$(cd -P "$SNAPSHOT_ARG" 2>/dev/null && pwd -P)" || {
    echo "ERROR [SCR-004]: Failed to canonicalize snapshot directory: $SNAPSHOT_ARG" >&2
    exit 1
  }

  snap_leaf="$(basename "$can_snap")"
  op_dir="$(dirname "$can_snap")"
  op_parent="$(dirname "$op_dir")"
  op_id="$(basename "$op_dir")"

  if [ "$snap_leaf" != "frozen_source" ] || [ "$op_parent" != "$can_import_base" ]; then
    echo "ERROR [SCR-004]: Snapshot path violates required grammar ($can_import_base/<OP_ID>/frozen_source): $SNAPSHOT_ARG" >&2
    exit 1
  fi

  if [[ ! "$op_id" =~ ^([a-zA-Z0-9_-]+)\.run_[a-zA-Z0-9]{6,}$ ]]; then
    echo "ERROR [SCR-004]: Invalid snapshot operation ID format: $op_id" >&2
    exit 1
  fi
  snap_target="${BASH_REMATCH[1]}"
  if [ "$snap_target" = "." ] || [ "$snap_target" = ".." ]; then
    echo "ERROR [SCR-004]: Invalid target name in operation ID: $snap_target" >&2
    exit 1
  fi

  # Verify control.json in operation workspace (P-03)
  control_file="$op_dir/control.json"
  if ! parse_flat_json_metadata "$control_file" \
    "op_id target_name app_id operation pinned_commit expected_tree_oid snapshot_digest pid state created_at" \
    "op_id target_name app_id operation pinned_commit expected_tree_oid snapshot_digest pid state created_at"; then
    echo "ERROR [SCR-004]: Missing or malformed operation control metadata: $control_file" >&2
    exit 1
  fi

  ctrl_op_id="$_META_OP_ID"
  ctrl_target="$_META_TARGET_NAME"
  ctrl_app_id="$_META_APP_ID"
  ctrl_operation="$_META_OPERATION"
  ctrl_commit="$_META_PINNED_COMMIT"
  ctrl_tree="$_META_EXPECTED_TREE_OID"
  ctrl_digest="$_META_SNAPSHOT_DIGEST"
  ctrl_pid="$_META_PID"
  ctrl_state="$_META_STATE"
  ctrl_created="$_META_CREATED_AT"

  if [ "$ctrl_op_id" != "$op_id" ] || [ "$ctrl_target" != "$snap_target" ] || [ "$ctrl_app_id" != "${APEX_APP_ID:-}" ] || [ "$ctrl_operation" != "import" ]; then
    echo "ERROR [SCR-004]: Snapshot control.json identity mismatch for operation '$op_id'." >&2
    exit 1
  fi

  if [[ ! "$ctrl_commit" =~ ^[0-9a-f]{40}$ ]] || [[ ! "$ctrl_tree" =~ ^[0-9a-f]{40}$ ]] || [[ ! "$ctrl_digest" =~ ^[0-9a-f]{64}$ ]] || [ -z "$ctrl_state" ] || [ -z "$ctrl_created" ]; then
    echo "ERROR [SCR-004]: Snapshot control.json provenance fields are invalid." >&2
    exit 1
  fi

  # Verify matching active shared target lock in $ROOT/tmp/export/<TARGET_NAME>.lock
  lock_dir="$ROOT/tmp/export/${snap_target}.lock"
  if [ -L "$ROOT/tmp/export" ] || [ ! -d "$lock_dir" ] || [ -L "$lock_dir" ]; then
    echo "ERROR [SCR-004]: Active target lock is missing or invalid for snapshot validation: $lock_dir" >&2
    exit 1
  fi

  if [ -e "$lock_dir/RECOVERY_REQUIRED" ] || [ -L "$lock_dir/RECOVERY_REQUIRED" ]; then
    echo "ERROR [SCR-004]: Target '$snap_target' is in RECOVERY_REQUIRED state; refusing snapshot validation." >&2
    exit 1
  fi

  if ! parse_flat_json_metadata "$lock_dir/owner.json" \
    "op_id target_name operation pid created_at" \
    "op_id target_name pid created_at"; then
    echo "ERROR [SCR-004]: Target lock owner.json is missing or malformed: $lock_dir/owner.json" >&2
    exit 1
  fi

  if [ "$_META_OP_ID" != "$op_id" ] || [ "$_META_TARGET_NAME" != "$snap_target" ] || [ "$_META_PID" != "$ctrl_pid" ] || [ -z "$_META_CREATED_AT" ]; then
    echo "ERROR [SCR-004]: Target lock ownership mismatch against snapshot operation '$op_id'." >&2
    exit 1
  fi
  if [ -n "$_META_OPERATION" ] && [ "$_META_OPERATION" != "import" ]; then
    echo "ERROR [SCR-004]: Target lock operation type is not 'import'." >&2
    exit 1
  fi

  APP_DIR="$can_snap"
else
  # Public Mode: reject direct symlink target before resolving
  if [ -n "$TARGET_ARG" ]; then
    if [ -L "$ROOT/apex/apexlang/$TARGET_ARG" ] || [ -L "$ROOT/$TARGET_ARG" ] || [ -L "$TARGET_ARG" ]; then
      echo "ERROR [SCR-004]: Target application directory must not be a symlink: $TARGET_ARG" >&2
      exit 1
    fi
  fi

  APP_DIR="$(resolve_apex_app_dir "$ROOT" "${TARGET_ARG:-${APEX_APP_DIR:-}}")" || exit $?
fi

# Identity safety gate (WP-02-R1 / SCR-002)
verify_apex_app_identity "$APP_DIR" || exit $?

# Reject symlinks and special files anywhere inside the application directory
if ! reject_symlinks_and_special_files "$APP_DIR"; then
  echo "ERROR [SCR-004]: Application directory contains prohibited symbolic links or special files: $APP_DIR" >&2
  exit 1
fi

if [ ! -d "$APP_DIR" ] || [ ! -f "$APP_DIR/application.apx" ] || [ ! -r "$APP_DIR/application.apx" ] || [ -z "$(ls -A "$APP_DIR" 2>/dev/null)" ]; then
  echo "ERROR [SCR-004]: No valid APEXlang files found in $APP_DIR" >&2
  echo "   Run scripts/export.sh first." >&2
  exit 1
fi

# -----------------------------------------------------------------------------
# Phase C: Path Safety & Secret-Safe SQLcl Validation (F-04)
# -----------------------------------------------------------------------------
case "$APP_DIR" in
  *\"*|*\\*|*$'\n'*|*$'\r'*|*$'\t'*)
    echo "ERROR [SCR-004]: Application path contains unsafe characters for SQLcl invocation." >&2
    exit 1
    ;;
esac

if ! command -v sql >/dev/null 2>&1; then
  echo "ERROR [SCR-004]: SQLcl ('sql') executable not found in PATH." >&2
  exit 1
fi

echo "──────────────────────────────────────────────"
echo " APEXlang Validate"
echo "  target : $APP_DIR"
echo "  app id (verified) : $VERIFIED_APP_ID"
echo "──────────────────────────────────────────────"

sql_rc=0
sql -nolog > /dev/null 2>&1 <<SQLEOF || sql_rc=$?
whenever sqlerror exit failure rollback;
whenever oserror exit failure;
connect $SQLCL_CONNECTION
apex validate -input "$APP_DIR"
exit
SQLEOF

echo
if [ "$sql_rc" -eq 0 ]; then
  echo "✅ Validation succeeded."
  echo "   Next step: git commit, then (with explicit approval) scripts/import.sh"
  exit 0
else
  if [ "$sql_rc" -eq 130 ] || [ "$sql_rc" -eq 143 ] || [ "$sql_rc" -eq 129 ]; then
    exit "$sql_rc"
  fi
  echo "ERROR [SCR-004]: SQLcl validation process failed (exit code $sql_rc). Output withheld to protect connection secrets." >&2
  echo "❌ Validation failed. Do not import." >&2
  exit 1
fi
