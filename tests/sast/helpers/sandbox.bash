# shellcheck shell=bash disable=SC2034 # variables are used by the .bats files
# Test sandbox: isolated PATH (no real sonar-scanner visible) and a fake
# scanner ("stub") that logs its calls.

setup_sandbox() {
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  STACK="$REPO_ROOT/stacks/sast"
  STUB_BIN="$BATS_TEST_TMPDIR/bin"
  SYS_BIN="$BATS_TEST_TMPDIR/sys"
  CALLS="$BATS_TEST_TMPDIR/calls.log"
  ARGS="$BATS_TEST_TMPDIR/args.log"
  SCANNER_ENV="$BATS_TEST_TMPDIR/scanner_env.log"
  mkdir -p "$STUB_BIN" "$SYS_BIN"
  : >"$CALLS"
  : >"$ARGS"
  : >"$SCANNER_ENV"

  # Only the system commands the tasks need are exposed
  local cmd
  for cmd in bash env dirname basename grep head tr cat awk sed rm mkdir id; do
    ln -s "$(command -v "$cmd")" "$SYS_BIN/$cmd"
  done
  export PATH="$STUB_BIN:$SYS_BIN"

  unset usage_dry_run usage_dir usage_host_url usage_project_key usage_organization usage_sources \
    usage_project_version usage_properties usage_timeout usage_no_wait usage_scanner_args_append \
    usage_region usage_user_home usage_project_name usage_scanner_java_opts_append \
    usage_skip_jre_provisioning SONAR_SCANNER_SKIP_JRE_PROVISIONING SONAR_SCANNER_JAVA_OPTS SONAR_REGION SONAR_USER_HOME SONAR_HOST_URL CICDFN_DRY_RUN CICDFN_COLOR NO_COLOR FORCE_COLOR CI GITHUB_ACTIONS RUNNER_TEMP
  export SONAR_TOKEN="squ_secret_token"
  cd "$BATS_TEST_TMPDIR" || return 1
}

# stub_sonar_scanner <version|none>: fake sonar-scanner. "--version" prints
# timestamped log lines, as the real one does. The analysis exits with
# SONAR_STUB_EXIT (default 0). Its calls are logged in CALLS (one line), its
# arguments in ARGS (one per line), and HOME and SONAR_SCANNER_JAVA_OPTS in
# SCANNER_ENV.
stub_sonar_scanner() {
  local version="$1"
  if [[ "$version" == "none" ]]; then
    /bin/rm -f "$STUB_BIN/sonar-scanner"
    return 0
  fi
  cat >"$STUB_BIN/sonar-scanner" <<STUB
#!/usr/bin/env bash
if [[ "\$1" == "--version" ]]; then
  echo "15:14:00.304 INFO  Scanner configuration file: /opt/sonar-scanner-$version/conf/sonar-scanner.properties"
  echo "15:14:00.311 INFO  SonarScanner CLI $version"
  exit 0
fi
echo "sonar-scanner \$*" >>"$CALLS"
printf '%s\n' "\$@" >>"$ARGS"
echo "HOME=\$HOME|SONAR_SCANNER_JAVA_OPTS=\${SONAR_SCANNER_JAVA_OPTS-<unset>}" >>"$SCANNER_ENV"
exit "\${SONAR_STUB_EXIT:-0}"
STUB
  /bin/chmod +x "$STUB_BIN/sonar-scanner"
}

calls() { /bin/cat "$CALLS"; }
scanner_args() { /bin/cat "$ARGS"; }
scanner_env() { /bin/cat "$SCANNER_ENV"; }
