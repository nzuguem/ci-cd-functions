#!/usr/bin/env bash
# Smoke test of uv in the "release" image, run by images/verify.sh from an
# empty temporary folder: a PEP 723 script runs offline, with the image's
# python (no download).
set -euo pipefail

uv --version
cat >hello.py <<'PY'
# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
import sys
print(f"hello from python {sys.version_info.major}.{sys.version_info.minor}")
PY
out="$(uv run --script --quiet --offline --no-python-downloads hello.py)"
[[ "$out" == "hello from python 3."* ]]
