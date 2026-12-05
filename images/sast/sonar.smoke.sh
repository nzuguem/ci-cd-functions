#!/usr/bin/env bash
# Smoke test of sonar:scan in the "sast" image, run by images/verify.sh from
# an empty temporary folder. The image has no SonarQube to talk to, so the
# analysis runs in dry-run: the scanner must be found, and the command right.
set -euo pipefail

sonar-scanner --version

out="$(mise run sonar:scan --dry-run --project-key smoke --project-version 1.0.0 2>&1)"
grep -q -- "+ sonar-scanner -Dsonar.projectBaseDir=. -Dsonar.projectKey=smoke -Dsonar.projectVersion=1.0.0 -Dsonar.qualitygate.wait=true -Dsonar.qualitygate.timeout=300 -Dsonar.scanner.skipJreProvisioning=true" <<<"$out"

# Flags with a Sonar variable read it (env= of mise)
out="$(SONAR_HOST_URL=https://sonar.example SONAR_REGION=us mise run sonar:scan --dry-run -k smoke 2>&1)"
grep -q -- "+ sonar-scanner -Dsonar.projectBaseDir=. -Dsonar.host.url=https://sonar.example -Dsonar.region=us -Dsonar.projectKey=smoke" <<<"$out"

out="$(SONAR_SCANNER_SKIP_JRE_PROVISIONING=false mise run sonar:scan --dry-run -k smoke 2>&1)"
grep -q -- "-Dsonar.scanner.skipJreProvisioning=false" <<<"$out"

# A timeout that is not a number of seconds: refused (code 2)
status=0
mise run sonar:scan --timeout 5m >/dev/null 2>&1 || status=$?
[[ $status -eq 2 ]]
