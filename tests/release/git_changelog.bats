#!/usr/bin/env bats
# Tests for git:changelog (a TypeScript task run by Deno). Uses the real git
# and deno, in a throwaway repository.

bats_require_minimum_version 1.5.0

setup() {
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  TASK="$REPO_ROOT/stacks/release/git/changelog"

  unset CICDFN_COLOR NO_COLOR FORCE_COLOR CI GITHUB_ACTIONS \
    usage_from usage_to usage_tag_prefix usage_title usage_output
  # The repository lives outside this project: pin the deno of its mise.toml
  MISE_DENO_VERSION="$(cd "$REPO_ROOT" && mise current deno)"
  export MISE_DENO_VERSION
  # No user/system git config, a fixed identity
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
  export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com

  cd "$BATS_TEST_TMPDIR" || return 1
  git init -q repo
  cd repo || return 1
  commit "feat: first feature"
  git tag v1.0.0
  commit "feat(api): new flag"
  commit "fix: null check"
  commit "chore: bump deps"
  commit "refactor(config): new layout" "BREAKING CHANGE: the config file moved"
  git tag v2.0.0
  commit "perf: faster start"
  commit "docs: readme"
}

# commit <message...>: empty commit (each argument is a -m paragraph)
commit() {
  local args=() msg
  for msg in "$@"; do args+=(-m "$msg"); done
  git commit -q --allow-empty "${args[@]}"
}

sha() { git rev-parse --short "$1"; }

@test "default range: since the last version tag, titled Unreleased" {
  run --separate-stderr "$TASK"
  [ "$status" -eq 0 ]
  [[ "$output" == "## Unreleased ("*")"$'\n\n'"### Performance"$'\n'"- faster start ($(sha HEAD~1))" ]]
  [[ "$stderr" == *"v2.0.0..HEAD: 2 commit(s), 1 performance"* ]]
  [[ "$stderr" == *"[cicdfn] OK git:changelog finished"* ]]
}

@test "--from/--to: the range between two tags, titled with the --to version" {
  run --separate-stderr env usage_from=v1.0.0 usage_to=v2.0.0 "$TASK"
  [ "$status" -eq 0 ]
  [[ "$output" == "## 2.0.0 ("* ]]
  [[ "$output" == *"### Features"$'\n'"- **api:** new flag ($(sha v2.0.0~3))"* ]]
  [[ "$output" == *"### Bug fixes"$'\n'"- null check ($(sha v2.0.0~2))"* ]]
  # Other types are left out, earlier commits too
  [[ "$output" != *"bump deps"* && "$output" != *"first feature"* ]]

  # --to alone: --from is the version tag before it
  run --separate-stderr env usage_to=v2.0.0 "$TASK"
  [[ "$stderr" == *"v1.0.0..v2.0.0: 4 commit(s)"* ]]
}

@test "breaking changes (! or footer) get their own section first" {
  commit "feat(cli)!: drop --legacy"
  run --separate-stderr env usage_from=v1.0.0 usage_title=next "$TASK"
  [ "$status" -eq 0 ]
  [[ "$output" == "## next ("*")"$'\n\n'"### ⚠ Breaking changes"$'\n'"- **cli:** drop --legacy ($(sha HEAD))"$'\n'"- **config:** the config file moved ($(sha v2.0.0))"$'\n\n'"### Features"* ]]
  [[ "$stderr" == *"2 breaking changes, 2 features"* ]]
}

@test "no version tag before --to: the whole history" {
  run --separate-stderr env usage_to=v1.0.0 "$TASK"
  [ "$status" -eq 0 ]
  [[ "$output" == *"- first feature"* ]]
  [[ "$stderr" == *"no vX.Y.Z tag before v1.0.0: whole history"* ]]

  # Nothing notable in the range
  run --separate-stderr env usage_from=v1.0.0 usage_to=v1.0.0 "$TASK"
  [[ "$output" == *"No notable changes."* ]]
}

@test "--output writes the file, stdout stays empty" {
  run --separate-stderr env usage_output=CHANGELOG.md "$TASK"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [[ "$(cat CHANGELOG.md)" == "## Unreleased ("* ]]
  [[ "$stderr" == *"changelog written to CHANGELOG.md"* ]]
}

@test "unknown ref or outside a git repository: code 2" {
  run env usage_from=nope "$TASK"
  [ "$status" -eq 2 ]
  [[ "$output" == *"--from: unknown git ref: nope"* ]]

  cd "$BATS_TEST_TMPDIR"
  run "$TASK"
  [ "$status" -eq 2 ]
  [[ "$output" == *"not a git repository"* ]]
}
