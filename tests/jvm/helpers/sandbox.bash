# shellcheck shell=bash disable=SC2034 # variables are used by the .bats files
# Test sandbox: isolated PATH (no real java/mvn visible) and fake tools
# ("stubs") that log their calls.

setup_sandbox() {
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  STACK="$REPO_ROOT/stacks/jvm"
  STUB_BIN="$BATS_TEST_TMPDIR/bin"
  SYS_BIN="$BATS_TEST_TMPDIR/sys"
  CALLS="$BATS_TEST_TMPDIR/calls.log"
  MAVEN_ENV="$BATS_TEST_TMPDIR/maven_env.log"
  mkdir -p "$STUB_BIN" "$SYS_BIN"
  : >"$CALLS"
  : >"$MAVEN_ENV"

  # Only the system commands the tasks need are exposed
  local cmd
  for cmd in bash env dirname grep head tr cat rm; do
    ln -s "$(command -v "$cmd")" "$SYS_BIN/$cmd"
  done
  export PATH="$STUB_BIN:$SYS_BIN"

  unset CICDFN_DRY_RUN CICDFN_COLOR NO_COLOR FORCE_COLOR CI GITHUB_ACTIONS \
    MAVEN_OPTS MAVEN_ARGS
  cd "$BATS_TEST_TMPDIR" || return 1
  : >pom.xml
}

# stub_tool <name> <version output> [path]: creates a fake tool
stub_tool() {
  local name="$1" version="$2" path="${3:-$STUB_BIN/$1}"
  cat >"$path" <<STUB
#!/usr/bin/env bash
if [[ "\$1" == "--version" || "\$1" == "-version" ]]; then
  echo "$version" >&2
  echo "$version"
  exit 0
fi
echo "$name \$*" >>"$CALLS"
echo "MAVEN_OPTS=\${MAVEN_OPTS-<unset>}|MAVEN_ARGS=\${MAVEN_ARGS-<unset>}" >>"$MAVEN_ENV"
STUB
  /bin/chmod +x "$path"
}

stub_java() { stub_tool java "openjdk version \"$1\" 2025-01-01"; }
stub_mvn() { stub_tool mvn "Apache Maven $1 (abcdef)"; }

calls() { /bin/cat "$CALLS"; }

# maven_env: MAVEN_OPTS and MAVEN_ARGS seen by each stubbed tool call
maven_env() { /bin/cat "$MAVEN_ENV"; }
