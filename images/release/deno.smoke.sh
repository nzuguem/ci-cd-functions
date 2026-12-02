#!/usr/bin/env bash
# Smoke test of deno in the "release" image, run by images/verify.sh from an
# empty temporary folder: an extensionless TypeScript file runs with the
# flags of the TypeScript tasks (no download, no config).
set -euo pipefail

deno --version
cat >hello <<'TS'
const who: string = "deno";
console.log(`hello from ${who} ${Deno.version.deno}`);
TS
out="$(deno run --ext=ts --quiet --no-config --no-lock --no-remote --no-npm --no-prompt hello)"
[[ "$out" == "hello from deno 2."* ]]
