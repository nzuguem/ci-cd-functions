#!/usr/bin/env bash
# Smoke test of the k8s tasks in the "container" image, run by
# images/verify.sh from an empty temporary folder. The image has no cluster,
# so the tasks run in dry-run: the tools must be found, and the commands right.
set -euo pipefail

kubectl version --client
helm version --short

cat >app.yaml <<'YAML'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web
YAML
printf 'resources: [app.yaml]\n' >kustomization.yaml
mkdir -p chart/templates post
printf 'apiVersion: v2\nname: web\nversion: 0.1.0\n' >chart/Chart.yaml
printf 'resources: [helm-output.yaml]\nlabels:\n- pairs: {team: smoke}\n' >post/kustomization.yaml

out="$(mise run k8s:deploy --dry-run --file app.yaml --namespace web 2>&1)"
grep -q -- "+ kubectl apply -f app.yaml --namespace web -o go-template=" <<<"$out"
grep -q "dry-run: rollout not checked" <<<"$out"

out="$(mise run k8s:deploy-with-kustomize --dry-run 2>&1)"
grep -q -- "+ kubectl apply -k . -o go-template=" <<<"$out"

out="$(mise run k8s:deploy-with-helm --dry-run --release web --chart ./chart --post-render-kustomize post 2>&1)"
grep -q -- "+ helm upgrade --install web ./chart --wait --wait-for-jobs --timeout 5m --post-renderer /opt/ci-cd-functions/lib/helm-post-render-kustomize.sh --post-renderer-args $PWD/post" <<<"$out"

# The kustomize post-renderer, for real (kubectl kustomize needs no cluster)
out="$(printf 'apiVersion: v1\nkind: ConfigMap\nmetadata:\n  name: cm\n' |
  /opt/ci-cd-functions/lib/helm-post-render-kustomize.sh "$PWD/post")"
grep -q "name: cm" <<<"$out"
grep -q "team: smoke" <<<"$out"
[[ ! -e post/helm-output.yaml ]]
