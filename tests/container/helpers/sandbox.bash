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
  for cmd in bash env dirname basename grep head tr cat awk rm mkdir; do
    ln -s "$(command -v "$cmd")" "$SYS_BIN/$cmd"
  done
  export PATH="$STUB_BIN:$SYS_BIN"

  unset usage_dry_run usage_context usage_file usage_tag usage_build_args usage_target \
    usage_platform usage_push usage_buildx_args_append CICDFN_COLOR NO_COLOR FORCE_COLOR CI GITHUB_ACTIONS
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

calls() { /bin/cat "$CALLS"; }
