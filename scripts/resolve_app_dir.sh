#!/usr/bin/env bash
# resolve_app_dir.sh - Deterministic APEX application path resolver (WP-02 / SCR-002)
#
# Locates and validates the target APEX application directory containing application.apx.
# Strictly bounded within the repository APEX export area (apex/apexlang/).
#
# Usage:
#   source scripts/resolve_app_dir.sh
#   APP_DIR="$(resolve_apex_app_dir "$ROOT" [target_override])" || exit $?
# Or:
#   resolve_apex_app_dir "$ROOT" [target_override]
#   APP_DIR="$RESOLVED_APP_DIR"

resolve_apex_app_dir() {
  local repo_root="${1:-}"
  local target_override="${2:-${APEX_APP_DIR:-}}"

  # 1. Determine repository root reliably if not provided
  if [ -z "$repo_root" ]; then
    repo_root="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." 2>/dev/null && pwd -P)" || {
      echo "ERROR [SCR-002]: Failed to determine repository root." >&2
      return 1
    }
  fi

  local can_repo_root
  if ! can_repo_root="$(cd -P "$repo_root" 2>/dev/null && pwd -P)"; then
    echo "ERROR [SCR-002]: Repository root does not exist or is inaccessible: $repo_root" >&2
    return 1
  fi

  # 2. Base APEX export directory
  local base_dir="$can_repo_root/apex/apexlang"
  if [ ! -d "$base_dir" ]; then
    echo "ERROR [SCR-002]: Base APEX directory does not exist: $base_dir" >&2
    return 1
  fi

  local can_base_dir
  if ! can_base_dir="$(cd -P "$base_dir" 2>/dev/null && pwd -P)"; then
    echo "ERROR [SCR-002]: Failed to canonicalize base APEX directory: $base_dir" >&2
    return 1
  fi

  # 3. Explicit target resolution (when override is provided)
  if [ -n "$target_override" ]; then
    local candidate=""
    if [ -d "$can_base_dir/$target_override" ]; then
      candidate="$can_base_dir/$target_override"
    elif [ -d "$can_repo_root/$target_override" ]; then
      candidate="$can_repo_root/$target_override"
    elif [ -d "$target_override" ]; then
      candidate="$target_override"
    else
      echo "ERROR [SCR-002]: Specified APEX application directory not found: $target_override" >&2
      return 1
    fi

    local can_candidate
    if ! can_candidate="$(cd -P "$candidate" 2>/dev/null && pwd -P)"; then
      echo "ERROR [SCR-002]: Failed to resolve target path: $candidate" >&2
      return 1
    fi

    # Path traversal and scope boundary check: candidate must reside strictly inside can_base_dir
    case "$can_candidate" in
      "$can_base_dir"/*)
        ;;
      *)
        echo "ERROR [SCR-002]: Target path escapes permitted APEX root ($can_base_dir): $target_override" >&2
        return 1
        ;;
    esac

    # Ensure candidate contains application.apx (WP02-04: wrong parent directory rejected)
    if [ ! -f "$can_candidate/application.apx" ]; then
      echo "ERROR [SCR-002]: Directory is not a valid APEX application (missing application.apx): $can_candidate" >&2
      return 1
    fi

    RESOLVED_APP_DIR="$can_candidate"
    export RESOLVED_APP_DIR
    printf '%s\n' "$can_candidate"
    return 0
  fi

  # 4. Automatic discovery when no explicit target is provided
  local found_apx=()
  while IFS= read -r -d '' apx_file; do
    found_apx+=("$apx_file")
  done < <(find "$can_base_dir" -name .git -prune -o -type f -name "application.apx" -print0 2>/dev/null | sort -z)

  local count="${#found_apx[@]}"

  if [ "$count" -eq 0 ]; then
    echo "ERROR [SCR-002]: No APEX application found under $can_base_dir (missing application.apx)." >&2
    return 1
  elif [ "$count" -gt 1 ]; then
    echo "ERROR [SCR-002]: Multiple candidate APEX applications found under $can_base_dir ($count candidates):" >&2
    for f in "${found_apx[@]}"; do
      echo "  - $(dirname "$f")" >&2
    done
    echo "Ambiguous target without explicit selection. Set APEX_APP_DIR to disambiguate." >&2
    return 1
  fi

  local resolved_dir
  resolved_dir="$(cd -P "$(dirname "${found_apx[0]}")" 2>/dev/null && pwd -P)" || {
    echo "ERROR [SCR-002]: Failed to resolve application directory from ${found_apx[0]}." >&2
    return 1
  }

  # Ensure the resolved directory is within can_base_dir
  case "$resolved_dir" in
    "$can_base_dir"/*)
      ;;
    *)
      echo "ERROR [SCR-002]: Resolved path escapes permitted APEX root ($can_base_dir): $resolved_dir" >&2
      return 1
      ;;
  esac

  RESOLVED_APP_DIR="$resolved_dir"
  export RESOLVED_APP_DIR
  printf '%s\n' "$resolved_dir"
  return 0
}

# If executed directly as a script
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  resolve_apex_app_dir "$@"
  exit $?
fi

# _apex_json_* - Narrowly scoped structural JSON validator (WP-02-R2 / SCR-002)
#
# Validates deployment metadata as genuine JSON and reports the identity found
# at exactly one structural path: document root (object) -> "app" (object) ->
# "id" (positive integer number). This is deliberately not a general-purpose
# JSON parser: it accepts the full JSON grammar (objects, arrays, strings with
# escapes, strict numbers, true/false/null) so that malformed, ambiguous, or
# misleading documents always fail closed, but it only reports identity at the
# single approved path.
#
# Portability contract (no new runtime dependency): pure bash plus POSIX tools
# already required by these scripts. jq is absent from supported environments;
# the python3 name on some developer machines resolves to an install stub
# rather than an interpreter; node is not a declared project dependency.
# Identity values are carried as strings; no arithmetic is ever performed on
# them, so there is no precision loss or type coercion.
#
# Key comparison contract: member names are compared after decoding
# ASCII-range escapes, so "app" and "\u0061pp" are the same key. Non-ASCII
# escapes are structurally validated (surrogate pairs must be well-formed) and
# kept in canonical escaped form; they can never equal "app" or "id". Any
# duplicate member name within a single object fails closed. A member named
# "app" anywhere but the document root, or "id" anywhere but directly inside
# the root app object, fails closed. Extra non-identity properties are
# permitted. Maximum nesting depth is 64; deeper documents fail closed.
#
# Static validation only: like every other filesystem check here, it does not
# defend against concurrent replacement of the file between check and use
# (TOCTOU). The local developer-workflow threat model does not include a
# concurrently hostile writer; a hostile writer already owns the outcome.
_apex_json_src=""
_apex_json_len=0
_apex_json_pos=0
_apex_json_ch=""
_apex_json_ord=0
_apex_json_key=""
_apex_json_num=""
_apex_json_app_count=0
_apex_json_id_count=0
_apex_json_id_value=""
_apex_json_seen=()
_apex_json_err=""

_apex_json_fail() {
  _apex_json_err="${1:-malformed JSON}"
  return 1
}

_apex_json_peek() {
  if [ "$_apex_json_pos" -ge "$_apex_json_len" ]; then
    _apex_json_ch=""
  else
    _apex_json_ch="${_apex_json_src:$_apex_json_pos:1}"
  fi
  return 0
}

_apex_json_ord_of() {
  if [ -z "${1:-}" ]; then
    return 1
  fi
  _apex_json_ord=$(printf '%d' "'$1" 2>/dev/null) || return 1
  return 0
}

_apex_json_skip_ws() {
  while [ "$_apex_json_pos" -lt "$_apex_json_len" ]; do
    _apex_json_peek
    case "$_apex_json_ch" in
      ' '|$'\t'|$'\n'|$'\r')
        ;;
      *)
        return 0
        ;;
    esac
    _apex_json_pos=$((_apex_json_pos + 1))
  done
  return 0
}

# Parse a JSON string at the current position (opening quote included).
# Result is the normalized member name in _apex_json_key: ASCII-range escapes
# are decoded to their characters, other escapes are kept canonical.
_apex_json_parse_string() {
  local esc hex v low dcp
  local oct1 oct2
  _apex_json_peek
  if [ "$_apex_json_ch" != '"' ]; then
    _apex_json_fail "expected string"
    return 1
  fi
  _apex_json_pos=$((_apex_json_pos + 1))
  _apex_json_key=""
  while :; do
    if [ "$_apex_json_pos" -ge "$_apex_json_len" ]; then
      _apex_json_fail "unterminated string"
      return 1
    fi
    _apex_json_ch="${_apex_json_src:$_apex_json_pos:1}"
    _apex_json_pos=$((_apex_json_pos + 1))
    if [ "$_apex_json_ch" = '"' ]; then
      return 0
    fi
    if [ "$_apex_json_ch" = '\' ]; then
      if [ "$_apex_json_pos" -ge "$_apex_json_len" ]; then
        _apex_json_fail "unterminated escape"
        return 1
      fi
      esc="${_apex_json_src:$_apex_json_pos:1}"
      _apex_json_pos=$((_apex_json_pos + 1))
      case "$esc" in
        '"') _apex_json_key+='"' ;;
        '\') _apex_json_key+='\' ;;
        '/') _apex_json_key+='/' ;;
        'b') _apex_json_key+=$'\b' ;;
        'f') _apex_json_key+=$'\f' ;;
        'n') _apex_json_key+=$'\n' ;;
        'r') _apex_json_key+=$'\r' ;;
        't') _apex_json_key+=$'\t' ;;
        'u')
          if [ "$((_apex_json_len - _apex_json_pos))" -lt 4 ]; then
            _apex_json_fail "truncated unicode escape"
            return 1
          fi
          hex="${_apex_json_src:$_apex_json_pos:4}"
          case "$hex" in
            *[!0-9a-fA-F]*)
              _apex_json_fail "invalid unicode escape"
              return 1
              ;;
          esac
          _apex_json_pos=$((_apex_json_pos + 4))
          v=$((16#$hex))
          if [ "$v" -ge 55296 ] && [ "$v" -le 56319 ]; then
            if [ "${_apex_json_src:$_apex_json_pos:2}" != '\u' ]; then
              _apex_json_fail "lone high surrogate"
              return 1
            fi
            if [ "$((_apex_json_len - _apex_json_pos))" -lt 6 ]; then
              _apex_json_fail "truncated low surrogate"
              return 1
            fi
            hex="${_apex_json_src:$((_apex_json_pos + 2)):4}"
            case "$hex" in
              *[!0-9a-fA-F]*)
                _apex_json_fail "invalid low surrogate"
                return 1
                ;;
            esac
            low=$((16#$hex))
            if [ "$low" -lt 56320 ] || [ "$low" -gt 57343 ]; then
              _apex_json_fail "lone high surrogate"
              return 1
            fi
            _apex_json_pos=$((_apex_json_pos + 6))
            dcp=$(printf '%04x%04x' "$v" "$low")
            _apex_json_key+='\u'"$dcp"
          elif [ "$v" -ge 56320 ] && [ "$v" -le 57343 ]; then
            _apex_json_fail "lone low surrogate"
            return 1
          elif [ "$v" -le 127 ]; then
            printf -v oct1 '\\%03o' "$v"
            printf -v oct2 '%b' "$oct1"
            _apex_json_key+="$oct2"
          else
            dcp=$(printf '%04x' "$v")
            _apex_json_key+='\u'"$dcp"
          fi
          ;;
        *)
          _apex_json_fail "invalid escape"
          return 1
          ;;
      esac
    else
      _apex_json_ord_of "$_apex_json_ch" || {
        _apex_json_fail "undecodable character in string"
        return 1
      }
      if [ "$_apex_json_ord" -lt 32 ]; then
        _apex_json_fail "unescaped control character in string"
        return 1
      fi
      _apex_json_key+="$_apex_json_ch"
    fi
  done
}

# Parse a strict JSON number at the current position.
# Raw token (never arithmetically evaluated) goes to _apex_json_num.
_apex_json_parse_number() {
  local start="$_apex_json_pos" c
  _apex_json_peek
  if [ "$_apex_json_ch" = '-' ]; then
    _apex_json_pos=$((_apex_json_pos + 1))
  fi
  if [ "$_apex_json_pos" -ge "$_apex_json_len" ]; then
    _apex_json_fail "truncated number"
    return 1
  fi
  c="${_apex_json_src:$_apex_json_pos:1}"
  case "$c" in
    '0')
      _apex_json_pos=$((_apex_json_pos + 1))
      if [ "$_apex_json_pos" -lt "$_apex_json_len" ]; then
        c="${_apex_json_src:$_apex_json_pos:1}"
        case "$c" in
          [0-9])
            _apex_json_fail "leading zero in number"
            return 1
            ;;
        esac
      fi
      ;;
    [1-9])
      while [ "$_apex_json_pos" -lt "$_apex_json_len" ]; do
        c="${_apex_json_src:$_apex_json_pos:1}"
        case "$c" in
          [0-9]) _apex_json_pos=$((_apex_json_pos + 1)) ;;
          *) break ;;
        esac
      done
      ;;
    *)
      _apex_json_fail "invalid number"
      return 1
      ;;
  esac
  if [ "${_apex_json_src:$_apex_json_pos:1}" = '.' ]; then
    _apex_json_pos=$((_apex_json_pos + 1))
    if [ "$_apex_json_pos" -ge "$_apex_json_len" ]; then
      _apex_json_fail "truncated fraction"
      return 1
    fi
    c="${_apex_json_src:$_apex_json_pos:1}"
    case "$c" in
      [0-9]) ;;
      *)
        _apex_json_fail "invalid fraction"
        return 1
        ;;
    esac
    while [ "$_apex_json_pos" -lt "$_apex_json_len" ]; do
      c="${_apex_json_src:$_apex_json_pos:1}"
      case "$c" in
        [0-9]) _apex_json_pos=$((_apex_json_pos + 1)) ;;
        *) break ;;
      esac
    done
  fi
  c="${_apex_json_src:$_apex_json_pos:1}"
  if [ "$c" = 'e' ] || [ "$c" = 'E' ]; then
    _apex_json_pos=$((_apex_json_pos + 1))
    c="${_apex_json_src:$_apex_json_pos:1}"
    if [ "$c" = '+' ] || [ "$c" = '-' ]; then
      _apex_json_pos=$((_apex_json_pos + 1))
    fi
    if [ "$_apex_json_pos" -ge "$_apex_json_len" ]; then
      _apex_json_fail "truncated exponent"
      return 1
    fi
    c="${_apex_json_src:$_apex_json_pos:1}"
    case "$c" in
      [0-9]) ;;
      *)
        _apex_json_fail "invalid exponent"
        return 1
        ;;
    esac
    while [ "$_apex_json_pos" -lt "$_apex_json_len" ]; do
      c="${_apex_json_src:$_apex_json_pos:1}"
      case "$c" in
        [0-9]) _apex_json_pos=$((_apex_json_pos + 1)) ;;
        *) break ;;
      esac
    done
  fi
  _apex_json_num="${_apex_json_src:$start:$((_apex_json_pos - start))}"
  return 0
}

_apex_json_parse_literal() {
  local lit="${1:-}"
  if [ "${_apex_json_src:$_apex_json_pos:${#lit}}" = "$lit" ]; then
    _apex_json_pos=$((_apex_json_pos + ${#lit}))
    return 0
  fi
  _apex_json_fail "invalid literal"
  return 1
}

# Parse any JSON value. $1 is the depth of the enclosing container
# (0 at document root); $2 is 1 while inside the root app object.
_apex_json_parse_value() {
  local d="${1:-0}" ia="${2:-0}"
  _apex_json_skip_ws
  _apex_json_peek
  case "$_apex_json_ch" in
    '')
      _apex_json_fail "unexpected end of document"
      return 1
      ;;
    '{')
      _apex_json_parse_object "$((d + 1))" "$ia" || return 1
      ;;
    '[')
      _apex_json_parse_array "$((d + 1))" "$ia" || return 1
      ;;
    '"')
      _apex_json_parse_string || return 1
      ;;
    't')
      _apex_json_parse_literal "true" || return 1
      ;;
    'f')
      _apex_json_parse_literal "false" || return 1
      ;;
    'n')
      _apex_json_parse_literal "null" || return 1
      ;;
    '-'|[0-9])
      _apex_json_parse_number || return 1
      ;;
    *)
      _apex_json_fail "unexpected character"
      return 1
      ;;
  esac
  return 0
}

# Parse an object body. $1 is this object's depth (root object is 1);
# $2 is 1 when this object is the root app object.
_apex_json_parse_object() {
  local d="${1:-1}" ia="${2:-0}"
  local mkey mnum seen_entry
  if [ "$d" -gt 64 ]; then
    _apex_json_fail "excessive nesting"
    return 1
  fi
  _apex_json_pos=$((_apex_json_pos + 1))
  _apex_json_skip_ws
  _apex_json_peek
  if [ "$_apex_json_ch" = '}' ]; then
    _apex_json_pos=$((_apex_json_pos + 1))
    return 0
  fi
  while :; do
    _apex_json_skip_ws
    _apex_json_parse_string || return 1
    mkey="$_apex_json_key"
    for seen_entry in "${_apex_json_seen[@]}"; do
      if [ "$seen_entry" = "$d:$mkey" ]; then
        _apex_json_fail "duplicate member name"
        return 1
      fi
    done
    _apex_json_seen+=("$d:$mkey")
    _apex_json_skip_ws
    _apex_json_peek
    if [ "$_apex_json_ch" != ':' ]; then
      _apex_json_fail "expected colon after member name"
      return 1
    fi
    _apex_json_pos=$((_apex_json_pos + 1))
    if [ "$mkey" = "app" ]; then
      _apex_json_app_count=$((_apex_json_app_count + 1))
      if [ "$d" -ne 1 ] || [ "$ia" -ne 0 ]; then
        _apex_json_fail "misplaced app member"
        return 1
      fi
      _apex_json_skip_ws
      _apex_json_peek
      if [ "$_apex_json_ch" != '{' ]; then
        _apex_json_fail "app member must be an object"
        return 1
      fi
      _apex_json_parse_object "$((d + 1))" 1 || return 1
    elif [ "$mkey" = "id" ]; then
      _apex_json_id_count=$((_apex_json_id_count + 1))
      if [ "$d" -ne 2 ] || [ "$ia" -ne 1 ]; then
        _apex_json_fail "misplaced id member"
        return 1
      fi
      _apex_json_skip_ws
      _apex_json_parse_number || return 1
      mnum="$_apex_json_num"
      case "$mnum" in
        ''|*[!0-9]*)
          _apex_json_fail "app.id must be a positive integer"
          return 1
          ;;
      esac
      case "$mnum" in
        0*)
          _apex_json_fail "app.id must be a positive integer"
          return 1
          ;;
      esac
      if [ "${#mnum}" -gt 10 ]; then
        _apex_json_fail "app.id must be a positive integer"
        return 1
      fi
      _apex_json_id_value="$mnum"
    else
      _apex_json_parse_value "$d" "$ia" || return 1
    fi
    _apex_json_skip_ws
    _apex_json_peek
    if [ "$_apex_json_ch" = ',' ]; then
      _apex_json_pos=$((_apex_json_pos + 1))
      continue
    fi
    if [ "$_apex_json_ch" = '}' ]; then
      _apex_json_pos=$((_apex_json_pos + 1))
      return 0
    fi
    _apex_json_fail "expected comma or object end"
    return 1
  done
}

_apex_json_parse_array() {
  local d="${1:-1}" ia="${2:-0}"
  if [ "$d" -gt 64 ]; then
    _apex_json_fail "excessive nesting"
    return 1
  fi
  _apex_json_pos=$((_apex_json_pos + 1))
  _apex_json_skip_ws
  _apex_json_peek
  if [ "$_apex_json_ch" = ']' ]; then
    _apex_json_pos=$((_apex_json_pos + 1))
    return 0
  fi
  while :; do
    _apex_json_skip_ws
    _apex_json_parse_value "$d" "$ia" || return 1
    _apex_json_skip_ws
    _apex_json_peek
    if [ "$_apex_json_ch" = ',' ]; then
      _apex_json_pos=$((_apex_json_pos + 1))
      continue
    fi
    if [ "$_apex_json_ch" = ']' ]; then
      _apex_json_pos=$((_apex_json_pos + 1))
      return 0
    fi
    _apex_json_fail "expected comma or array end"
    return 1
  done
}

# Validate a whole document in _apex_json_src. On success the identity at
# root.app.id is in _apex_json_id_value.
_apex_json_parse_document() {
  _apex_json_pos=0
  _apex_json_app_count=0
  _apex_json_id_count=0
  _apex_json_id_value=""
  _apex_json_seen=()
  _apex_json_err=""
  _apex_json_skip_ws
  _apex_json_peek
  if [ "$_apex_json_ch" != '{' ]; then
    _apex_json_fail "document root must be an object"
    return 1
  fi
  _apex_json_parse_object 1 0 || return 1
  _apex_json_skip_ws
  if [ "$_apex_json_pos" -ne "$_apex_json_len" ]; then
    _apex_json_fail "trailing content after document"
    return 1
  fi
  if [ "$_apex_json_app_count" -ne 1 ]; then
    _apex_json_fail "missing app member"
    return 1
  fi
  if [ "$_apex_json_id_count" -ne 1 ]; then
    _apex_json_fail "missing app.id member"
    return 1
  fi
  return 0
}
# verify_apex_app_identity - Fail-closed deployment identity guard (WP-02-R1 / SCR-002)
#
# Compares the authoritative deployment target identity declared by a resolved
# application directory against the approved configuration (APEX_APP_ID).
#
# Identity contract (verified from repository evidence):
# - application.apx carries no numeric application identity (it declares the
#   APEXlang application name only), so it is never used as identity evidence.
# - apex/<name>/deployments/default.json is the export-generated deployment
#   profile; its app.id field is the effective SQLcl import target because the
#   repository invokes only `apex import -input <dir>` with no profile or
#   application-id override flag.
# - APEX_APP_ID (validated as a positive integer by the WP-01 loader) is the
#   approved target identity for this intentionally single-application project.
#
# The check is strict structural data parsing only: the metadata file is never
# executed. It must be a genuine JSON document (validated by the narrow
# _apex_json_* structural validator, not by pattern matching), a regular
# non-symlink file contained in the application directory. Any missing,
# unreadable, oversized, ambiguous, or malformed identity metadata
# fails closed, as does any mismatch or any invalid configured APEX_APP_ID.
#
# Usage:
#   verify_apex_app_identity "$APP_DIR" || exit $?
#
# On success, sets VERIFIED_APP_ID to the matched numeric identity.
# On failure, prints an English ERROR [SCR-002] diagnostic to stderr (never
# printing connection data or secrets) and returns nonzero.
verify_apex_app_identity() {
  local app_dir="${1:-}"
  local expected_id="${APEX_APP_ID:-}"

  if [ -z "$app_dir" ] || [ ! -d "$app_dir" ]; then
    echo "ERROR [SCR-002]: Cannot verify application identity: directory is missing or invalid." >&2
    return 1
  fi

  if [ ! -f "$app_dir/application.apx" ]; then
    echo "ERROR [SCR-002]: Cannot verify application identity: missing application.apx." >&2
    return 1
  fi

  case "$expected_id" in
    ''|*[!0-9]*)
      echo "ERROR [SCR-002]: Configured APEX_APP_ID is missing or not numeric; refusing to validate or import." >&2
      return 1
      ;;
  esac
  case "$expected_id" in
    0*|???????????*)
      echo "ERROR [SCR-002]: Configured APEX_APP_ID is invalid; refusing to validate or import." >&2
      return 1
      ;;
  esac
  if [ ${#expected_id} -gt 10 ]; then
    echo "ERROR [SCR-002]: Configured APEX_APP_ID is invalid; refusing to validate or import." >&2
    return 1
  fi

  local meta_file="$app_dir/deployments/default.json"
  if [ -L "$meta_file" ]; then
    echo "ERROR [SCR-002]: Deployment identity metadata must not be a symlink; refusing to proceed." >&2
    return 1
  fi
  if [ ! -e "$meta_file" ]; then
    echo "ERROR [SCR-002]: Required deployment identity is missing (deployments/default.json); refusing to proceed." >&2
    return 1
  fi
  if [ ! -f "$meta_file" ] || [ ! -r "$meta_file" ]; then
    echo "ERROR [SCR-002]: Deployment identity metadata is not a readable regular file; refusing to proceed." >&2
    return 1
  fi

  # Canonical containment: the metadata file must resolve inside the approved
  # application directory. Intermediate directory symlinks are resolved by -P.
  local can_app_dir can_meta_dir
  if ! can_app_dir="$(cd -P "$app_dir" 2>/dev/null && pwd -P)"; then
    echo "ERROR [SCR-002]: Cannot verify application identity: directory is missing or invalid." >&2
    return 1
  fi
  if ! can_meta_dir="$(cd -P "$(dirname "$meta_file")" 2>/dev/null && pwd -P)"; then
    echo "ERROR [SCR-002]: Deployment identity metadata path is invalid; refusing to proceed." >&2
    return 1
  fi
  case "$can_meta_dir" in
    "$can_app_dir"|"$can_app_dir"/*)
      ;;
    *)
      echo "ERROR [SCR-002]: Deployment identity metadata escapes the application directory; refusing to proceed." >&2
      return 1
      ;;
  esac

  local file_bytes
  if ! file_bytes=$(wc -c < "$meta_file" 2>/dev/null) || [ -z "$file_bytes" ]; then
    echo "ERROR [SCR-002]: Failed to inspect deployment identity metadata; refusing to proceed." >&2
    return 1
  fi
  file_bytes="${file_bytes//[[:space:]]/}"
  case "$file_bytes" in
    ''|*[!0-9]*)
      echo "ERROR [SCR-002]: Failed to inspect deployment identity metadata; refusing to proceed." >&2
      return 1
      ;;
  esac
  if [ "$file_bytes" -eq 0 ] || [ "$file_bytes" -gt 8192 ]; then
    echo "ERROR [SCR-002]: Deployment identity metadata has an unacceptable size; refusing to proceed." >&2
    return 1
  fi

  local stripped_bytes
  if ! stripped_bytes=$(tr -d '\0' < "$meta_file" 2>/dev/null | wc -c) || [ -z "$stripped_bytes" ]; then
    echo "ERROR [SCR-002]: Failed to inspect deployment identity metadata; refusing to proceed." >&2
    return 1
  fi
  stripped_bytes="${stripped_bytes//[[:space:]]/}"
  if [ "$stripped_bytes" != "$file_bytes" ]; then
    echo "ERROR [SCR-002]: Deployment identity metadata is malformed; refusing to proceed." >&2
    return 1
  fi

  # Structural validation: the metadata must be a genuine JSON document with
  # the identity at exactly root.app.id (see _apex_json_* contract above).
  # Textual pattern matching is not sufficient and is not used here.
  _apex_json_src="$(cat "$meta_file" 2>/dev/null)" || {
    echo "ERROR [SCR-002]: Failed to read deployment identity metadata; refusing to proceed." >&2
    return 1
  }
  _apex_json_len="${#_apex_json_src}"
  if ! _apex_json_parse_document; then
    echo "ERROR [SCR-002]: Deployment identity metadata is not a valid identity document (${_apex_json_err:-malformed}); refusing to proceed." >&2
    return 1
  fi
  local id_value="$_apex_json_id_value"

  if [ "$id_value" != "$expected_id" ]; then
    echo "ERROR [SCR-002]: Application identity mismatch: deployment target does not match configured APEX_APP_ID." >&2
    return 1
  fi

  VERIFIED_APP_ID="$id_value"
  export VERIFIED_APP_ID
  return 0
}
