#!/usr/bin/env bats
# Tests for k8s:deploy (and the kubectl apply + rollout of lib/container.sh)

bats_require_minimum_version 1.5.0

load helpers/sandbox

setup() {
  setup_sandbox
  stub_kubectl 1.37.3
  echo 'kind: ConfigMap' >app.yaml
  printf 'Deployment/web prod\nService/web prod\nStatefulSet/db prod\nDaemonSet/agent\nNamespace/prod\n' >applied
}

APPLY_OUT="-o go-template=TPL"

# --- Command ------------------------------------------------------------------

@test "applies the manifests, then waits for the rollout of the workloads only" {
  run env usage_file=app.yaml "$STACK/k8s/deploy"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "kubectl apply -f app.yaml $APPLY_OUT
kubectl rollout status deployment/web --timeout 5m --namespace prod
kubectl rollout status statefulset/db --timeout 5m --namespace prod
kubectl rollout status daemonset/agent --timeout 5m" ]
  [[ "$output" == *"applied Deployment/web (namespace prod)"* ]]
  [[ "$output" == *"applied Namespace/prod"* ]]
  [[ "$output" == *"[cicdfn] OK k8s:deploy finished"* ]]
}

@test "files, folders, URLs, recursive, namespace, context, server-side, timeout and extra options" {
  mkdir -p k8s
  printf 'Deployment/web\n' >applied
  run env usage_file="app.yaml k8s https://example.com/crd.yaml" usage_recursive=true \
    usage_namespace=web usage_kube_context=prod usage_server_side=true usage_timeout=2m \
    usage_kubectl_args_append="--prune --selector app=web" "$STACK/k8s/deploy"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "kubectl apply -f app.yaml -f k8s -f https://example.com/crd.yaml --recursive --namespace web --context prod --server-side $APPLY_OUT --prune --selector app=web
kubectl rollout status deployment/web --timeout 2m --namespace web --context prod" ]
}

@test "--no-wait applies without waiting" {
  run env usage_file=app.yaml usage_no_wait=true "$STACK/k8s/deploy"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "kubectl apply -f app.yaml $APPLY_OUT" ]
  [[ "$output" == *"--no-wait: rollout not checked"* ]]
}

@test "nothing to wait for: said so" {
  printf 'ConfigMap/cm prod\n' >applied
  run env usage_file=app.yaml "$STACK/k8s/deploy"
  [ "$status" -eq 0 ]
  [[ "$output" == *"no Deployment, StatefulSet or DaemonSet to wait for"* ]]
}

@test "a rollout that doesn't finish fails the task (code 1)" {
  run env usage_file=app.yaml KUBECTL_ROLLOUT_FAIL=deployment/web "$STACK/k8s/deploy"
  [ "$status" -eq 1 ]
  [[ "$output" == *"rollout of deployment/web (namespace prod) not finished (timeout 5m)"* ]]
  [[ "$(calls)" != *statefulset* ]]
}

@test "--dry-run prints the apply without running it, and no rollout" {
  run env usage_file=app.yaml usage_dry_run=true "$STACK/k8s/deploy"
  [ "$status" -eq 0 ]
  [[ "$output" == *"+ kubectl apply -f app.yaml -o go-template="* ]]
  [[ "$output" == *"dry-run: rollout not checked"* ]]
  [ -z "$(calls)" ]
}

# --- Errors -------------------------------------------------------------------

@test "fails with code 2 without --file, or with a missing manifest" {
  run "$STACK/k8s/deploy"
  [ "$status" -eq 2 ]
  [[ "$output" == *"--file is required"* ]]

  run env usage_file="app.yaml nowhere.yaml" "$STACK/k8s/deploy"
  [ "$status" -eq 2 ]
  [[ "$output" == *"manifest not found: nowhere.yaml"* ]]
  [ -z "$(calls)" ]
}

@test "fails with code 3 when kubectl is missing or too old" {
  stub_kubectl none
  run env usage_file=app.yaml "$STACK/k8s/deploy"
  [ "$status" -eq 3 ]
  [[ "$output" == *"kubectl >= 1.28 is required but was not found"* ]]

  stub_kubectl 1.27.4
  run env usage_file=app.yaml "$STACK/k8s/deploy"
  [ "$status" -eq 3 ]
  [[ "$output" == *"kubectl 1.27.4 found, but the minimum supported version is 1.28."* ]]
  [ -z "$(calls)" ]
}
