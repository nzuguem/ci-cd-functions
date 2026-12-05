# shellcheck shell=bash
# =============================================================================
# ci-cd-functions — library shared by every task.
#
# Compatible with bash >= 3.2 (macOS).
# Golden rule: tasks CHECK tools, they never INSTALL them.
# =============================================================================

[[ -n "${CICDFN_COMMON_LOADED:-}" ]] && return 0
CICDFN_COMMON_LOADED=1

# --- Exit codes --------------------------------------------------------------
# shellcheck disable=SC2034 # used by the tasks
readonly CICDFN_EXIT_USAGE=2        # invalid argument
readonly CICDFN_EXIT_MISSING_TOOL=3 # tool missing or too old

# cicdfn_is_true <value>: true for true/1/yes/on (case-insensitive)
cicdfn_is_true() {
  case "$(printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]')" in
    true | 1 | yes | on) return 0 ;;
    *) return 1 ;;
  esac
}

# --- Colors ------------------------------------------------------------------
# Decision order:
#   1. CICDFN_COLOR=always|never  (explicit choice wins)
#   2. NO_COLOR set               -> off  (https://no-color.org)
#   3. FORCE_COLOR set            -> on
#   4. auto: on if stderr is a terminal or CI=true (GitHub Actions and
#      GitLab CI both render ANSI colors in job logs)
_cicdfn_color_enabled() {
  case "${CICDFN_COLOR:-auto}" in
    always) return 0 ;;
    never) return 1 ;;
  esac
  [[ -n "${NO_COLOR:-}" ]] && return 1
  [[ -n "${FORCE_COLOR:-}" ]] && return 0
  [[ -t 2 ]] || cicdfn_is_true "${CI:-}"
}

if _cicdfn_color_enabled; then
  CICDFN_C_RESET=$'\033[0m'
  CICDFN_C_DIM=$'\033[2m'
  CICDFN_C_RED=$'\033[1;31m'
  CICDFN_C_GREEN=$'\033[1;32m'
  CICDFN_C_YELLOW=$'\033[1;33m'
  CICDFN_C_BLUE=$'\033[1;34m'
else
  CICDFN_C_RESET="" CICDFN_C_DIM="" CICDFN_C_RED="" CICDFN_C_GREEN=""
  CICDFN_C_YELLOW="" CICDFN_C_BLUE=""
fi

# --- Logging (always on stderr so task output stays clean) -------------------
# On GitHub Actions, warnings and errors are emitted as annotations
# (::warning:: / ::error::), which GitHub renders in color itself.
_cicdfn_log() { # <color> <label> <message...>
  local color="$1" label="$2"
  shift 2
  printf '%s[cicdfn]%s %s%s%s%s\n' "$color" "$CICDFN_C_RESET" \
    "$color" "${label:+$label }" "$*" "$CICDFN_C_RESET" >&2
}

cicdfn_log_info() { printf '%s[cicdfn]%s %s\n' "$CICDFN_C_BLUE" "$CICDFN_C_RESET" "$*" >&2; }
cicdfn_log_success() { _cicdfn_log "$CICDFN_C_GREEN" "OK" "$@"; }
cicdfn_log_warn() {
  if [[ "${GITHUB_ACTIONS:-}" == "true" ]]; then
    printf '::warning::%s\n' "$*" >&2
  else
    _cicdfn_log "$CICDFN_C_YELLOW" "WARN" "$@"
  fi
}
cicdfn_log_error() {
  if [[ "${GITHUB_ACTIONS:-}" == "true" ]]; then
    printf '::error::%s\n' "$*" >&2
  else
    _cicdfn_log "$CICDFN_C_RED" "ERROR" "$@"
  fi
}

# cicdfn_die <code> <message>
cicdfn_die() {
  local code="$1"
  shift
  cicdfn_log_error "$*"
  exit "$code"
}

# cicdfn_run <cmd> [args...]
# Prints the command (dimmed), then runs it unless dry-run is on
# (--dry-run flag, or CICDFN_DRY_RUN=true through its env= in mise).
cicdfn_run() {
  printf '%s+ %s%s\n' "$CICDFN_C_DIM" "$*" "$CICDFN_C_RESET" >&2
  if cicdfn_is_true "${usage_dry_run:-false}"; then
    cicdfn_log_info "dry-run: command not executed"
    return 0
  fi
  "$@"
}

# --- Task outputs ------------------------------------------------------------
# cicdfn_set_output <name> <value>
# Hands a value to the next steps/jobs of the CI:
#   GITHUB_OUTPUT set                -> appended to it (GitHub Actions step output)
#   CICDFN_DOTENV set, or GITLAB_CI  -> appended to that file (default:
#                                       cicdfn.env), a GitLab dotenv report
# Dotenv rules (GitLab): one KEY=value per line, no empty or multiline value,
# so an empty value is left out of the dotenv file.
cicdfn_set_output() {
  local name="$1" value="$2" dotenv
  if [[ "$value" == *$'\n'* ]]; then
    cicdfn_log_warn "output $name not written: multiline values are not supported"
    return 0
  fi
  if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    printf '%s=%s\n' "$name" "$value" >>"$GITHUB_OUTPUT"
  fi
  dotenv="$(_cicdfn_dotenv_file)"
  if [[ -n "$dotenv" && -n "$value" ]]; then
    printf '%s=%s\n' "$name" "$value" >>"$dotenv"
  fi
}

# _cicdfn_dotenv_file: path of the dotenv file, empty when none is wanted
_cicdfn_dotenv_file() {
  if [[ -n "${CICDFN_DOTENV:-}" ]]; then
    printf '%s' "$CICDFN_DOTENV"
  elif [[ "${GITLAB_CI:-}" == "true" ]]; then
    printf '%s' "cicdfn.env"
  fi
}

# --- Versions ----------------------------------------------------------------
# cicdfn_tool_version <tool>: installed version (e.g. 3.9.6 or 21), empty if unknown
cicdfn_tool_version() {
  local raw
  case "$1" in
    java) raw="$(java -version 2>&1)" ;; # works on every JDK, including 8
    # No --version: "Client Version: v1.37.3" / "v3.22.1+g…" (no cluster call)
    kubectl) raw="$(kubectl version --client 2>/dev/null)" ;;
    helm) raw="$(helm version --short 2>/dev/null)" ;;
    # Log lines start with a timestamp ("15:14:00.311 INFO  SonarScanner CLI
    # 7.3.0.5189"): only the number after "SonarScanner" is kept
    sonar-scanner) raw="$(sonar-scanner --version 2>/dev/null |
      LC_ALL=C sed -n 's/.*SonarScanner[^0-9]*\([0-9][0-9.]*\).*/\1/p')" ;;
    *) raw="$("$1" --version 2>/dev/null)" ;;
  esac
  # Strip ANSI escape codes first: colored output (e.g. Maven with
  # -Dstyle.color=always) starts with ESC[1m, whose "1" would be read as
  # the version.
  printf '%s\n' "$raw" |
    LC_ALL=C awk '{ gsub(/\033\[[0-9;]*[A-Za-z]/, ""); print }' |
    LC_ALL=C grep -oE '[0-9]+(\.[0-9]+)*' | head -n 1
}

# cicdfn_version_ge <a> <b>: true if a >= b (numeric x.y.z comparison)
cicdfn_version_ge() {
  local a1 a2 a3 b1 b2 b3
  IFS=. read -r a1 a2 a3 _ <<<"${1%%[-+]*}"
  IFS=. read -r b1 b2 b3 _ <<<"${2%%[-+]*}"
  a1=${a1:-0} a2=${a2:-0} a3=${a3:-0}
  b1=${b1:-0} b2=${b2:-0} b3=${b3:-0}
  ((a1 != b1)) && {
    ((a1 > b1))
    return
  }
  ((a2 != b2)) && {
    ((a2 > b2))
    return
  }
  ((a3 >= b3))
}

# cicdfn_tool_ok <tool> <min version>
# Silent check: returns 0 if the tool is usable, 1 otherwise. Sets
#   CICDFN_TOOL_STATUS  ok | unknown_version | missing | too_old
#   CICDFN_TOOL_FOUND   version found (empty if missing or unreadable)
# A tool whose version can't be read counts as usable (unknown_version).
cicdfn_tool_ok() {
  local tool="$1" min="$2"
  CICDFN_TOOL_FOUND=""
  if ! command -v "$tool" >/dev/null 2>&1; then
    CICDFN_TOOL_STATUS="missing"
    return 1
  fi
  CICDFN_TOOL_FOUND="$(cicdfn_tool_version "$tool")"
  if [[ -z "$CICDFN_TOOL_FOUND" ]]; then
    CICDFN_TOOL_STATUS="unknown_version"
    return 0
  fi
  if cicdfn_version_ge "$CICDFN_TOOL_FOUND" "$min"; then
    CICDFN_TOOL_STATUS="ok"
    return 0
  fi
  CICDFN_TOOL_STATUS="too_old"
  return 1
}

# cicdfn_require_tool <tool> <min version>
# Fails (code 3) if the tool is missing or older than the minimum.
cicdfn_require_tool() {
  local tool="$1" min="$2"
  if cicdfn_tool_ok "$tool" "$min"; then
    if [[ "$CICDFN_TOOL_STATUS" == "unknown_version" ]]; then
      cicdfn_log_warn "unable to read the $tool version (expected >= $min)"
    fi
    return 0
  fi
  case "$CICDFN_TOOL_STATUS" in
    missing)
      cicdfn_die "$CICDFN_EXIT_MISSING_TOOL" \
        "$tool >= $min is required but was not found in PATH. ci-cd-functions never installs tools: install it (e.g. 'mise use $tool')."
      ;;
    too_old)
      cicdfn_die "$CICDFN_EXIT_MISSING_TOOL" \
        "$tool $CICDFN_TOOL_FOUND found, but the minimum supported version is $min."
      ;;
  esac
}

# --- CA certificates ---------------------------------------------------------
# cicdfn_ca_files <path...>
# Lists the CA certificate files given as files or folders (in a folder:
# *.crt, *.pem, *.cer). Fails (code 2) on a missing path, an empty folder or
# an empty list. Sets the array CICDFN_CA_FILES.
cicdfn_ca_files() {
  local path file found
  CICDFN_CA_FILES=()
  for path in "$@"; do
    if [[ -d "$path" ]]; then
      found=0
      for file in "$path"/*.crt "$path"/*.pem "$path"/*.cer; do
        [[ -f "$file" ]] || continue
        CICDFN_CA_FILES+=("$file")
        found=1
      done
      [[ $found -eq 1 ]] ||
        cicdfn_die "$CICDFN_EXIT_USAGE" "no CA certificate (*.crt, *.pem, *.cer) in folder: $path"
    elif [[ -f "$path" ]]; then
      CICDFN_CA_FILES+=("$path")
    else
      cicdfn_die "$CICDFN_EXIT_USAGE" "CA certificate not found: $path"
    fi
  done
  [[ ${#CICDFN_CA_FILES[@]} -gt 0 ]] || cicdfn_die "$CICDFN_EXIT_USAGE" "no CA certificate given"
}

# cicdfn_temp_dir <name>: creates a temporary folder (in RUNNER_TEMP or
# TMPDIR), removed when the task exits. Sets CICDFN_TEMP_DIR.
cicdfn_temp_dir() {
  local tmp_root="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"
  CICDFN_TEMP_DIR="$(mktemp -d "${tmp_root%/}/cicdfn-$1.XXXXXX")"
  # shellcheck disable=SC2064 # expand the path now, on purpose
  trap "rm -rf '$CICDFN_TEMP_DIR'" EXIT
}

# --- Home folder -------------------------------------------------------------
# cicdfn_ensure_home: makes sure HOME is a writable folder. A container started
# with a user id that has no home (docker run --user 1000:1000) gets HOME=/,
# where Maven (~/.m2) and npm (~/.npm) can't write. HOME then moves to a
# folder of the temp dir (RUNNER_TEMP or TMPDIR), one per user id, kept
# between the tasks of the same job.
cicdfn_ensure_home() {
  if [[ -n "${HOME:-}" && -d "$HOME" && -w "$HOME" ]]; then
    return 0
  fi
  local home="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"
  home="${home%/}/cicdfn-home-$(id -u)"
  mkdir -p "$home" 2>/dev/null || true
  if [[ ! -w "$home" ]]; then
    cicdfn_die 1 "HOME (${HOME:-unset}) is not writable, and neither is $home: set HOME to a writable folder"
  fi
  cicdfn_log_info "HOME (${HOME:-unset}) is not writable: using $home"
  export HOME="$home"
}

# --- Stack tools -------------------------------------------------------------
# cicdfn_print_stack_tools <stack>
# Prints, in mise.toml format, the tools the stack needs: a header comment,
# then images/<stack>/mise.toml (the versions installed and tested in the
# stack's image). Fails (code 1) if that file is missing.
cicdfn_print_stack_tools() {
  local stack="$1" root file
  root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  file="$root/images/$stack/mise.toml"
  [[ -f "$file" ]] || cicdfn_die 1 "tools file of the $stack stack not found: $file"
  printf '# mise tools of the ci-cd-functions %s stack (versions of its image)\n' "$stack"
  cat "$file"
}
