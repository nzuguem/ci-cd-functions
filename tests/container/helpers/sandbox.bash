# shellcheck shell=bash disable=SC2034 # variables are used by the .bats files
# Test sandbox: isolated PATH (no real docker/buildx visible) and fake tools
# ("stubs") that log their calls.

setup_sandbox() {
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  STACK="$REPO_ROOT/stacks/container"
  STUB_BIN="$BATS_TEST_TMPDIR/bin"
  SYS_BIN="$BATS_TEST_TMPDIR/sys"
  CALLS="$BATS_TEST_TMPDIR/calls.log"
  mkdir -p "$STUB_BIN" "$SYS_BIN"
  : >"$CALLS"

  # Only the system commands the tasks need are exposed
  local cmd
  for cmd in bash env dirname basename grep head tr cat awk rm mkdir mv mktemp; do
    ln -s "$(command -v "$cmd")" "$SYS_BIN/$cmd"
  done
  export PATH="$STUB_BIN:$SYS_BIN"

  unset usage_dry_run usage_context usage_file usage_tag usage_build_args usage_target \
    usage_platform usage_push usage_buildx_args_append CICDFN_COLOR NO_COLOR FORCE_COLOR CI GITHUB_ACTIONS \
    usage_recursive usage_namespace usage_kube_context usage_server_side usage_timeout usage_no_wait \
    usage_kubectl_args_append usage_dir usage_release usage_chart usage_chart_version usage_create_namespace \
    usage_values usage_set usage_atomic usage_post_renderer usage_post_renderer_args \
    usage_post_render_kustomize usage_helm_args_append CICDFN_DRY_RUN RUNNER_TEMP
  cd "$BATS_TEST_TMPDIR" || return 1
  echo 'FROM scratch' >Dockerfile
}

# stub_docker <buildx version|none>: fake docker CLI. With a version, the
# buildx plugin is there ("docker buildx version" prints it); with none,
# "docker buildx" fails like a docker without the plugin.
stub_docker() {
  local version="$1"
  cat >"$STUB_BIN/docker" <<STUB
#!/usr/bin/env bash
if [[ "\$1" == "buildx" && "$version" == "none" ]]; then
  echo "docker: unknown command: docker buildx" >&2
  exit 1
fi
if [[ "\$1 \${2:-}" == "buildx version" ]]; then
  echo "github.com/docker/buildx v$version 0123456789abcdef"
  exit 0
fi
echo "docker \$*" >>"$CALLS"
STUB
  /bin/chmod +x "$STUB_BIN/docker"
}

# stub_buildx_standalone <name> <version>: fake standalone buildx binary
stub_buildx_standalone() {
  local name="$1" version="$2"
  cat >"$STUB_BIN/$name" <<STUB
#!/usr/bin/env bash
if [[ "\$1" == "version" ]]; then
  echo "github.com/docker/buildx v$version 0123456789abcdef"
  exit 0
fi
echo "$name \$*" >>"$CALLS"
STUB
  /bin/chmod +x "$STUB_BIN/$name"
}

# stub_kubectl <version|none>: fake kubectl. Its calls are logged, with the
# go-template of kubectl apply shown as "go-template=TPL".
#   apply           prints the file "applied" of the test folder, if any
#                   ("Kind/name namespace" lines, as the real template does)
#   rollout status  fails for the workload named in KUBECTL_ROLLOUT_FAIL
#   kustomize <dir> prints "# kustomized" then the files of <dir>
stub_kubectl() {
  local version="$1"
  if [[ "$version" == "none" ]]; then
    /bin/rm -f "$STUB_BIN/kubectl"
    return 0
  fi
  cat >"$STUB_BIN/kubectl" <<STUB
#!/usr/bin/env bash
if [[ "\$1 \${2:-}" == "version --client" ]]; then
  echo "Client Version: v$version"
  echo "Kustomize Version: v5.7.1"
  exit 0
fi
line="kubectl"
for arg in "\$@"; do
  [[ "\$arg" == go-template=* ]] && arg="go-template=TPL"
  line="\$line \$arg"
done
echo "\$line" >>"$CALLS"
case "\$1" in
  apply) if [[ -f "$BATS_TEST_TMPDIR/applied" ]]; then cat "$BATS_TEST_TMPDIR/applied"; fi ;;
  rollout) [[ -z "\${KUBECTL_ROLLOUT_FAIL:-}" || "\$3" != "\$KUBECTL_ROLLOUT_FAIL" ]] ;;
  kustomize) echo "# kustomized"; cat "\$2"/*.yaml ;;
esac
STUB
  /bin/chmod +x "$STUB_BIN/kubectl"
}

# stub_helm <version>: fake helm ("helm version --short" prints the version)
stub_helm() {
  local version="$1"
  cat >"$STUB_BIN/helm" <<STUB
#!/usr/bin/env bash
if [[ "\$1 \${2:-}" == "version --short" ]]; then
  echo "v$version+g0123abc"
  exit 0
fi
echo "helm \$*" >>"$CALLS"
STUB
  /bin/chmod +x "$STUB_BIN/helm"
}

calls() { /bin/cat "$CALLS"; }
