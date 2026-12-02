#!/usr/bin/env bats
# Tests for the CA import of maven:build (--ca-certs / CICDFN_CA_CERTS)

load helpers/sandbox

setup() {
  setup_sandbox
  stub_java 21
  stub_mvn 3.9.6
  export TMPDIR="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$TMPDIR"
  unset CICDFN_CA_CERTS RUNNER_TEMP
}

# pem <name...>: one fake PEM certificate per name, concatenated (a bundle)
pem() {
  local name
  for name in "$@"; do
    printf -- '-----BEGIN CERTIFICATE-----\n%s\n-----END CERTIFICATE-----\n' "$name"
  done
}

imports() { grep "^keytool -importcert" "$CALLS" || true; }
import_count() { grep -c "^keytool -importcert" "$CALLS" || true; }

@test "a PEM bundle is split: one import per certificate" {
  pem rootA intermediateB >corp-bundle.pem
  run env usage_ca_certs=corp-bundle.pem "$STACK/maven/build"
  [ "$status" -eq 0 ]
  [ "$(import_count)" -eq 2 ]
  [[ "$(imports)" == *"-alias cicdfn-corp-bundle-1 "* ]]
  [[ "$(imports)" == *"-alias cicdfn-corp-bundle-2 "* ]]
  [[ "$output" == *"added 2 CA certificate(s) to a copy of the JDK truststore"* ]]
}

@test "a folder picks up *.crt, *.pem and *.cer only" {
  mkdir cas
  pem a >cas/a.crt
  pem b >cas/b.pem
  pem c >cas/c.cer
  echo "not a cert" >cas/readme.txt
  run env usage_ca_certs=cas "$STACK/maven/build"
  [ "$status" -eq 0 ]
  [ "$(import_count)" -eq 3 ]
  [[ "$(imports)" != *readme* ]]
}

@test "a file without PEM marker is imported as is (DER)" {
  printf '\x30\x82\x01' >corp.der
  run env usage_ca_certs=corp.der "$STACK/maven/build"
  [ "$status" -eq 0 ]
  [[ "$(imports)" == *"-alias cicdfn-corp-1 "*".der"* ]]
}

@test "CICDFN_CA_CERTS is used when the flag is not given" {
  pem a >ca.pem
  run env CICDFN_CA_CERTS=ca.pem "$STACK/maven/build"
  [ "$status" -eq 0 ]
  [ "$(import_count)" -eq 1 ]
}

@test "Maven gets the truststore copy, before --maven-opts-append" {
  pem a >ca.pem
  run env MAVEN_OPTS=-Xmx1g usage_ca_certs=ca.pem usage_maven_opts_append=-Dlast=1 "$STACK/maven/build"
  [ "$status" -eq 0 ]
  opts="$(maven_env)"
  [[ "$opts" == "MAVEN_OPTS=-Xmx1g -Djavax.net.ssl.trustStore=$TMPDIR/cicdfn-truststore."*"/cacerts -Djavax.net.ssl.trustStorePassword=changeit -Djavax.net.ssl.trustStoreType=PKCS12 -Dlast=1|"* ]]
}

@test "the JDK cacerts is untouched and the copy is removed afterwards" {
  pem a >ca.pem
  run env usage_ca_certs=ca.pem "$STACK/maven/build"
  [ "$status" -eq 0 ]
  [ "$(cat "$FAKE_JDK/lib/security/cacerts")" = "original cacerts" ]
  [[ "$(imports)" == *"-keystore $TMPDIR/cicdfn-truststore."* ]]
  leftovers=("$TMPDIR"/*)
  [ ! -e "${leftovers[0]}" ]
}

@test "RUNNER_TEMP is preferred for the copy" {
  pem a >ca.pem
  mkdir runner-temp
  run env RUNNER_TEMP="$BATS_TEST_TMPDIR/runner-temp" usage_ca_certs=ca.pem "$STACK/maven/build"
  [ "$status" -eq 0 ]
  [[ "$(imports)" == *"-keystore $BATS_TEST_TMPDIR/runner-temp/cicdfn-truststore."* ]]
}

@test "a missing CA path fails with code 2, before any import" {
  run env usage_ca_certs=nope.pem "$STACK/maven/build"
  [ "$status" -eq 2 ]
  [[ "$output" == *"CA certificate not found: nope.pem"* ]]
  [ -z "$(imports)" ]
}

@test "a folder without certificates fails with code 2" {
  mkdir empty
  run env usage_ca_certs=empty "$STACK/maven/build"
  [ "$status" -eq 2 ]
  [[ "$output" == *"no CA certificate"*"in folder: empty"* ]]
}

@test "without CAs, keytool is never called and MAVEN_OPTS is untouched" {
  run "$STACK/maven/build"
  [ "$status" -eq 0 ]
  [ -z "$(imports)" ]
  [ "$(maven_env)" = "MAVEN_OPTS=<unset>|MAVEN_ARGS=<unset>" ]
}

@test "--dry-run prints the keytool commands without running them" {
  pem a >ca.pem
  run env usage_ca_certs=ca.pem usage_dry_run=true "$STACK/maven/build"
  [ "$status" -eq 0 ]
  [ -z "$(imports)" ]
  [[ "$output" == *"+ $FAKE_JDK/bin/keytool -importcert -noprompt"* ]]
}
