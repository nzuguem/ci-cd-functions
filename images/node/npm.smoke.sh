#!/usr/bin/env bash
# Smoke test of npm in the "node" image, run by images/verify.sh from an
# empty temporary folder: npm:build of a project without dependencies (no
# network), with npm ci in CI, and the lockfile check.
set -euo pipefail

cat >package.json <<'JSON'
{
  "name": "cicdfn-smoke",
  "version": "1.0.0",
  "private": true,
  "scripts": {
    "build": "node -e \"require('fs').mkdirSync('dist',{recursive:true});require('fs').writeFileSync('dist/ok',process.argv.slice(1).join(' '))\" --"
  }
}
JSON

# In CI without a lockfile: refused (code 2)
status=0
CI=true mise run npm:build >/dev/null 2>&1 || status=$?
[[ $status -eq 2 ]]

# Locally: npm install (creates the lockfile), then the build
mise run npm:build
[[ -f package-lock.json && -f dist/ok ]]

# In CI with the lockfile: npm ci
rm -rf dist
out="$(CI=true mise run npm:build 2>&1)"
grep -q "+ npm ci" <<<"$out"
[[ -f dist/ok ]]

# Extra arguments reach the script after --
mise run npm:build --install skip --script-args=--flag
grep -q -- "--flag" dist/ok
