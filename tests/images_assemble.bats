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
  # Tools of every image (e.g. fnox)
  mkdir -p "$SRC/images/common"
  printf '[tools]\ncommon-tool = "1"\n' >"$SRC/images/common/mise.toml"
}

@test "a stack image contains only that stack, and never installs at run time" {
  run bash "$REPO_ROOT/images/assemble.sh" "$SRC" "$OUT" alpha
  [ "$status" -eq 0 ]
  [ -f "$OUT/opt/ci-cd-functions/lib/common.sh" ]
  [ -d "$OUT/opt/ci-cd-functions/stacks/alpha" ]
  [ ! -e "$OUT/opt/ci-cd-functions/stacks/beta" ]
  [ "$(LC_ALL=C ls "$OUT/etc/mise/conf.d" | tr '\n' ' ')" = "_common.toml alpha.toml " ]
  cmp "$SRC/images/common/mise.toml" "$OUT/etc/mise/conf.d/_common.toml"
  # Read by the alpha-tools task, at the same relative path as in the repo
  cmp "$SRC/images/alpha/mise.toml" "$OUT/opt/ci-cd-functions/images/alpha/mise.toml"
  grep -qx 'includes = \["/opt/ci-cd-functions/stacks/alpha"\]' "$OUT/etc/mise/config.toml"
  grep -qx 'auto_install = false' "$OUT/etc/mise/config.toml"
  grep -qx 'task.run_auto_install = false' "$OUT/etc/mise/config.toml"
}

@test "the golden image (all) contains every stack" {
  run bash "$REPO_ROOT/images/assemble.sh" "$SRC" "$OUT" all
  [ "$status" -eq 0 ]
  [ "$(cat "$OUT/opt/ci-cd-functions/image-stacks" | tr '\n' ' ')" = "alpha beta " ]
  [ "$(LC_ALL=C ls "$OUT/etc/mise/conf.d" | tr '\n' ' ')" = "_common.toml alpha.toml beta.toml " ]
  grep -qx 'includes = \["/opt/ci-cd-functions/stacks/alpha", "/opt/ci-cd-functions/stacks/beta"\]' "$OUT/etc/mise/config.toml"
}

@test "invalid stacks are refused (code 2)" {
  run bash "$REPO_ROOT/images/assemble.sh" "$SRC" "$OUT" gamma
  [ "$status" -eq 2 ]
  [[ "$output" == *"unknown stack: gamma"* ]]

  rm "$SRC/images/beta/mise.toml"
  run bash "$REPO_ROOT/images/assemble.sh" "$SRC" "$BATS_TEST_TMPDIR/out2" all
  [ "$status" -eq 2 ]
  [[ "$output" == *"missing images/beta/mise.toml"* ]]
}

@test "the tools of every image are required (code 2)" {
  rm "$SRC/images/common/mise.toml"
  run bash "$REPO_ROOT/images/assemble.sh" "$SRC" "$OUT" alpha
  [ "$status" -eq 2 ]
  [[ "$output" == *"missing images/common/mise.toml"* ]]
}
