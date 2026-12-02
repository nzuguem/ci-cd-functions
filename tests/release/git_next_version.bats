#!/usr/bin/env bats
# Tests for git:next-version (a Python task run by uv). Uses the real git,
# uv and python, in a throwaway repository.

bats_require_minimum_version 1.5.0

setup() {
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  TASK="$REPO_ROOT/stacks/release/git/next-version"

  unset CICDFN_COLOR NO_COLOR FORCE_COLOR CI GITHUB_ACTIONS GITHUB_OUTPUT \
    GITLAB_CI CICDFN_DOTENV usage_tag_prefix usage_initial
  # No user/system git config, a fixed identity
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
  export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com

  cd "$BATS_TEST_TMPDIR" || return 1
  git init -q repo
  cd repo || return 1
  commit "chore: init"
}

# commit <message...>: empty commit (each argument is a -m paragraph)
commit() {
  local args=() msg
  for msg in "$@"; do args+=(-m "$msg"); done
  git commit -q --allow-empty "${args[@]}"
}

# next: stdout only (logs go to stderr)
next() { "$TASK" 2>/dev/null; }

@test "no version tag: the initial version (--initial to change it, X.Y.Z only)" {
  run --separate-stderr "$TASK"
  [ "$status" -eq 0 ]
  [ "$output" = "0.1.0" ]
  [[ "$stderr" == *"no vX.Y.Z tag found"* ]]

  [ "$(usage_initial=1.0.0 next)" = "1.0.0" ]

  run env usage_initial=1.0 "$TASK"
  [ "$status" -eq 2 ]
  [[ "$output" == *"invalid --initial version: 1.0"* ]]
}

@test "fix -> patch, feat -> minor, the highest bump wins" {
  git tag v1.2.3
  commit "docs: readme"
  commit "fix(api): null check"
  [ "$(next)" = "1.2.4" ]
  commit "feat: new flag"
  commit "perf: faster"
  [ "$(next)" = "1.3.0" ]
}

@test "each commit since the tag is logged with the bump it causes" {
  git tag v1.2.3
  commit "docs: readme"
  local docs feat
  docs="$(git rev-parse --short HEAD)"
  commit "feat: new flag"
  feat="$(git rev-parse --short HEAD)"
  run --separate-stderr "$TASK"
  [ "$status" -eq 0 ]
  [ "$output" = "1.3.0" ]
  [[ "$stderr" == *"2 commit(s) since v1.2.3: minor bump"* ]]
  [[ "$stderr" == *"  minor  $feat feat: new flag"$'\n'*"  -      $docs docs: readme"* ]]
}

@test "breaking change (type! or footer) -> major" {
  git tag v1.2.3
  commit "feat!: drop the old flag"
  [ "$(next)" = "2.0.0" ]

  git tag v2.0.0
  commit "refactor: new config" "BREAKING CHANGE: the config file moved"
  run --separate-stderr "$TASK"
  [ "$output" = "3.0.0" ]
  [[ "$stderr" == *"  major  $(git rev-parse --short HEAD) refactor: new config (BREAKING CHANGE footer)"* ]]
}

@test "no release-worthy commit: the last version again" {
  git tag v1.2.3
  run --separate-stderr "$TASK"
  [ "$status" -eq 0 ]
  [ "$output" = "1.2.3" ]
  [[ "$stderr" == *"0 commit(s) since v1.2.3, none needing a release"* ]]

  commit "chore: deps" "ci: cache"
  [ "$(next)" = "1.2.3" ]
}

@test "highest merged tag wins, --tag-prefix picks the tags" {
  git tag v1.10.0
  git tag v1.9.0
  git tag release-4.0.0
  git tag v9.9.9-rc1
  git checkout -q -b other
  commit "feat: unmerged"
  git tag v5.0.0
  git checkout -q -
  commit "fix: a bug"
  [ "$(next)" = "1.10.1" ]
  [ "$(usage_tag_prefix=release- next)" = "4.0.1" ]
}

@test "GITHUB_OUTPUT gets version, previous and bump; only the version on stdout" {
  git tag v0.3.0
  commit "feat: x"
  export GITHUB_OUTPUT="$BATS_TEST_TMPDIR/out"
  run --separate-stderr "$TASK"
  [ "$status" -eq 0 ]
  [ "$output" = "0.4.0" ]
  [[ "$stderr" == *"[cicdfn] OK git:next-version 0.3.0 -> 0.4.0"* ]]
  [ "$(cat "$GITHUB_OUTPUT")" = $'version=0.4.0\nprevious=0.3.0\nbump=minor' ]
}

@test "GitLab CI: version, previous and bump in the cicdfn.env dotenv report" {
  export GITLAB_CI=true
  run --separate-stderr "$TASK"
  [ "$output" = "0.1.0" ]
  # No previous version: left out (no empty value in a dotenv file)
  [ "$(cat cicdfn.env)" = $'version=0.1.0\nbump=initial' ]

  rm cicdfn.env
  git tag v0.3.0
  commit "fix: x"
  run --separate-stderr "$TASK"
  [ "$(cat cicdfn.env)" = $'version=0.3.1\nprevious=0.3.0\nbump=patch' ]
}

@test "outside a git repository: code 2" {
  cd "$BATS_TEST_TMPDIR"
  run "$TASK"
  [ "$status" -eq 2 ]
  [[ "$output" == *"not a git repository"* ]]
}
