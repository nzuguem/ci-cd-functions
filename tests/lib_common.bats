#!/usr/bin/env bats
# Unit tests for lib/common.sh
# (the rest of the library is covered through the task tests)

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

@test "cicdfn_tool_version reads kubectl and helm (no --version flag)" {
  local bin="$BATS_TEST_TMPDIR/bin"
  mkdir -p "$bin"
  printf '#!/usr/bin/env bash\n[[ "$*" == "version --client" ]] && printf "Client Version: v1.37.3\\nKustomize Version: v5.7.1\\n"\n' >"$bin/kubectl"
  printf '#!/usr/bin/env bash\n[[ "$*" == "version --short" ]] && echo v3.22.1+g0123abc\n' >"$bin/helm"
  chmod +x "$bin/kubectl" "$bin/helm"
  PATH="$bin:$PATH"
  [ "$(cicdfn_tool_version kubectl)" = "1.37.3" ]
  [ "$(cicdfn_tool_version helm)" = "3.22.1" ]
}
