#!/usr/bin/env bash
# Smoke test of the CA import of npm:build in the "node" image, run by
# images/verify.sh from an empty temporary folder: a test CA is passed with
# --ca-certs, and node (started by npm) must load it as an extra CA.
set -euo pipefail

# Self-signed test CA, made for this test only (no private key kept)
cat >ca.pem <<'PEM'
-----BEGIN CERTIFICATE-----
MIIBPjCB5qADAgECAgkAtt/2iTjO7I8wCgYIKoZIzj0EAwIwGjEYMBYGA1UEAwwP
Y2ljZGZuIHNtb2tlIENBMCAXDTI2MTIwMjA5MzQzNFoYDzIxMjYxMTA4MDkzNDM0
WjAaMRgwFgYDVQQDDA9jaWNkZm4gc21va2UgQ0EwWTATBgcqhkjOPQIBBggqhkjO
PQMBBwNCAAT/7iR5ep0FcW5bHZQjXfgSlqWrjLJyST825Tso+L0Fb+kOOHiB9Jym
rau4EtL1Kh8xu3SOM2NzuEtYcKWT+NaLoxMwETAPBgNVHRMBAf8EBTADAQH/MAoG
CCqGSM49BAMCA0cAMEQCICmJgkc4JXef+XbtsBc4dJ3qqp3KpNWzFK8gxDyirRzl
AiB5pv8tuJlkAimB5AO+OC5EPbBTPTNf0NOtHD61MDhjhA==
-----END CERTIFICATE-----
PEM

cat >package.json <<'JSON'
{
  "name": "cicdfn-smoke-ca",
  "version": "1.0.0",
  "private": true,
  "scripts": {
    "show": "node -e \"console.log('extra CAs: ' + require('tls').getCACertificates('extra').length)\""
  }
}
JSON

out="$(mise run npm:build --install skip --script show --ca-certs ca.pem 2>&1)"
grep -q "added 1 CA certificate(s)" <<<"$out"
grep -q "extra CAs: 1" <<<"$out"
