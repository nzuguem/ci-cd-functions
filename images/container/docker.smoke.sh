#!/usr/bin/env bash
# Smoke test of docker:build in the "container" image, run by images/verify.sh
# from an empty temporary folder. The image holds no Docker daemon, so the
# build itself runs in dry-run: buildx must be found, and the command right.
set -euo pipefail

docker --version
docker-cli-plugin-docker-buildx version

printf 'FROM scratch\n' >Dockerfile

out="$(mise run docker:build --dry-run --tag smoke:1 --build-args A=1 2>&1)"
grep -q "using standalone buildx" <<<"$out"
grep -q -- "+ docker-cli-plugin-docker-buildx build --file ./Dockerfile --tag smoke:1 --build-arg A=1 --load ." <<<"$out"

# --push without a tag: refused (code 2)
status=0
mise run docker:build --push >/dev/null 2>&1 || status=$?
[[ $status -eq 2 ]]
