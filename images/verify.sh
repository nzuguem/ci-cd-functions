#!/usr/bin/env bash
# =============================================================================
# Checks, INSIDE an image, that it contains exactly its stacks:
#   1. every task of every stack is visible, and no other task is;
#   2. every tool declared for the stacks is installed, and each
#      <stack>-tools task prints them;
#   3. every smoke test of the common tools (images/common) and of every
#      stack (images/<stack>/<element>.smoke.sh) passes, each one in its own
#      empty temporary folder.
#
# Usage (the images/ folder is mounted read-only):
#   docker run --rm -v "$PWD/images:/cicdfn-images:ro" ci-cd-functions/jvm:dev \
#     bash /cicdfn-images/verify.sh
# =============================================================================
set -euo pipefail

prefix=/opt/ci-cd-functions
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}
ok() { printf 'ok: %s\n' "$*"; }

stacks="$(cat "$prefix/image-stacks")"
[[ -n "$stacks" ]] || fail "no stack recorded in $prefix/image-stacks"
ok "stacks: $(echo "$stacks" | tr '\n' ' ')"

# Run from an empty folder: only the image's system config is loaded
cd "$(mktemp -d)"

# --- 1. Tasks ----------------------------------------------------------------
expected=""
for stack in $stacks; do
  for task in "$prefix/stacks/$stack"/*; do
    if [[ -f "$task" ]]; then # stack root: no namespace (e.g. jvm-tools)
      expected="$expected$(basename "$task")"$'\n'
    fi
  done
  for task in "$prefix/stacks/$stack"/*/*; do
    ns="$(basename "$(dirname "$task")")"
    expected="$expected$ns:$(basename "$task")"$'\n'
  done
done
expected="$(printf '%s' "$expected" | sort)"
visible="$(mise tasks ls --no-header | awk '{ print $1 }' | sort)"
[[ "$visible" == "$expected" ]] ||
  fail "tasks differ. expected: $(echo "$expected" | tr '\n' ' ') visible: $(echo "$visible" | tr '\n' ' ')"
ok "tasks: $(echo "$visible" | tr '\n' ' ')"

# --- 2. Tools ----------------------------------------------------------------
missing="$(mise ls --missing --no-header 2>/dev/null || true)"
[[ -z "$missing" ]] || fail "tools not installed: $missing"
ok "tools: $(mise ls --installed --no-header | awk '{ printf "%s@%s ", $1, $2 }')"
for stack in $stacks; do
  printed="$(mise run "$stack-tools" 2>/dev/null | tail -n +2)"
  [[ "$printed" == "$(cat "/etc/mise/conf.d/$stack.toml")" ]] ||
    fail "$stack-tools does not print the tools of the $stack image"
done
ok "tools tasks: $(for stack in $stacks; do printf '%s-tools ' "$stack"; done)"

# --- 3. Smoke tests ----------------------------------------------------------
# common: tools of every image (images/common), then each stack
for stack in common $stacks; do
  for smoke in "$here/$stack"/*.smoke.sh; do
    [[ -f "$smoke" ]] || continue
    element="$(basename "$smoke" .smoke.sh)"
    (cd "$(mktemp -d)" && bash "$smoke") || fail "smoke test $stack/$element"
    ok "smoke test $stack/$element"
  done
done

echo "image verified"
