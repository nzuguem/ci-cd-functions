#!/usr/bin/env bats
# Tests for images/assemble.sh (stack selection of the images)

setup() {
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  SRC="$BATS_TEST_TMPDIR/src"
  OUT="$BATS_TEST_TMPDIR/out"
  mkdir -p "$SRC/images" "$SRC/stacks"
  cp -R "$REPO_ROOT/lib" "$SRC/lib"
  # Two fake stacks, so that the golden image has something to merge
  for stack in alpha beta; do
    mkdir -p "$SRC/stacks/$stack/$stack"
    : >"$SRC/stacks/$stack/$stack/build"
    mkdir -p "$SRC/images/$stack"
    printf '[tools]\n%s-tool = "1"\n' "$stack" >"$SRC/images/$stack/mise.toml"
  done
}

@test "a stack image contains only that stack" {
  run bash "$REPO_ROOT/images/assemble.sh" "$SRC" "$OUT" alpha
  [ "$status" -eq 0 ]
  [ -f "$OUT/opt/ci-cd-functions/lib/common.sh" ]
  [ -d "$OUT/opt/ci-cd-functions/stacks/alpha" ]
  [ ! -e "$OUT/opt/ci-cd-functions/stacks/beta" ]
  [ "$(ls "$OUT/etc/mise/conf.d")" = "alpha.toml" ]
  grep -qx 'includes = \["/opt/ci-cd-functions/stacks/alpha"\]' "$OUT/etc/mise/config.toml"
}

@test "the golden image (all) contains every stack" {
  run bash "$REPO_ROOT/images/assemble.sh" "$SRC" "$OUT" all
  [ "$status" -eq 0 ]
  [ "$(cat "$OUT/opt/ci-cd-functions/image-stacks" | tr '\n' ' ')" = "alpha beta " ]
  [ "$(ls "$OUT/etc/mise/conf.d" | tr '\n' ' ')" = "alpha.toml beta.toml " ]
  grep -qx 'includes = \["/opt/ci-cd-functions/stacks/alpha", "/opt/ci-cd-functions/stacks/beta"\]' "$OUT/etc/mise/config.toml"
}

@test "never installs tools at run time" {
  run bash "$REPO_ROOT/images/assemble.sh" "$SRC" "$OUT" alpha
  grep -qx 'auto_install = false' "$OUT/etc/mise/config.toml"
  grep -qx 'task.run_auto_install = false' "$OUT/etc/mise/config.toml"
}

@test "an unknown stack is refused (code 2)" {
  run bash "$REPO_ROOT/images/assemble.sh" "$SRC" "$OUT" gamma
  [ "$status" -eq 2 ]
  [[ "$output" == *"unknown stack: gamma"* ]]
}

@test "a stack without images/<stack>/mise.toml is refused (code 2)" {
  rm "$SRC/images/beta/mise.toml"
  run bash "$REPO_ROOT/images/assemble.sh" "$SRC" "$OUT" all
  [ "$status" -eq 2 ]
  [[ "$output" == *"missing images/beta/mise.toml"* ]]
}

@test "the real repo has images/<stack>/mise.toml for every stack" {
  for dir in "$REPO_ROOT"/stacks/*/; do
    [ -f "$REPO_ROOT/images/$(basename "$dir")/mise.toml" ]
  done
}
