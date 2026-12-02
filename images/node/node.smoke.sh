#!/usr/bin/env bash
# Smoke test of node in the "node" image, run by images/verify.sh from an
# empty temporary folder: run a script with the installed node.
set -euo pipefail

node --version
[[ "$(node -e 'console.log(["hello", "from", "node"].join(" "))')" == "hello from node" ]]
