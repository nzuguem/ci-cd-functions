#!/usr/bin/env bats
# Contract tests: lib/common.sh (bash tasks) and lib/cicdfn.py (Python tasks)
# must behave the same. Each scenario runs both libraries through the same
# fixture (helpers/task.bash, helpers/task.py) and compares stdout, stderr,
# the exit code and the output files.

bats_require_minimum_version 1.5.0

setup() {
  HELPERS="$BATS_TEST_DIRNAME/helpers"
  PYTHON="$(command -v python3)"
  unset CICDFN_COLOR NO_COLOR FORCE_COLOR CI GITHUB_ACTIONS GITHUB_OUTPUT \
    GITLAB_CI CICDFN_DOTENV CICDFN_DRY_RUN usage_dry_run RUNNER_TEMP

  # A fake tool with a known version, next to the real bash/python3
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  cat >"$BATS_TEST_TMPDIR/bin/faketool" <<'SH'
#!/usr/bin/env bash
echo "faketool version 2.5.1"
SH
  chmod +x "$BATS_TEST_TMPDIR/bin/faketool"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"

  mkdir -p "$BATS_TEST_TMPDIR/bash" "$BATS_TEST_TMPDIR/py"
}

# both <action> [args...]: runs the action with each library, each in its
# own folder (so output files don't mix), and checks they behave the same.
# Sets status/output/stderr from the bash run, for further checks.
both() {
  cd "$BATS_TEST_TMPDIR/py" || return 1
  run --separate-stderr "$PYTHON" "$HELPERS/task.py" "$@"
  local py_status="$status" py_output="$output" py_stderr="$stderr"
  cd "$BATS_TEST_TMPDIR/bash" || return 1
  run --separate-stderr "$HELPERS/task.bash" "$@"

  if [ "$status" != "$py_status" ] || [ "$output" != "$py_output" ] || [ "$stderr" != "$py_stderr" ]; then
    printf 'bash: status=%s\nstdout=%s\nstderr=%s\n' "$status" "$output" "$stderr" >&2
    printf 'python: status=%s\nstdout=%s\nstderr=%s\n' "$py_status" "$py_output" "$py_stderr" >&2
    return 1
  fi
  diff -r "$BATS_TEST_TMPDIR/bash" "$BATS_TEST_TMPDIR/py"
}

@test "logs: same prefix, labels and colors" {
  both info "hello"
  [ "$stderr" = "[cicdfn] hello" ]
  both success "done"
  [ "$stderr" = "[cicdfn] OK done" ]
  both warn "careful"
  [ "$stderr" = "[cicdfn] WARN careful" ]

  CICDFN_COLOR=always both warn "careful"
  [ "$stderr" = $'\033[1;33m[cicdfn]\033[0m \033[1;33mWARN careful\033[0m' ]
  CI=true both info "hello"
  [[ "$stderr" == *$'\033[1;34m'* ]]
  CI=true NO_COLOR=1 both info "hello"
  [ "$stderr" = "[cicdfn] hello" ]
}

@test "die: the given exit code, an error log (an annotation on GitHub Actions)" {
  both die 2 "bad flag"
  [ "$status" -eq 2 ]
  [ "$stderr" = "[cicdfn] ERROR bad flag" ]

  GITHUB_ACTIONS=true both die 2 "bad flag"
  [ "$stderr" = "::error::bad flag" ]
  GITHUB_ACTIONS=true both warn "careful"
  [ "$stderr" = "::warning::careful" ]
}

@test "require: ok, too old, missing" {
  both require faketool 2.5
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]

  both require faketool 2.10
  [ "$status" -eq 3 ]
  [ "$stderr" = "[cicdfn] ERROR faketool 2.5.1 found, but the minimum supported version is 2.10." ]

  both require nosuchtool 1.0
  [ "$status" -eq 3 ]
  [[ "$stderr" == *"nosuchtool >= 1.0 is required but was not found in PATH"* ]]
}

@test "run: prints then runs, the command's exit code, dry-run" {
  both run echo hi
  [ "$status" -eq 0 ]
  [ "$output" = "hi" ]
  [ "$stderr" = "+ echo hi" ]

  both run false
  [ "$status" -eq 1 ]

  usage_dry_run=true both run echo hi
  [ -z "$output" ]
  [ "$stderr" = $'+ echo hi\n[cicdfn] dry-run: command not executed' ]
  # CICDFN_DRY_RUN is the env= of the --dry-run flags: mise reads it, not the library
  CICDFN_DRY_RUN=true both run echo hi
  [ "$output" = "hi" ]
}

@test "output: nothing outside a CI" {
  both output version 1.2.3
  [ -z "$(ls -A "$BATS_TEST_TMPDIR/bash")" ]
}

@test "output: GITHUB_OUTPUT on GitHub Actions" {
  GITHUB_OUTPUT=out both output version 1.2.3
  [ "$(cat out)" = "version=1.2.3" ]
  GITHUB_OUTPUT=out both output previous ""
  [ "$(cat out)" = $'version=1.2.3\nprevious=' ]
}

@test "output: cicdfn.env dotenv on GitLab CI, CICDFN_DOTENV to move it" {
  GITLAB_CI=true both output version 1.2.3
  GITLAB_CI=true both output bump minor
  [ "$(cat cicdfn.env)" = $'version=1.2.3\nbump=minor' ]

  # Empty values are left out of the dotenv file (GitLab rules)
  GITLAB_CI=true both output previous ""
  [ "$(cat cicdfn.env)" = $'version=1.2.3\nbump=minor' ]

  CICDFN_DOTENV=build.env both output version 2.0.0
  [ "$(cat build.env)" = "version=2.0.0" ]
}

@test "output: multiline values are refused with a warning" {
  GITHUB_OUTPUT=out GITLAB_CI=true both output notes $'a\nb'
  [ "$status" -eq 0 ]
  [ "$stderr" = "[cicdfn] WARN output notes not written: multiline values are not supported" ]
  [ ! -e out ] && [ ! -e cicdfn.env ]
}

@test "home: a writable HOME is kept, otherwise it moves to the temp dir" {
  HOME="$BATS_TEST_TMPDIR" both home
  [ "$output" = "$BATS_TEST_TMPDIR" ]
  [ -z "$stderr" ]

  # HOME=/ in a container started with a user id that has no home
  mkdir -p "$BATS_TEST_TMPDIR/ro" "$BATS_TEST_TMPDIR/tmp"
  chmod 555 "$BATS_TEST_TMPDIR/ro"
  local moved="$BATS_TEST_TMPDIR/tmp/cicdfn-home-$(id -u)"
  HOME="$BATS_TEST_TMPDIR/ro" TMPDIR="$BATS_TEST_TMPDIR/tmp" both home
  [ "$status" -eq 0 ]
  [ "$output" = "$moved" ]
  [ "$stderr" = "[cicdfn] HOME ($BATS_TEST_TMPDIR/ro) is not writable: using $moved" ]
  [ -d "$moved" ]

  # RUNNER_TEMP wins over TMPDIR; an unset HOME is moved too
  HOME= RUNNER_TEMP="$BATS_TEST_TMPDIR/tmp" TMPDIR=/nowhere both home
  [ "$output" = "$moved" ]
  [ "$stderr" = "[cicdfn] HOME (unset) is not writable: using $moved" ]
}
