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

# --- Kubernetes --------------------------------------------------------------
# Shared by the k8s tasks (k8s:deploy, k8s:deploy-with-kustomize,
# k8s:deploy-with-helm). They never log in: the CI provides the kubeconfig
# (KUBECONFIG, or ~/.kube/config).

# shellcheck disable=SC2034 # used by the tasks
CICDFN_KUBECTL_MIN_VERSION="1.28"

# go-template printed by kubectl apply: "Kind/name namespace" per object (no
# namespace for cluster objects), for one object or a List of several
CICDFN_K8S_APPLIED_TEMPLATE='{{define "o"}}{{.kind}}/{{.metadata.name}} {{with .metadata.namespace}}{{.}}{{end}}{{"\n"}}{{end}}{{if .items}}{{range .items}}{{template "o" .}}{{end}}{{else}}{{template "o" .}}{{end}}'

# cicdfn_k8s_require_kustomization <dir>
# Fails (code 2) if <dir> is not a folder holding a kustomization file.
cicdfn_k8s_require_kustomization() {
  local dir="$1" name
  [[ -d "$dir" ]] || cicdfn_die "$CICDFN_EXIT_USAGE" "kustomization folder not found: $dir"
  for name in kustomization.yaml kustomization.yml Kustomization; do
    [[ -f "$dir/$name" ]] && return 0
  done
  cicdfn_die "$CICDFN_EXIT_USAGE" "no kustomization.yaml (or kustomization.yml, Kustomization) in: $dir"
}

# cicdfn_k8s_apply <source args...> (e.g. -f app.yaml, or -k overlays/prod)
# kubectl apply of the sources, then, unless --no-wait or dry-run, a
# "kubectl rollout status" of every Deployment, StatefulSet and DaemonSet
# applied (--timeout each). A rollout that doesn't finish fails (code 1).
# Reads the usage_* flags of the k8s tasks: namespace, kube_context,
# server_side, kubectl_args_append, timeout, no_wait.
cicdfn_k8s_apply() {
  local timeout="${usage_timeout:-5m}" applied ref ns kind waited=0
  local -a args rollout
  args=(apply "$@")
  [[ -n "${usage_namespace:-}" ]] && args+=(--namespace "$usage_namespace")
  [[ -n "${usage_kube_context:-}" ]] && args+=(--context "$usage_kube_context")
  cicdfn_is_true "${usage_server_side:-false}" && args+=(--server-side)
  args+=(-o "go-template=$CICDFN_K8S_APPLIED_TEMPLATE")
  # shellcheck disable=SC2206 # space-separated on purpose
  args+=(${usage_kubectl_args_append:-})

  applied="$(cicdfn_run kubectl "${args[@]}")"
  if cicdfn_is_true "${usage_dry_run:-false}"; then
    cicdfn_log_info "dry-run: rollout not checked"
    return 0
  fi
  while read -r ref ns <&3; do
    [[ -n "$ref" ]] && cicdfn_log_info "applied $ref${ns:+ (namespace $ns)}"
  done 3<<<"$applied"
  if cicdfn_is_true "${usage_no_wait:-false}"; then
    cicdfn_log_info "--no-wait: rollout not checked"
    return 0
  fi

  # fd 3: kubectl must not read the list on its stdin
  while read -r ref ns <&3; do
    kind="${ref%%/*}"
    case "$kind" in
      Deployment | StatefulSet | DaemonSet) ;;
      *) continue ;;
    esac
    ref="$(printf '%s' "$kind" | tr '[:upper:]' '[:lower:]')/${ref#*/}"
    rollout=(rollout status "$ref" --timeout "$timeout")
    ns="${ns:-${usage_namespace:-}}"
    [[ -n "$ns" ]] && rollout+=(--namespace "$ns")
    [[ -n "${usage_kube_context:-}" ]] && rollout+=(--context "$usage_kube_context")
    cicdfn_run kubectl "${rollout[@]}" ||
      cicdfn_die 1 "rollout of $ref${ns:+ (namespace $ns)} not finished (timeout $timeout)"
    waited=$((waited + 1))
  done 3<<<"$applied"
  if [[ $waited -eq 0 ]]; then
    cicdfn_log_info "no Deployment, StatefulSet or DaemonSet to wait for"
  fi
}
