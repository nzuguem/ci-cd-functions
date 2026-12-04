# shellcheck shell=bash
# =============================================================================
# ci-cd-functions — helpers shared by the container tasks (docker, ...).
# Requires lib/common.sh to be sourced first.
# =============================================================================

[[ -n "${CICDFN_CONTAINER_LOADED:-}" ]] && return 0
CICDFN_CONTAINER_LOADED=1

# Names a standalone buildx binary can have in PATH: docker-buildx (manual
# install), buildx, docker-cli-plugin-docker-buildx (mise, aqua:docker/buildx)
CICDFN_BUILDX_STANDALONE_NAMES="docker-buildx buildx docker-cli-plugin-docker-buildx"

# _cicdfn_buildx_version <cmd...>: version printed by "<cmd> version"
# (github.com/docker/buildx v0.39.1 <sha>), empty if unknown
_cicdfn_buildx_version() {
  "$@" version 2>/dev/null |
    LC_ALL=C awk '{ gsub(/\033\[[0-9;]*[A-Za-z]/, ""); print }' |
    LC_ALL=C grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)*' | head -n 1
}

# cicdfn_buildx_resolve <min version>
# Finds a buildx >= min, in this order:
#   1. the docker CLI plugin (docker buildx), e.g. Docker Desktop;
#   2. a standalone buildx binary in PATH (see CICDFN_BUILDX_STANDALONE_NAMES),
#      e.g. the one mise installs, which is not in a docker plugin folder.
# Fails (code 3) if none is found, or if all are older than min.
# Sets:
#   CICDFN_BUILDX          array: the command to run before "build"
#   CICDFN_BUILDX_VERSION  version found (empty if unreadable)
# shellcheck disable=SC2034 # CICDFN_BUILDX is used by the tasks
cicdfn_buildx_resolve() {
  local min="$1" name version too_old=""
  CICDFN_BUILDX=()
  CICDFN_BUILDX_VERSION=""

  # 1. docker buildx (plugin): "docker buildx version" fails without it
  if command -v docker >/dev/null 2>&1 && docker buildx version >/dev/null 2>&1; then
    version="$(_cicdfn_buildx_version docker buildx)"
    if [[ -z "$version" ]] || cicdfn_version_ge "$version" "$min"; then
      CICDFN_BUILDX=(docker buildx)
      CICDFN_BUILDX_VERSION="$version"
      _cicdfn_buildx_found "docker buildx" "$min"
      return 0
    fi
    too_old="docker buildx $version"
  fi

  # 2. standalone binary
  for name in $CICDFN_BUILDX_STANDALONE_NAMES; do
    command -v "$name" >/dev/null 2>&1 || continue
    version="$(_cicdfn_buildx_version "$name")"
    if [[ -z "$version" ]] || cicdfn_version_ge "$version" "$min"; then
      CICDFN_BUILDX=("$name")
      CICDFN_BUILDX_VERSION="$version"
      _cicdfn_buildx_found "standalone buildx ($name)" "$min"
      return 0
    fi
    too_old="${too_old:+$too_old, }$name $version"
  done

  if [[ -n "$too_old" ]]; then
    cicdfn_die "$CICDFN_EXIT_MISSING_TOOL" \
      "buildx found ($too_old), but the minimum supported version is $min."
  fi
  cicdfn_die "$CICDFN_EXIT_MISSING_TOOL" \
    "buildx >= $min is required but was not found (neither 'docker buildx' nor a standalone buildx in PATH). ci-cd-functions never installs tools: install it (e.g. 'mise use aqua:docker/buildx')."
}

_cicdfn_buildx_found() { # <label> <min version>
  if [[ -z "$CICDFN_BUILDX_VERSION" ]]; then
    cicdfn_log_warn "unable to read the buildx version of $1 (expected >= $2)"
    cicdfn_log_info "using $1"
  else
    cicdfn_log_info "using $1 $CICDFN_BUILDX_VERSION"
  fi
}
