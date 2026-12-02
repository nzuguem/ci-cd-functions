#!/usr/bin/env bats
# Tests for maven:build

load helpers/sandbox

setup() {
  setup_sandbox
}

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

@test "prefers the installed mvn over ./mvnw" {
  stub_java 21
  stub_mvn 3.9.6
  stub_tool mvnw "Apache Maven 3.9.6" "$BATS_TEST_TMPDIR/mvnw"
  run "$STACK/maven/build"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "mvn --batch-mode --no-transfer-progress --file pom.xml package" ]
  [[ "$output" == *"using mvn 3.9.6 from PATH (./mvnw ignored)"* ]]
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

@test "no ./mvnw log line when the project has no wrapper" {
  stub_java 21
  stub_mvn 3.9.6
  run "$STACK/maven/build"
  [ "$status" -eq 0 ]
  [[ "$output" != *"mvnw"* ]]
}

@test "fails with code 3 when java is missing" {
  stub_mvn 3.9.6
  run "$STACK/maven/build"
  [ "$status" -eq 3 ]
  [[ "$output" == *"java >= 17 is required"* ]]
}

@test "fails with code 3 when java is too old" {
  stub_java 1.8.0_402
  stub_mvn 3.9.6
  run "$STACK/maven/build"
  [ "$status" -eq 3 ]
  [[ "$output" == *"minimum supported version is 17"* ]]
}

@test "fails with code 3 when mvn is too old" {
  stub_java 21
  stub_mvn 3.8.8
  run "$STACK/maven/build"
  [ "$status" -eq 3 ]
  [[ "$output" == *"mvn 3.8.8 found"* ]]
}

@test "fails with code 2 when the pom file does not exist" {
  stub_java 21
  stub_mvn 3.9.6
  run env usage_file=missing/pom.xml "$STACK/maven/build"
  [ "$status" -eq 2 ]
}

@test "--dry-run prints the command without running it" {
  stub_java 21
  stub_mvn 3.9.6
  run env usage_dry_run=true "$STACK/maven/build"
  [ "$status" -eq 0 ]
  [ -z "$(calls)" ]
  [[ "$output" == *"+ mvn --batch-mode"* ]]
}

@test "no colors when stderr is not a terminal" {
  stub_java 21
  stub_mvn 3.9.6
  run "$STACK/maven/build"
  [ "$status" -eq 0 ]
  [[ "$output" != *$'\033['* ]]
  [[ "$output" == *"[cicdfn] OK maven:build finished"* ]]
}

@test "colors are on in CI and off with NO_COLOR" {
  stub_java 21
  stub_mvn 3.9.6
  run env CI=true "$STACK/maven/build"
  [[ "$output" == *$'\033[1;32m'* ]]
  run env CI=true NO_COLOR=1 "$STACK/maven/build"
  [[ "$output" != *$'\033['* ]]
}

@test "CICDFN_COLOR=always colors errors in red" {
  stub_mvn 3.9.6
  run env CICDFN_COLOR=always NO_COLOR=1 "$STACK/maven/build"
  [ "$status" -eq 3 ]
  [[ "$output" == *$'\033[1;31m'"ERROR java >= 17 is required"* ]]
}

@test "GitHub Actions errors stay plain annotations" {
  stub_mvn 3.9.6
  run env GITHUB_ACTIONS=true CI=true "$STACK/maven/build"
  [ "$status" -eq 3 ]
  [[ "$output" == "::error::java >= 17 is required"* ]]
}

@test "--maven-opts-append appends to an existing MAVEN_OPTS" {
  stub_java 21
  stub_mvn 3.9.6
  run env MAVEN_OPTS=-Xmx1g usage_maven_opts_append=-Dfoo=1 "$STACK/maven/build"
  [ "$status" -eq 0 ]
  [ "$(maven_env)" = "MAVEN_OPTS=-Xmx1g -Dfoo=1|MAVEN_ARGS=<unset>" ]
}

@test "--maven-opts-append sets MAVEN_OPTS when there was none" {
  stub_java 21
  stub_mvn 3.9.6
  run env usage_maven_opts_append=-Xmx2g "$STACK/maven/build"
  [ "$status" -eq 0 ]
  [ "$(maven_env)" = "MAVEN_OPTS=-Xmx2g|MAVEN_ARGS=<unset>" ]
}

@test "--maven-args-append appends to an existing MAVEN_ARGS" {
  stub_java 21
  stub_mvn 3.9.6
  run env MAVEN_ARGS=-e usage_maven_args_append="-T 1C" "$STACK/maven/build"
  [ "$status" -eq 0 ]
  [ "$(maven_env)" = "MAVEN_OPTS=<unset>|MAVEN_ARGS=-e -T 1C" ]
}

@test "without the flags, MAVEN_OPTS and MAVEN_ARGS reach Maven unchanged" {
  stub_java 21
  stub_mvn 3.9.6
  run env MAVEN_OPTS=-Xmx1g MAVEN_ARGS=-e "$STACK/maven/build"
  [ "$status" -eq 0 ]
  [ "$(maven_env)" = "MAVEN_OPTS=-Xmx1g|MAVEN_ARGS=-e" ]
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

@test "a colored mvn --version is read correctly (MAVEN_ARGS=-Dstyle.color=always)" {
  stub_java 21
  stub_mvn_color 3.10.2
  stub_tool mvnw "Apache Maven 3.9.6" "$BATS_TEST_TMPDIR/mvnw"
  run "$STACK/maven/build"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "mvn --batch-mode --no-transfer-progress --file pom.xml package" ]
  [[ "$output" == *"using mvn 3.10.2 from PATH (./mvnw ignored)"* ]]
}
