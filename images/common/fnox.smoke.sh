#!/usr/bin/env bash
# Smoke test of fnox, installed in every image, run by images/verify.sh from
# an empty temporary folder: a secret from fnox.toml reaches the command.
set -euo pipefail

cat >fnox.toml <<'TOML'
[secrets]
CICDFN_SMOKE = { default = "ok" }
TOML

[[ "$(fnox exec -- printenv CICDFN_SMOKE)" == "ok" ]]
