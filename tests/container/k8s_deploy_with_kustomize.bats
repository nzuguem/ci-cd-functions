#!/usr/bin/env bats
# Tests for k8s:deploy-with-kustomize

bats_require_minimum_version 1.5.0

load helpers/sandbox

setup() {
  setup_sandbox
  stub_kubectl 1.37.3
  echo 'resources: [app.yaml]' >kustomization.yaml
  printf 'Deployment/web prod\n' >applied
}

@test "by default: kubectl apply -k of the current folder, then the rollout" {
  run "$STACK/k8s/deploy-with-kustomize"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "kubectl apply -k . -o go-template=TPL
kubectl rollout status deployment/web --timeout 5m --namespace prod" ]
  [[ "$output" == *"[cicdfn] OK k8s:deploy-with-kustomize finished"* ]]
}

@test "folder, namespace, context, server-side, --no-wait and extra options" {
  mkdir -p overlays/prod
  echo 'resources: []' >overlays/prod/Kustomization
  run env usage_dir=overlays/prod usage_namespace=web usage_kube_context=prod usage_server_side=true \
    usage_no_wait=true usage_kubectl_args_append="--force-conflicts" "$STACK/k8s/deploy-with-kustomize"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "kubectl apply -k overlays/prod --namespace web --context prod --server-side -o go-template=TPL --force-conflicts" ]
}

@test "fails with code 2 without a kustomization" {
  run env usage_dir=nowhere "$STACK/k8s/deploy-with-kustomize"
  [ "$status" -eq 2 ]
  [[ "$output" == *"kustomization folder not found: nowhere"* ]]

  mkdir -p empty
  run env usage_dir=empty "$STACK/k8s/deploy-with-kustomize"
  [ "$status" -eq 2 ]
  [[ "$output" == *"no kustomization.yaml (or kustomization.yml, Kustomization) in: empty"* ]]
  [ -z "$(calls)" ]
}
