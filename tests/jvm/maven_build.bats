#!/usr/bin/env bats
# Tests for maven:build

bats_require_minimum_version 1.5.0

load helpers/sandbox

setup() {
  setup_sandbox
}

# --- Command ------------------------------------------------------------------

@test "runs mvn package in batch mode by default" {
  stub_java 21.0.2
  stub_mvn 3.9.6
  run "$STACK/maven/build"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "mvn --batch-mode --no-transfer-progress --file pom.xml package" ]
}

@test "passes goals, profiles and skip-tests" {
  stub_java 21
  stub_mvn 3.9.6
  run env usage_goals="clean verify" usage_profiles=ci,fast usage_skip_tests=true "$STACK/maven/build"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "mvn --batch-mode --no-transfer-progress --file pom.xml --activate-profiles ci,fast -DskipTests clean verify" ]
}

@test "--dry-run prints the command without running it" {
  stub_java 21
  stub_mvn 3.9.6
  run env usage_dry_run=true "$STACK/maven/build"
  [ "$status" -eq 0 ]
  [ -z "$(calls)" ]
  [[ "$output" == *"+ mvn --batch-mode"* ]]
}

# --- mvn or ./mvnw ------------------------------------------------------------

@test "prefers the installed mvn over ./mvnw, even with a colored --version" {
  # Colored output, as with MAVEN_ARGS=-Dstyle.color=always: ESC[1m must not
  # be read as version 1
  stub_java 21
  stub_mvn_color 3.10.2
  stub_tool mvnw "Apache Maven 3.9.6" "$BATS_TEST_TMPDIR/mvnw"
  run "$STACK/maven/build"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "mvn --batch-mode --no-transfer-progress --file pom.xml package" ]
  [[ "$output" == *"using mvn 3.10.2 from PATH (./mvnw ignored)"* ]]
}

@test "falls back to ./mvnw when mvn is missing" {
  stub_java 21
  stub_tool mvnw "Apache Maven 3.9.6" "$BATS_TEST_TMPDIR/mvnw"
  run "$STACK/maven/build"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "mvnw --batch-mode --no-transfer-progress --file pom.xml package" ]
  [[ "$output" == *"mvn not found in PATH: using ./mvnw"* ]]
}

@test "falls back to ./mvnw when mvn is too old" {
  stub_java 21
  stub_mvn 3.8.8
  stub_tool mvnw "Apache Maven 3.9.6" "$BATS_TEST_TMPDIR/mvnw"
  run "$STACK/maven/build"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "mvnw --batch-mode --no-transfer-progress --file pom.xml package" ]
  [[ "$output" == *"mvn 3.8.8 is older than 3.9.0: using ./mvnw"* ]]
}

# --- Errors -------------------------------------------------------------------

@test "fails with code 3 when java is missing" {
  stub_mvn 3.9.6
  run "$STACK/maven/build"
  [ "$status" -eq 3 ]
  [[ "$output" == *"java >= 17 is required"* ]]
}

@test "fails with code 3 when mvn is too old and there is no ./mvnw" {
  stub_java 21
  stub_mvn 3.8.8
  run "$STACK/maven/build"
  [ "$status" -eq 3 ]
  [[ "$output" == *"mvn 3.8.8 found, but the minimum supported version is 3.9.0"* ]]
}

@test "fails with code 2 when the pom file does not exist" {
  stub_java 21
  stub_mvn 3.9.6
  run env usage_file=missing/pom.xml "$STACK/maven/build"
  [ "$status" -eq 2 ]
  [ -z "$(calls)" ]
}

# --- Console output -----------------------------------------------------------

@test "colors: off by default, on in CI, off with NO_COLOR, CICDFN_COLOR wins" {
  stub_java 21
  stub_mvn 3.9.6
  run "$STACK/maven/build"
  [[ "$output" != *$'\033['* ]]
  [[ "$output" == *"[cicdfn] OK maven:build finished"* ]]
  run env CI=true "$STACK/maven/build"
  [[ "$output" == *$'\033[1;32m'* ]]
  run env CI=true NO_COLOR=1 "$STACK/maven/build"
  [[ "$output" != *$'\033['* ]]
  run env CICDFN_COLOR=always NO_COLOR=1 "$STACK/maven/build"
  [[ "$output" == *$'\033[1;32m'* ]]
}

@test "GitHub Actions errors stay plain annotations" {
  stub_mvn 3.9.6
  run env GITHUB_ACTIONS=true CI=true "$STACK/maven/build"
  [ "$status" -eq 3 ]
  [[ "$output" == "::error::java >= 17 is required"* ]]
}

# --- MAVEN_OPTS / MAVEN_ARGS --------------------------------------------------

@test "--maven-*-append append to existing variables, or set them" {
  stub_java 21
  stub_mvn 3.9.6
  run env MAVEN_OPTS=-Xmx1g usage_maven_opts_append=-Dfoo=1 usage_maven_args_append="-T 1C" "$STACK/maven/build"
  [ "$status" -eq 0 ]
  [ "$(maven_env)" = "MAVEN_OPTS=-Xmx1g -Dfoo=1|MAVEN_ARGS=-T 1C" ]
}

@test "without flags, MAVEN_OPTS and MAVEN_ARGS reach Maven unchanged (no keytool)" {
  stub_java 21
  stub_mvn 3.9.6
  run env MAVEN_OPTS=-Xmx1g MAVEN_ARGS=-e "$STACK/maven/build"
  [ "$status" -eq 0 ]
  [ "$(maven_env)" = "MAVEN_OPTS=-Xmx1g|MAVEN_ARGS=-e" ]
  [[ "$(calls)" != *keytool* ]]
}

@test "appended values are never printed" {
  stub_java 21
  stub_mvn 3.9.6
  run env usage_maven_opts_append=-Dtoken=s3cr3t usage_maven_args_append=-Dpass=hunter2 "$STACK/maven/build"
  [ "$status" -eq 0 ]
  [[ "$output" != *s3cr3t* ]]
  [[ "$output" != *hunter2* ]]
  [[ "$output" == *"appending to MAVEN_OPTS"* ]]
  [[ "$output" == *"appending to MAVEN_ARGS"* ]]
}

@test "a HOME that is not writable (non-root container) moves to the temp dir" {
  stub_java 21
  stub_mvn 3.9.6
  mkdir -p ro tmp
  /bin/chmod 555 ro
  # RUNNER_TEMP wins over TMPDIR, and GitHub Actions sets it
  run --separate-stderr env HOME="$PWD/ro" RUNNER_TEMP="$PWD/tmp" "$STACK/maven/build"
  [ "$status" -eq 0 ]
  [[ "$stderr" == *"HOME ($PWD/ro) is not writable: using $PWD/tmp/cicdfn-home-"* ]]
}
