#!/usr/bin/env bash
# env.sh - shared environment settings for all scripts
#
# Copy scripts/env.local.template.sh to scripts/env.local.sh and edit the values there.
# scripts/env.local.sh is Git-ignored (never commit your connection data).

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# ── Default values ────────────────────────────────
SQLCL_CONNECTION="${SQLCL_CONNECTION:-apexlab}"   # Saved connection name in SQLcl
APEX_WORKSPACE="${APEX_WORKSPACE:-APEXLAB}"
APEX_APP_ID="${APEX_APP_ID:-100}"
# ─────────────────────────────────────────────────

# Secure declarative loader (SCR-001).
# Parses a KEY="VALUE" configuration file strictly as data. The file is
# NEVER sourced or executed. Staged values are exported only after every
# check passes. Return codes: 0 loaded (an absent or empty file also
# returns 0 and changes nothing), 1 environment/encoding/tool failure,
# 2 grammar failure, 128+N abort after signal N (129 HUP, 130 INT,
# 143 TERM).
load_declarative_env() {
  local config_file="$1"

  # 1. Symlink and file-type checks. These run before the copy and are
  # best effort: they cannot close a swap race against a hostile writer,
  # but the copied bytes below are still validated as data only.
  if [ -L "$config_file" ]; then
    echo "ERROR [SCR-001]: Configuration path is a symlink: $config_file" >&2
    return 1
  fi

  if [ ! -e "$config_file" ]; then
    return 0
  fi

  if [ ! -f "$config_file" ]; then
    echo "ERROR [SCR-001]: Configuration path is not a regular file: $config_file" >&2
    return 1
  fi

  if [ ! -r "$config_file" ]; then
    echo "ERROR [SCR-001]: Configuration file is not readable: $config_file" >&2
    return 1
  fi

  # 2. Allocate a permission-restricted temporary snapshot.
  # All validation and parsing read this copy, never the original path.
  local tmp_snapshot
  tmp_snapshot=$(mktemp -t apex_env_XXXXXX 2>/dev/null)
  if [ -z "$tmp_snapshot" ] || [ ! -f "$tmp_snapshot" ]; then
    echo "ERROR [SCR-001]: Failed to allocate secure temporary snapshot." >&2
    return 1
  fi

  chmod 600 "$tmp_snapshot" || {
    rm -f "$tmp_snapshot"
    echo "ERROR [SCR-001]: Failed to set permissions on temporary snapshot." >&2
    return 1
  }

  # 3. Save caller signal handlers and arm snapshot cleanup (F-A1).
  # No named cleanup function is created, so no stale callable survives
  # after return. Each frame keeps its snapshot path and saved handlers
  # in its own locals; the trap strings below resolve them through
  # dynamic scope while the frame is active. A nested invocation therefore
  # saves the outer frame's trap strings and reinstalls them on finish.
  local _prev_hup _prev_int _prev_term
  _prev_hup=$(trap -p HUP)
  _prev_int=$(trap -p INT)
  _prev_term=$(trap -p TERM)

  # Build the cleanup program eagerly while the saved values are in
  # scope, so trap-time execution never depends on expired variables.
  # Each clause restores the exact saved handler, or the default trap
  # state when nothing was installed.
  local _restore_cmd='rm -f "$tmp_snapshot"'
  if [ -n "$_prev_hup" ]; then
    _restore_cmd="$_restore_cmd; eval $(printf '%q' "$_prev_hup")"
  else
    _restore_cmd="$_restore_cmd; trap - HUP"
  fi
  if [ -n "$_prev_int" ]; then
    _restore_cmd="$_restore_cmd; eval $(printf '%q' "$_prev_int")"
  else
    _restore_cmd="$_restore_cmd; trap - INT"
  fi
  if [ -n "$_prev_term" ]; then
    _restore_cmd="$_restore_cmd; eval $(printf '%q' "$_prev_term")"
  else
    _restore_cmd="$_restore_cmd; trap - TERM"
  fi

  # Interrupt flags (F-A2). A handler removes the snapshot pathname,
  # restores the caller traps, and records the signal; the loader checks
  # the flag after every interruptible step and aborts with 128+signo
  # instead of resuming. No EXIT trap is installed. No unconditional exit
  # is used: a sourcing caller is never terminated, only the load fails.
  # By design this cannot cover SIGKILL, process crash, or power loss.
  local _apex_interrupted=0 _apex_sig=0
  trap '_apex_interrupted=1; _apex_sig=1; eval "$_restore_cmd"' HUP
  trap '_apex_interrupted=1; _apex_sig=2; eval "$_restore_cmd"' INT
  trap '_apex_interrupted=1; _apex_sig=15; eval "$_restore_cmd"' TERM

  # Single-exit funnel: every failure below sets load_rc and breaks out,
  # so snapshot cleanup and trap restoration happen at exactly one place.
  local load_rc=0
  while :; do

    # Copy at most 4097 bytes so oversize input is always detected.
    if ! dd if="$config_file" of="$tmp_snapshot" bs=1 count=4097 2>/dev/null; then
      echo "ERROR [SCR-001]: Failed to acquire configuration snapshot." >&2
      load_rc=1
      break
    fi
    if [ "$_apex_interrupted" -ne 0 ]; then
      echo "ERROR [SCR-001]: Configuration load interrupted by signal $_apex_sig; no values applied." >&2
      load_rc=$((128 + _apex_sig))
      break
    fi

    # 4. File-size and encoding gates (F-A3). No validation tool is
    # trusted without an explicit status check: a tool failure returns
    # nonzero and is never mistaken for EOF or a clean check.
    local file_bytes
    if ! file_bytes=$(LC_ALL=C wc -c < "$tmp_snapshot" 2>/dev/null) || [ -z "$file_bytes" ]; then
      echo "ERROR [SCR-001]: Failed to inspect configuration file size." >&2
      load_rc=1
      break
    fi
    # Strip incidental whitespace.
    file_bytes="${file_bytes//[[:space:]]/}"

    case "$file_bytes" in
      ''|*[!0-9]*)
        echo "ERROR [SCR-001]: File size check returned a non-numeric value." >&2
        load_rc=1
        break
        ;;
    esac

    if [ "$file_bytes" -gt 4096 ]; then
      echo "ERROR [SCR-001]: Configuration file exceeds maximum size (4096 bytes)." >&2
      load_rc=1
      break
    fi
    if [ "$_apex_interrupted" -ne 0 ]; then
      echo "ERROR [SCR-001]: Configuration load interrupted by signal $_apex_sig; no values applied." >&2
      load_rc=$((128 + _apex_sig))
      break
    fi

    # UTF-8 BOM check (0xEF 0xBB 0xBF). Every pipeline stage is verified
    # through PIPESTATUS, independent of the caller's shell options.
    local bom_hex _p0 _p1 _p2
    bom_hex=$(LC_ALL=C head -c 3 "$tmp_snapshot" 2>/dev/null | LC_ALL=C od -An -tx1 2>/dev/null | LC_ALL=C tr -d ' \n' 2>/dev/null)
    _p0="${PIPESTATUS[0]:-}" _p1="${PIPESTATUS[1]:-}" _p2="${PIPESTATUS[2]:-}"
    if [ -z "$_p0" ] || [ "$_p0" -ne 0 ] || [ "$_p1" -ne 0 ] || [ "$_p2" -ne 0 ]; then
      echo "ERROR [SCR-001]: Byte inspection pipeline failed." >&2
      load_rc=1
      break
    fi
    if [ "$bom_hex" = "efbbbf" ]; then
      echo "ERROR [SCR-001]: UTF-8 BOM detected. Configuration must be ASCII without BOM." >&2
      load_rc=1
      break
    fi

    # NUL byte (0x00) check through an isolated validation buffer.
    local tr_tmp
    tr_tmp=$(mktemp -t apex_tr_XXXXXX 2>/dev/null)
    if [ -z "$tr_tmp" ] || [ ! -f "$tr_tmp" ]; then
      echo "ERROR [SCR-001]: Failed to allocate validation buffer." >&2
      load_rc=1
      break
    fi

    if ! LC_ALL=C tr -d '\0' < "$tmp_snapshot" > "$tr_tmp" 2>/dev/null; then
      rm -f "$tr_tmp"
      echo "ERROR [SCR-001]: Byte sanitization command failed." >&2
      load_rc=1
      break
    fi
    local non_nul_bytes
    if ! non_nul_bytes=$(LC_ALL=C wc -c < "$tr_tmp" 2>/dev/null) || [ -z "$non_nul_bytes" ]; then
      rm -f "$tr_tmp"
      echo "ERROR [SCR-001]: Byte measurement command failed." >&2
      load_rc=1
      break
    fi
    rm -f "$tr_tmp"
    non_nul_bytes="${non_nul_bytes//[[:space:]]/}"

    if [ "$non_nul_bytes" != "$file_bytes" ]; then
      echo "ERROR [SCR-001]: Configuration file contains prohibited NUL bytes." >&2
      load_rc=1
      break
    fi
    if [ "$_apex_interrupted" -ne 0 ]; then
      echo "ERROR [SCR-001]: Configuration load interrupted by signal $_apex_sig; no values applied." >&2
      load_rc=$((128 + _apex_sig))
      break
    fi

    # Non-ASCII and prohibited control-byte check. Only TAB, CR, LF and
    # printable ASCII (octal 040-176) are allowed.
    tr_tmp=$(mktemp -t apex_tr_XXXXXX 2>/dev/null)
    if [ -z "$tr_tmp" ] || [ ! -f "$tr_tmp" ]; then
      echo "ERROR [SCR-001]: Failed to allocate validation buffer." >&2
      load_rc=1
      break
    fi

    if ! LC_ALL=C tr -d '\t\r\n\040-\176' < "$tmp_snapshot" > "$tr_tmp" 2>/dev/null; then
      rm -f "$tr_tmp"
      echo "ERROR [SCR-001]: Character validation command failed." >&2
      load_rc=1
      break
    fi
    local prohibited_bytes
    if ! prohibited_bytes=$(LC_ALL=C wc -c < "$tr_tmp" 2>/dev/null) || [ -z "$prohibited_bytes" ]; then
      rm -f "$tr_tmp"
      echo "ERROR [SCR-001]: Byte measurement command failed." >&2
      load_rc=1
      break
    fi
    rm -f "$tr_tmp"
    prohibited_bytes="${prohibited_bytes//[[:space:]]/}"

    if [ "$prohibited_bytes" != "0" ]; then
      echo "ERROR [SCR-001]: Configuration file contains non-ASCII or prohibited control bytes." >&2
      load_rc=1
      break
    fi
    if [ "$_apex_interrupted" -ne 0 ]; then
      echo "ERROR [SCR-001]: Configuration load interrupted by signal $_apex_sig; no values applied." >&2
      load_rc=$((128 + _apex_sig))
      break
    fi

    # 5. Grammar validation and staged parsing from the trusted snapshot.
    # The trailing guard accepts a valid final line without a newline.
    local stage_SQLCL_CONNECTION=""
    local stage_APEX_WORKSPACE=""
    local stage_APEX_APP_ID=""
    local seen_conn=0 seen_ws=0 seen_app=0
    local line_num=0 raw_line line k v

    while IFS= read -r raw_line || [ -n "$raw_line" ]; do
      if [ "$_apex_interrupted" -ne 0 ]; then
        echo "ERROR [SCR-001]: Configuration load interrupted by signal $_apex_sig; no values applied." >&2
        load_rc=$((128 + _apex_sig))
        break 2
      fi
      line_num=$((line_num + 1))

      # Line-length gate.
      if [ ${#raw_line} -gt 512 ]; then
        echo "ERROR [SCR-001]: Line $line_num exceeds maximum allowed length (512 bytes)." >&2
        load_rc=2
        break 2
      fi

      # Strip a trailing CR to support CRLF line endings.
      line="${raw_line%$'\r'}"

      # Reject an embedded CR anywhere else in the line.
      case "$line" in
        *$'\r'*)
          echo "ERROR [SCR-001]: Line $line_num contains embedded carriage return." >&2
          load_rc=2
          break 2
          ;;
      esac

      # Blank lines are allowed.
      if [[ "$line" =~ ^[[:space:]]*$ ]]; then
        continue
      fi

      # Full-line comments starting with # are allowed.
      if [[ "$line" =~ ^[[:space:]]*# ]]; then
        continue
      fi

      # Mandatory shape: KEY="VALUE".
      if [[ ! "$line" =~ ^([A-Za-z0-9_]+)=\"(.*)\"$ ]]; then
        echo "ERROR [SCR-001]: Line $line_num: Syntax error. Expected KEY=\"VALUE\"." >&2
        load_rc=2
        break 2
      fi

      k="${BASH_REMATCH[1]}"
      v="${BASH_REMATCH[2]}"

      # Backslashes are never permitted, so no escape processing exists.
      case "$v" in
        *\\*)
          echo "ERROR [SCR-001]: Line $line_num: Backslash characters are not permitted." >&2
          load_rc=2
          break 2
          ;;
      esac

    case "$k" in
      SQLCL_CONNECTION)
        if [ $seen_conn -eq 1 ]; then
          echo "ERROR [SCR-001]: Line $line_num: Duplicate key '$k'." >&2
          load_rc=2
          break 2
        fi
        if [ ${#v} -gt 256 ]; then
          echo "ERROR [SCR-001]: Line $line_num: Value for '$k' exceeds 256 bytes." >&2
          load_rc=2
          break 2
        fi
        # A leading dash would allow SQLcl option injection (F-07).
        if [[ ! "$v" =~ ^[a-zA-Z0-9_/@:.?#][a-zA-Z0-9_/@:.?#-]*$ ]]; then
          echo "ERROR [SCR-001]: Line $line_num: Value for '$k' contains invalid characters or leading dash." >&2
          load_rc=2
          break 2
        fi
        stage_SQLCL_CONNECTION="$v"
        seen_conn=1
        ;;
      APEX_WORKSPACE)
        if [ $seen_ws -eq 1 ]; then
          echo "ERROR [SCR-001]: Line $line_num: Duplicate key '$k'." >&2
          load_rc=2
          break 2
        fi
        # Workspace names are limited to 128 bytes (F-08).
        if [ ${#v} -gt 128 ]; then
          echo "ERROR [SCR-001]: Line $line_num: Value for '$k' exceeds 128 bytes." >&2
          load_rc=2
          break 2
        fi
        if [[ ! "$v" =~ ^[a-zA-Z0-9_]+$ ]]; then
          echo "ERROR [SCR-001]: Line $line_num: Value for '$k' contains invalid characters." >&2
          load_rc=2
          break 2
        fi
        stage_APEX_WORKSPACE="$v"
        seen_ws=1
        ;;
      APEX_APP_ID)
        if [ $seen_app -eq 1 ]; then
          echo "ERROR [SCR-001]: Line $line_num: Duplicate key '$k'." >&2
          load_rc=2
          break 2
        fi
        if [ ${#v} -gt 256 ]; then
          echo "ERROR [SCR-001]: Line $line_num: Value for '$k' exceeds 256 bytes." >&2
          load_rc=2
          break 2
        fi
        if [[ ! "$v" =~ ^[1-9][0-9]{0,9}$ ]]; then
          echo "ERROR [SCR-001]: Line $line_num: Value for '$k' must be a positive integer." >&2
          load_rc=2
          break 2
        fi
        stage_APEX_APP_ID="$v"
        seen_app=1
        ;;
      *)
        echo "ERROR [SCR-001]: Line $line_num: Disallowed key '$k'." >&2
        load_rc=2
        break 2
        ;;
    esac
    done < "$tmp_snapshot"

    if [ "$_apex_interrupted" -ne 0 ]; then
      echo "ERROR [SCR-001]: Configuration load interrupted by signal $_apex_sig; no values applied." >&2
      load_rc=$((128 + _apex_sig))
      break
    fi
    break
  done

  # Single cleanup point: remove the snapshot and restore caller traps.
  eval "$_restore_cmd"

  # On any failure, return without touching the caller's environment.
  if [ "$load_rc" -ne 0 ]; then
    return "$load_rc"
  fi

  # 6. Atomic apply: values are exported only after full validation.
  if [ $seen_conn -eq 1 ]; then
    SQLCL_CONNECTION="$stage_SQLCL_CONNECTION"
    export SQLCL_CONNECTION
  fi
  if [ $seen_ws -eq 1 ]; then
    APEX_WORKSPACE="$stage_APEX_WORKSPACE"
    export APEX_WORKSPACE
  fi
  if [ $seen_app -eq 1 ]; then
    APEX_APP_ID="$stage_APEX_APP_ID"
    export APEX_APP_ID
  fi

  return 0
}

# Authorized local override (SCR-001).
if [ -e "$ROOT/scripts/env.local.sh" ] || [ -L "$ROOT/scripts/env.local.sh" ]; then
  load_declarative_env "$ROOT/scripts/env.local.sh"
  _env_rc=$?
  if [ "$_env_rc" -ne 0 ]; then
    echo "ERROR [SCR-001]: Failed to load local settings (scripts/env.local.sh) - exit code: $_env_rc" >&2
    return "$_env_rc" 2>/dev/null || exit "$_env_rc"
  fi
fi

export SQLCL_CONNECTION APEX_WORKSPACE APEX_APP_ID

# ── Preflight checks ──────────────────────────────
if ! command -v sql > /dev/null 2>&1; then
  echo "❌ SQLcl (sql) is not found in PATH."
  echo "   Required: SQLcl 26.1.2 (not 26.2)"
  exit 1
fi

# Warning for environment variable that breaks SQLcl
if [ -n "${JAVA_TOOL_OPTIONS:-}" ]; then
  echo "⚠️  JAVA_TOOL_OPTIONS is set: $JAVA_TOOL_OPTIONS"
  echo "   This is injected into every Java process and may break SQLcl. Unsetting it is recommended."
fi
