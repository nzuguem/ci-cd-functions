#!/usr/bin/env bash
# Smoke test of git:next-version in the "release" image, run by
# images/verify.sh from an empty temporary folder: version tags and
# Conventional Commits in a throwaway repository.
set -euo pipefail

export GIT_AUTHOR_NAME=smoke GIT_AUTHOR_EMAIL=smoke@example.com
export GIT_COMMITTER_NAME=smoke GIT_COMMITTER_EMAIL=smoke@example.com
git init -q
git commit -q --allow-empty -m "chore: init"
[[ "$(mise run git:next-version 2>/dev/null)" == "0.1.0" ]]

git tag v1.2.3
git commit -q --allow-empty -m "feat: something"
[[ "$(mise run git:next-version 2>/dev/null)" == "1.3.0" ]]

git commit -q --allow-empty -m "fix!: breaking"
[[ "$(mise run git:next-version 2>/dev/null)" == "2.0.0" ]]

# git:changelog of the same range: one section per kind of change
out="$(mise run git:changelog 2>/dev/null)"
grep -q "^## Unreleased" <<<"$out"
grep -q "^### ⚠ Breaking changes" <<<"$out"
grep -q "^### Features" <<<"$out"
