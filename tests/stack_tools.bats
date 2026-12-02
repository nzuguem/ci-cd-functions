#!/usr/bin/env bats
# Tests for the <stack>-tools tasks (one per stack, same script everywhere)

setup() {
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  unset CICDFN_COLOR NO_COLOR FORCE_COLOR CI GITHUB_ACTIONS
}

@test "every stack has an executable <stack>-tools task printing its image tools" {
  local dir stack
  for dir in "$REPO_ROOT"/stacks/*/; do
    stack="$(basename "$dir")"
    [ -x "$dir/$stack-tools" ]
    run "$dir/$stack-tools"
    [ "$status" -eq 0 ]
    [ "${lines[0]}" = "# mise tools of the ci-cd-functions $stack stack (versions of its image)" ]
    [ "$(tail -n +2 <<<"$output")" = "$(cat "$REPO_ROOT/images/$stack/mise.toml")" ]
  done
}

