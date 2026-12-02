#!/usr/bin/env bats
# Unit tests for lib/common.sh

setup() {
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  # shellcheck source=../lib/common.sh
  source "$REPO_ROOT/lib/common.sh"
}

@test "cicdfn_version_ge compares versions numerically" {
  cicdfn_version_ge 3.10.0 3.9.0
  cicdfn_version_ge 3.9.0 3.9.0
  cicdfn_version_ge 21 17
  cicdfn_version_ge 17.0.1-ea 17
  run cicdfn_version_ge 3.8.8 3.9.0
  [ "$status" -eq 1 ]
  run cicdfn_version_ge 1.8.0 17
  [ "$status" -eq 1 ]
}

@test "cicdfn_is_true recognises true values" {
  cicdfn_is_true true
  cicdfn_is_true TRUE
  cicdfn_is_true 1
  cicdfn_is_true yes
  run cicdfn_is_true false
  [ "$status" -eq 1 ]
  run cicdfn_is_true ""
  [ "$status" -eq 1 ]
}
