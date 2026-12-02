#!/usr/bin/env bash
# Contract fixture: drives lib/common.sh from the command line, the same way
# task.py drives lib/cicdfn.py. Usage: task.bash <action> [args...]
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
# shellcheck source=../../../lib/common.sh
source "$root/lib/common.sh"

action="$1"
shift
case "$action" in
  info) cicdfn_log_info "$@" ;;
  success) cicdfn_log_success "$@" ;;
  warn) cicdfn_log_warn "$@" ;;
  die) cicdfn_die "$@" ;;
  require) cicdfn_require_tool "$@" ;;
  output) cicdfn_set_output "$@" ;;
  run) cicdfn_run "$@" ;;
  home)
    cicdfn_ensure_home
    printf '%s\n' "$HOME"
    ;;
  *) cicdfn_die "$CICDFN_EXIT_USAGE" "unknown action: $action" ;;
esac
