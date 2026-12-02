#!/usr/bin/env bash
# Smoke test of the CA import of maven:build in the "jvm" image, run by
# images/verify.sh from an empty temporary folder: a CA made with keytool is
# imported into a copy of the JDK truststore, which is passed to Maven.
set -euo pipefail

java_home="$(java -XshowSettings:properties -version 2>&1 | awk -F' = ' '/java\.home = /{ print $2; exit }')"
before="$(cksum <"$java_home/lib/security/cacerts")"

keytool -genkeypair -noprompt -alias smoke-ca -dname "CN=cicdfn smoke CA" \
  -keyalg EC -validity 1 -ext bc:c -keystore ca.p12 -storepass smoke123 >/dev/null 2>&1
keytool -exportcert -rfc -alias smoke-ca -keystore ca.p12 -storepass smoke123 >ca.pem

printf '<project><modelVersion>4.0.0</modelVersion><groupId>s</groupId><artifactId>s</artifactId><version>1</version></project>\n' >pom.xml

# help:system prints MAVEN_OPTS as Maven sees it
out="$(mise run maven:build --ca-certs ca.pem --goals help:system 2>&1)"
grep -q "added 1 CA certificate(s)" <<<"$out"
grep -q "MAVEN_OPTS=.*-Djavax.net.ssl.trustStore=" <<<"$out"

# The JDK's own truststore is untouched
[[ "$(cksum <"$java_home/lib/security/cacerts")" == "$before" ]]
