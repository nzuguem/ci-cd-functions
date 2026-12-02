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
  for cmd in bash env dirname basename grep head tr cat rm awk cp mkdir mktemp id; do
    ln -s "$(command -v "$cmd")" "$SYS_BIN/$cmd"
  done
  export PATH="$STUB_BIN:$SYS_BIN"

  unset usage_dry_run usage_ca_certs CICDFN_COLOR NO_COLOR FORCE_COLOR CI GITHUB_ACTIONS \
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

# stub_java <version>: fake java whose java.home is a fake JDK ($FAKE_JDK)
# holding a cacerts file and a keytool stub. The keytool stub logs its calls
# and appends the imported alias to the keystore it is given.
stub_java() {
  FAKE_JDK="$BATS_TEST_TMPDIR/jdk"
  mkdir -p "$FAKE_JDK/bin" "$FAKE_JDK/lib/security"
  echo "original cacerts" >"$FAKE_JDK/lib/security/cacerts"
  cat >"$FAKE_JDK/bin/keytool" <<STUB
#!/usr/bin/env bash
echo "keytool \$*" >>"$CALLS"
store="" alias=""
while [[ \$# -gt 0 ]]; do
  case "\$1" in
    -keystore) store="\$2"; shift ;;
    -alias) alias="\$2"; shift ;;
  esac
  shift
done
echo "\$alias" >>"\$store"
STUB
  /bin/chmod +x "$FAKE_JDK/bin/keytool"
  cat >"$STUB_BIN/java" <<STUB
#!/usr/bin/env bash
if [[ "\$1" == -XshowSettings* ]]; then
  echo "Property settings:" >&2
  echo "    java.home = $FAKE_JDK" >&2
  echo "openjdk version \"$1\" 2025-01-01" >&2
  exit 0
fi
if [[ "\$1" == "-version" || "\$1" == "--version" ]]; then
  echo "openjdk version \"$1\" 2025-01-01" >&2
  exit 0
fi
echo "java \$*" >>"$CALLS"
STUB
  /bin/chmod +x "$STUB_BIN/java"
}
stub_mvn() { stub_tool mvn "Apache Maven $1 (abcdef)"; }
# stub_mvn_color <version>: mvn whose --version is colored, like with
# MAVEN_ARGS=-Dstyle.color=always
stub_mvn_color() { stub_tool mvn $'\033[1mApache Maven '"$1"$' (abcdef)\033[0m'; }

calls() { /bin/cat "$CALLS"; }

# maven_env: MAVEN_OPTS and MAVEN_ARGS seen by each stubbed tool call
maven_env() { /bin/cat "$MAVEN_ENV"; }
