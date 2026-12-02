# shellcheck shell=bash disable=SC2034 # variables are used by the .bats files
# Test sandbox: isolated PATH (no real node/npm visible) and fake tools
# ("stubs") that log their calls.

setup_sandbox() {
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  STACK="$REPO_ROOT/stacks/node"
  STUB_BIN="$BATS_TEST_TMPDIR/bin"
  SYS_BIN="$BATS_TEST_TMPDIR/sys"
  CALLS="$BATS_TEST_TMPDIR/calls.log"
  NODE_ENV_LOG="$BATS_TEST_TMPDIR/node_env.log"
  mkdir -p "$STUB_BIN" "$SYS_BIN"
  : >"$CALLS"
  : >"$NODE_ENV_LOG"

  # Only the system commands the tasks need are exposed
  local cmd
  for cmd in bash env dirname basename grep head tr cat rm awk cp mkdir mktemp id base64 fold; do
    ln -s "$(command -v "$cmd")" "$SYS_BIN/$cmd"
  done
  export PATH="$STUB_BIN:$SYS_BIN"

  unset CICDFN_DRY_RUN CICDFN_COLOR NO_COLOR FORCE_COLOR CI GITHUB_ACTIONS \
    CICDFN_CA_CERTS NODE_EXTRA_CA_CERTS RUNNER_TEMP
  export TMPDIR="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$TMPDIR"
  cd "$BATS_TEST_TMPDIR" || return 1
  echo '{}' >package.json
}

# stub_tool <name> <version output>: creates a fake tool. Each call is logged
# with its working folder, and the NODE_EXTRA_CA_CERTS it sees (plus the
# content of that file).
stub_tool() {
  local name="$1" version="$2"
  cat >"$STUB_BIN/$name" <<STUB
#!/usr/bin/env bash
if [[ "\$1" == "--version" ]]; then
  echo "$version"
  exit 0
fi
echo "$name \$*" >>"$CALLS"
echo "cwd=\$PWD|NODE_EXTRA_CA_CERTS=\${NODE_EXTRA_CA_CERTS-<unset>}" >>"$NODE_ENV_LOG"
if [[ -n "\${NODE_EXTRA_CA_CERTS:-}" ]]; then
  cat "\$NODE_EXTRA_CA_CERTS" >>"$NODE_ENV_LOG"
fi
STUB
  /bin/chmod +x "$STUB_BIN/$name"
}
stub_node() { stub_tool node "v$1"; }
stub_npm() { stub_tool npm "$1"; }

calls() { /bin/cat "$CALLS"; }

# node_env: working folder and NODE_EXTRA_CA_CERTS seen by each stubbed call
node_env() { /bin/cat "$NODE_ENV_LOG"; }
