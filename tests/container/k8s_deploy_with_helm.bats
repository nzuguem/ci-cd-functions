#!/usr/bin/env bats
# Tests for k8s:deploy-with-helm and its kustomize post-renderer

bats_require_minimum_version 1.5.0

load helpers/sandbox

setup() {
  setup_sandbox
  stub_helm 3.22.1
  export usage_release=web usage_chart=./chart
  mkdir -p chart post
  echo 'resources: [helm-output.yaml]' >post/kustomization.yaml
}

POST_RENDERER() { echo "$REPO_ROOT/lib/helm-post-render-kustomize.sh"; }

# --- Command ------------------------------------------------------------------

@test "by default: helm upgrade --install, waiting for the release" {
  run "$STACK/k8s/deploy-with-helm"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "helm upgrade --install web ./chart --wait --wait-for-jobs --timeout 5m" ]
  [[ "$output" == *"deploying ./chart as release web"* ]]
  [[ "$output" == *"[cicdfn] OK k8s:deploy-with-helm finished: release web"* ]]
}

@test "version, namespace, context, values, set, timeout, atomic and extra options" {
  echo 'a: 1' >values.yaml
  echo 'b: 2' >prod.yaml
  run env usage_chart=oci://registry.example/charts/web usage_chart_version=1.2.0 usage_namespace=web \
    usage_create_namespace=true usage_kube_context=prod usage_values="values.yaml prod.yaml" \
    usage_set="image.tag=1.2.0 replicas=2" usage_timeout=10m usage_atomic=true \
    usage_helm_args_append="--history-max 5" "$STACK/k8s/deploy-with-helm"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "helm upgrade --install web oci://registry.example/charts/web --version 1.2.0 --namespace web --create-namespace --kube-context prod --values values.yaml --values prod.yaml --set image.tag=1.2.0 --set replicas=2 --wait --wait-for-jobs --timeout 10m --atomic --history-max 5" ]
  [[ "$output" == *"as release web (namespace web)"* ]]
}

@test "--no-wait: no --wait" {
  run env usage_no_wait=true "$STACK/k8s/deploy-with-helm"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "helm upgrade --install web ./chart --timeout 5m" ]
}

@test "--post-renderer and its arguments are passed to Helm" {
  run env usage_post_renderer=./render.sh usage_post_renderer_args="--env prod" "$STACK/k8s/deploy-with-helm"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "helm upgrade --install web ./chart --wait --wait-for-jobs --timeout 5m --post-renderer ./render.sh --post-renderer-args --env --post-renderer-args prod" ]
}

@test "--post-render-kustomize: the kustomize post-renderer, with the absolute folder" {
  stub_kubectl 1.37.3
  run env usage_post_render_kustomize=post "$STACK/k8s/deploy-with-helm"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "helm upgrade --install web ./chart --wait --wait-for-jobs --timeout 5m --post-renderer $(POST_RENDERER) --post-renderer-args $BATS_TEST_TMPDIR/post" ]
}

@test "--dry-run prints the command without running it" {
  run env usage_dry_run=true "$STACK/k8s/deploy-with-helm"
  [ "$status" -eq 0 ]
  [[ "$output" == *"+ helm upgrade --install web ./chart --wait --wait-for-jobs --timeout 5m"* ]]
  [[ "$output" == *"dry-run: command not executed"* ]]
  [ -z "$(calls)" ]
}

# --- Errors -------------------------------------------------------------------

@test "fails with code 2 without --release or --chart, or with a missing values file" {
  run env -u usage_release "$STACK/k8s/deploy-with-helm"
  [ "$status" -eq 2 ]
  [[ "$output" == *"--release is required"* ]]

  run env -u usage_chart "$STACK/k8s/deploy-with-helm"
  [ "$status" -eq 2 ]
  [[ "$output" == *"--chart is required"* ]]

  run env usage_values="nowhere.yaml" "$STACK/k8s/deploy-with-helm"
  [ "$status" -eq 2 ]
  [[ "$output" == *"values file not found: nowhere.yaml"* ]]
  [ -z "$(calls)" ]
}

@test "fails with code 2 on conflicting post-renderer flags, or a bad kustomization" {
  run env usage_post_render_kustomize=post usage_post_renderer=./render.sh "$STACK/k8s/deploy-with-helm"
  [ "$status" -eq 2 ]
  [[ "$output" == *"--post-render-kustomize can't be combined with --post-renderer"* ]]

  run env usage_post_renderer_args=x "$STACK/k8s/deploy-with-helm"
  [ "$status" -eq 2 ]
  [[ "$output" == *"--post-renderer-args needs a --post-renderer"* ]]

  run env usage_post_render_kustomize=chart "$STACK/k8s/deploy-with-helm"
  [ "$status" -eq 2 ]
  [[ "$output" == *"no kustomization.yaml (or kustomization.yml, Kustomization) in: chart"* ]]
  [ -z "$(calls)" ]
}

@test "fails with code 3 when helm is missing, too old, or Helm 4" {
  /bin/rm -f "$STUB_BIN/helm"
  run "$STACK/k8s/deploy-with-helm"
  [ "$status" -eq 3 ]
  [[ "$output" == *"helm >= 3.12 is required but was not found"* ]]

  stub_helm 3.11.3
  run "$STACK/k8s/deploy-with-helm"
  [ "$status" -eq 3 ]
  [[ "$output" == *"helm 3.11.3 found, but the minimum supported version is 3.12."* ]]

  stub_helm 4.0.1
  run "$STACK/k8s/deploy-with-helm"
  [ "$status" -eq 3 ]
  [[ "$output" == *"helm 4.0.1 found, but this task needs Helm 3"* ]]
  [ -z "$(calls)" ]
}

@test "--post-render-kustomize needs kubectl (code 3)" {
  run env usage_post_render_kustomize=post "$STACK/k8s/deploy-with-helm"
  [ "$status" -eq 3 ]
  [[ "$output" == *"kubectl >= 1.28 is required but was not found"* ]]
}

# --- Kustomize post-renderer --------------------------------------------------

@test "post-renderer: stdin goes through kubectl kustomize, the file is removed" {
  stub_kubectl 1.37.3
  run "$(POST_RENDERER)" post <<<"kind: ConfigMap"
  [ "$status" -eq 0 ]
  [ "$output" = "# kustomized
kind: ConfigMap
resources: [helm-output.yaml]" ]
  [ "$(calls)" = "kubectl kustomize post" ]
  [ ! -e post/helm-output.yaml ]
}

@test "post-renderer: an existing helm-output.yaml is put back, even on failure" {
  stub_kubectl 1.37.3
  echo 'mine' >post/helm-output.yaml
  run env RUNNER_TEMP="$BATS_TEST_TMPDIR" "$(POST_RENDERER)" post <<<"kind: ConfigMap"
  [ "$status" -eq 0 ]
  [[ "$output" == *"kind: ConfigMap"* ]]
  [ "$(cat post/helm-output.yaml)" = "mine" ]

  printf '#!/usr/bin/env bash\nexit 1\n' >"$STUB_BIN/kubectl"
  run env RUNNER_TEMP="$BATS_TEST_TMPDIR" "$(POST_RENDERER)" post <<<"kind: ConfigMap"
  [ "$status" -eq 1 ]
  [ "$(cat post/helm-output.yaml)" = "mine" ]
}

@test "post-renderer: fails with code 2 without a kustomization folder" {
  run "$(POST_RENDERER)" nowhere </dev/null
  [ "$status" -eq 2 ]
  [[ "$output" == *"kustomization folder not found: nowhere"* ]]
}
