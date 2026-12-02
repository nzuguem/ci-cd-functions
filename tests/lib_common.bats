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

@test "cicdfn_tool_ok checks silently" {
  bin="$BATS_TEST_TMPDIR/bin"
  mkdir -p "$bin"
  printf '#!/usr/bin/env bash\necho "Apache Maven 3.9.6"\n' >"$bin/fakemvn"
  chmod +x "$bin/fakemvn"
  PATH="$bin:$PATH"

  run cicdfn_tool_ok fakemvn 3.9.0
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  cicdfn_tool_ok fakemvn 3.9.0
  [ "$CICDFN_TOOL_STATUS" = ok ]
  [ "$CICDFN_TOOL_FOUND" = 3.9.6 ]

  run cicdfn_tool_ok fakemvn 3.10.0
  [ "$status" -eq 1 ]
  [ -z "$output" ]

  run cicdfn_tool_ok no-such-tool 1.0
  [ "$status" -eq 1 ]
  [ -z "$output" ]
}

@test "cicdfn_tool_version ignores ANSI color codes" {
  bin="$BATS_TEST_TMPDIR/bin"
  mkdir -p "$bin"
  printf '#!/usr/bin/env bash\nprintf "\\033[1mApache Maven 3.10.2 (abc)\\033[0m\\n"\n' >"$bin/colormvn"
  chmod +x "$bin/colormvn"
  PATH="$bin:$PATH"
  [[ "$(colormvn --version)" == $'\033[1m'* ]]
  [ "$(cicdfn_tool_version colormvn)" = "3.10.2" ]
}
