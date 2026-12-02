#!/usr/bin/env bats
# Tests for npm:build

bats_require_minimum_version 1.5.0

load helpers/sandbox

setup() {
  setup_sandbox
  stub_node 24.15.0
  stub_npm 11.12.1
}

# pem <name...>: one fake PEM certificate per name, concatenated (a bundle)
pem() {
  local name
  for name in "$@"; do
    printf -- '-----BEGIN CERTIFICATE-----\n%s\n-----END CERTIFICATE-----\n' "$name"
  done
}

# --- Command ------------------------------------------------------------------

@test "locally: npm install then npm run build" {
  run "$STACK/npm/build"
  [ "$status" -eq 0 ]
  [ "$(calls)" = $'npm install --no-audit --no-fund\nnpm run build' ]
  [[ "$output" == *"not in CI: installing with npm install"* ]]
  [[ "$output" == *"[cicdfn] OK npm:build finished"* ]]
}

@test "in CI: npm ci, which needs a lockfile (code 2 without one)" {
  run env CI=true "$STACK/npm/build"
  [ "$status" -eq 2 ]
  [[ "$output" == *"npm ci needs a lockfile"* ]]
  [ -z "$(calls)" ]

  echo '{}' >package-lock.json
  run env CI=true "$STACK/npm/build"
  [ "$status" -eq 0 ]
  [ "$(calls)" = $'npm ci --no-audit --no-fund\nnpm run build' ]
}

@test "--install forces the mode, --script picks the script, --dir the folder" {
  mkdir -p app
  echo '{}' >app/package.json
  run env usage_install=skip usage_script=test usage_dir=app "$STACK/npm/build"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "npm run test" ]
  [[ "$(node_env)" == "cwd=$BATS_TEST_TMPDIR/app|"* ]]

  run env CI=true usage_install=install "$STACK/npm/build"
  [ "$status" -eq 0 ]
  [[ "$(calls)" == *"npm install --no-audit --no-fund"* ]]
}

@test "--dry-run prints the commands without running them" {
  run env usage_dry_run=true "$STACK/npm/build"
  [ "$status" -eq 0 ]
  [ -z "$(calls)" ]
  [[ "$output" == *"+ npm install --no-audit --no-fund"* ]]
  [[ "$output" == *"+ npm run build"* ]]
}

# --- Extra options ------------------------------------------------------------

@test "--install-args-append goes to npm install and npm ci" {
  run env usage_install_args_append="--legacy-peer-deps --prefer-offline" "$STACK/npm/build"
  [ "$status" -eq 0 ]
  [[ "$(calls)" == "npm install --no-audit --no-fund --legacy-peer-deps --prefer-offline"$'\n'* ]]

  : >"$CALLS"
  echo '{}' >package-lock.json
  run env CI=true usage_install_args_append=--legacy-peer-deps "$STACK/npm/build"
  [ "$status" -eq 0 ]
  [[ "$(calls)" == "npm ci --no-audit --no-fund --legacy-peer-deps"$'\n'* ]]
}

@test "--script-args go after --; --install-args-append is ignored with --install skip" {
  run env usage_install=skip usage_install_args_append=--legacy-peer-deps usage_script_args="--mode production" "$STACK/npm/build"
  [ "$status" -eq 0 ]
  [ "$(calls)" = "npm run build -- --mode production" ]
  [[ "$output" == *"WARN --install skip: --install-args-append is ignored"* ]]
}

# --- Errors -------------------------------------------------------------------

@test "fails with code 3 when node is too old or npm is missing" {
  stub_node 20.11.0
  run "$STACK/npm/build"
  [ "$status" -eq 3 ]
  [[ "$output" == *"node 20.11.0 found, but the minimum supported version is 22"* ]]

  stub_node 24.15.0
  rm "$STUB_BIN/npm"
  run "$STACK/npm/build"
  [ "$status" -eq 3 ]
  [[ "$output" == *"npm >= 10 is required"* ]]
}

@test "fails with code 2 on a missing package.json or an invalid mode" {
  run env usage_dir=missing "$STACK/npm/build"
  [ "$status" -eq 2 ]
  rm package.json
  run "$STACK/npm/build"
  [ "$status" -eq 2 ]
  [[ "$output" == *"package.json not found"* ]]
  echo '{}' >package.json
  run env usage_install=yarn "$STACK/npm/build"
  [ "$status" -eq 2 ]
  [ -z "$(calls)" ]
}

# --- CA certificates ----------------------------------------------------------

@test "--ca-certs: PEM bundles and DER files end up in NODE_EXTRA_CA_CERTS, removed afterwards" {
  pem a b >bundle.pem
  printf 'DER' >corp.der
  run env usage_ca_certs="bundle.pem corp.der" "$STACK/npm/build"
  [ "$status" -eq 0 ]
  [[ "$output" == *"added 3 CA certificate(s) to NODE_EXTRA_CA_CERTS"* ]]
  env_log="$(node_env)"
  [[ "$env_log" == *"NODE_EXTRA_CA_CERTS=$TMPDIR/cicdfn-node-ca."*"/ca-bundle.pem"* ]]
  [[ "$env_log" == *$'-----BEGIN CERTIFICATE-----\na\n'* ]]
  [[ "$env_log" == *$'-----BEGIN CERTIFICATE-----\nb\n'* ]]
  [[ "$env_log" == *$'-----BEGIN CERTIFICATE-----\nREVS\n-----END CERTIFICATE-----'* ]]
  leftovers=("$TMPDIR"/*)
  [ ! -e "${leftovers[0]}" ]
}

@test "CICDFN_CA_CERTS folder, kept on top of the caller's NODE_EXTRA_CA_CERTS" {
  mkdir cas
  pem a >cas/a.crt
  pem own >own.pem
  run env CICDFN_CA_CERTS=cas NODE_EXTRA_CA_CERTS="$PWD/own.pem" "$STACK/npm/build"
  [ "$status" -eq 0 ]
  [[ "$output" == *"added 1 CA certificate(s)"* ]]
  [[ "$(node_env)" == *own*a* ]]

  : >"$CALLS"
  run env usage_ca_certs=nope.pem "$STACK/npm/build"
  [ "$status" -eq 2 ]
  [[ "$output" == *"CA certificate not found: nope.pem"* ]]
  [ -z "$(calls)" ]
}

@test "a HOME that is not writable (non-root container) moves to the temp dir" {
  mkdir -p ro
  /bin/chmod 555 ro
  run --separate-stderr env HOME="$PWD/ro" "$STACK/npm/build"
  [ "$status" -eq 0 ]
  [[ "$stderr" == *"HOME ($PWD/ro) is not writable: using $TMPDIR/cicdfn-home-"* ]]
}
