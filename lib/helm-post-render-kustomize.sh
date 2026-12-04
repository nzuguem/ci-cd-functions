#!/usr/bin/env bash
# =============================================================================
# ci-cd-functions — Helm 3 post-renderer of k8s:deploy-with-helm
# --post-render-kustomize <dir>.
#
# Helm writes the rendered manifests on stdin. They are saved as
# <dir>/helm-output.yaml, which the kustomization of <dir> lists in its
# resources, and "kubectl kustomize <dir>" prints the result on stdout, for
# Helm to install. The file is removed afterwards; one that was already
# there is set aside and put back.
#
# Usage (by Helm): helm-post-render-kustomize.sh <dir> <manifests >manifests
# =============================================================================
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "$here/common.sh"
# shellcheck source=container.sh
source "$here/container.sh"

[[ $# -eq 1 ]] || cicdfn_die "$CICDFN_EXIT_USAGE" "usage: $(basename "$0") <kustomization folder>"
dir="$1"
cicdfn_k8s_require_kustomization "$dir"

output="$dir/helm-output.yaml"
backup=""
restore() {
  rm -f "$output"
  if [[ -n "$backup" ]]; then
    mv "$backup" "$output"
  fi
}
if [[ -e "$output" ]]; then
  backup="$(mktemp "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/cicdfn-helm-output.XXXXXX")"
  mv "$output" "$backup"
fi
trap restore EXIT

cat >"$output"
kubectl kustomize "$dir"
