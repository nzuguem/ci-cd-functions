#!/usr/bin/env bats
# Tests for sonar:scan

bats_require_minimum_version 1.5.0

load helpers/sandbox

setup() {
  setup_sandbox
  stub_sonar_scanner 8.5.0.16571
}

# --- Command ------------------------------------------------------------------

@test "by default: waits for the Quality Gate, without JRE provisioning" {
  run env usage_project_key=app "$STACK/sonar/scan"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "sonar-scanner -Dsonar.projectBaseDir=. -Dsonar.projectKey=app -Dsonar.qualitygate.wait=true -Dsonar.qualitygate.timeout=300 -Dsonar.scanner.skipJreProvisioning=true" ]
  [[ "$output" == *"analyzing ."* ]]
  [[ "$output" == *"[cicdfn] OK sonar:scan finished, Quality Gate passed"* ]]
}

@test "every flag" {
  mkdir -p app
  run env usage_dir=app usage_host_url=https://sonar.example usage_region=us usage_user_home=/cache/sonar \
    usage_project_key=app usage_project_name="My App" usage_organization=acme usage_sources=src/main,lib usage_project_version=1.4.0 \
    usage_properties="sonar.exclusions=**/gen/** sonar.java.binaries=target/classes" usage_timeout=600 \
    usage_scanner_args_append="-X --debug" "$STACK/sonar/scan"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "sonar-scanner -Dsonar.projectBaseDir=app -Dsonar.host.url=https://sonar.example -Dsonar.region=us -Dsonar.userHome=/cache/sonar -Dsonar.projectKey=app -Dsonar.projectName=My App -Dsonar.organization=acme -Dsonar.sources=src/main,lib -Dsonar.projectVersion=1.4.0 -Dsonar.qualitygate.wait=true -Dsonar.qualitygate.timeout=600 -Dsonar.scanner.skipJreProvisioning=true -Dsonar.exclusions=**/gen/** -Dsonar.java.binaries=target/classes -X --debug" ]
  [[ "$output" == *"analyzing app on https://sonar.example"* ]]
  # The project name is a single argument, spaces included
  grep -qx -- "-Dsonar.projectName=My App" "$ARGS"
}

@test "--scanner-java-opts-append adds to SONAR_SCANNER_JAVA_OPTS, without printing it" {
  run env usage_project_key=app usage_scanner_java_opts_append="-Xmx2g -Dsecret=s3cr3t" "$STACK/sonar/scan"
  [ "$status" -eq 0 ]
  [[ "$(scanner_env)" == *"|SONAR_SCANNER_JAVA_OPTS=-Xmx2g -Dsecret=s3cr3t" ]]
  [[ "$output" == *"appending to SONAR_SCANNER_JAVA_OPTS"* ]]
  [[ "$output" != *"s3cr3t"* ]]

  run env usage_project_key=app SONAR_SCANNER_JAVA_OPTS=-Xss4m usage_scanner_java_opts_append=-Xmx2g "$STACK/sonar/scan"
  [ "$status" -eq 0 ]
  [[ "$(/usr/bin/tail -n 1 "$SCANNER_ENV")" == *"|SONAR_SCANNER_JAVA_OPTS=-Xss4m -Xmx2g" ]]
}

@test "with --user-home, an unwritable HOME is left alone" {
  run env HOME=/nonexistent usage_project_key=app usage_user_home=/cache/sonar "$STACK/sonar/scan"
  [ "$status" -eq 0 ]
  [[ "$(scanner_env)" == "HOME=/nonexistent|"* ]]
  [[ "$output" != *"is not writable"* ]]

  run env HOME=/nonexistent usage_project_key=app "$STACK/sonar/scan"
  [ "$status" -eq 0 ]
  [[ "$output" == *"HOME (/nonexistent) is not writable"* ]]
}

@test "--no-wait doesn't wait for the Quality Gate" {
  run env usage_project_key=app usage_no_wait=true "$STACK/sonar/scan"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "sonar-scanner -Dsonar.projectBaseDir=. -Dsonar.projectKey=app -Dsonar.scanner.skipJreProvisioning=true" ]
  [[ "$output" == *"OK sonar:scan finished (Quality Gate not checked)"* ]]
}

@test "without --project-key, no properties file is read: the scanner is run as is" {
  run "$STACK/sonar/scan"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "sonar-scanner -Dsonar.projectBaseDir=. -Dsonar.qualitygate.wait=true -Dsonar.qualitygate.timeout=300 -Dsonar.scanner.skipJreProvisioning=true" ]
}

@test "--skip-jre-provisioning false lets the scanner download the JRE of the server" {
  run env usage_project_key=app usage_skip_jre_provisioning=false "$STACK/sonar/scan"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "sonar-scanner -Dsonar.projectBaseDir=. -Dsonar.projectKey=app -Dsonar.qualitygate.wait=true -Dsonar.qualitygate.timeout=300 -Dsonar.scanner.skipJreProvisioning=false" ]
  [[ "$output" == *"JRE provisioning on"* ]]

  run env usage_project_key=app usage_skip_jre_provisioning=FALSE "$STACK/sonar/scan"
  [ "$status" -eq 0 ]
  [[ "$(calls)" == *"-Dsonar.scanner.skipJreProvisioning=false" ]]
}

@test "--dry-run prints the command without running it" {
  run env usage_project_key=app usage_dry_run=true "$STACK/sonar/scan"
  [ "$status" -eq 0 ]
  [[ "$output" == *"+ sonar-scanner -Dsonar.projectBaseDir=. -Dsonar.projectKey=app"* ]]
  [[ "$output" == *"dry-run: command not executed"* ]]
  [[ "$output" != *"Quality Gate passed"* ]]
  [ -z "$(calls)" ]
}

# --- Token --------------------------------------------------------------------

@test "the token is never printed, and its absence is a warning" {
  run env usage_project_key=app "$STACK/sonar/scan"
  [ "$status" -eq 0 ]
  [[ "$output" != *"squ_secret_token"* ]]
  [[ "$(calls)" != *"squ_secret_token"* ]]

  run env -u SONAR_TOKEN usage_project_key=app "$STACK/sonar/scan"
  [ "$status" -eq 0 ]
  [[ "$output" == *"WARN SONAR_TOKEN is not set"* ]]
}

# --- sonar-scanner ------------------------------------------------------------

@test "the version is read past the timestamp of the log lines" {
  run env usage_project_key=app "$STACK/sonar/scan"
  [ "$status" -eq 0 ]
  [[ "$output" != *"WARN"* ]]
}

@test "fails with code 3 when sonar-scanner is missing or too old" {
  stub_sonar_scanner none
  run env usage_project_key=app "$STACK/sonar/scan"
  [ "$status" -eq 3 ]
  [[ "$output" == *"sonar-scanner >= 6.0 is required but was not found"* ]]

  stub_sonar_scanner 5.0.1.3006
  run env usage_project_key=app "$STACK/sonar/scan"
  [ "$status" -eq 3 ]
  [[ "$output" == *"sonar-scanner 5.0.1.3006 found, but the minimum supported version is 6.0."* ]]
  [ -z "$(calls)" ]
}

@test "a failed analysis or Quality Gate fails with code 1" {
  run env usage_project_key=app SONAR_STUB_EXIT=2 "$STACK/sonar/scan"
  [ "$status" -eq 1 ]
  [[ "$output" == *"sonar-scanner failed (analysis error, or Quality Gate failed"* ]]
}

# --- Errors -------------------------------------------------------------------

@test "fails with code 2 without a folder, a valid timeout or a valid --skip-jre-provisioning" {
  run env usage_project_key=app usage_dir=nowhere "$STACK/sonar/scan"
  [ "$status" -eq 2 ]
  [[ "$output" == *"project folder not found: nowhere"* ]]

  run env usage_project_key=app usage_timeout=5m "$STACK/sonar/scan"
  [ "$status" -eq 2 ]
  [[ "$output" == *"--timeout must be a number of seconds: 5m"* ]]

  run env usage_project_key=app usage_skip_jre_provisioning=maybe "$STACK/sonar/scan"
  [ "$status" -eq 2 ]
  [[ "$output" == *"--skip-jre-provisioning must be true or false: maybe"* ]]
  [ -z "$(calls)" ]
}
