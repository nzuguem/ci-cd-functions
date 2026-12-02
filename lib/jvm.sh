# shellcheck shell=bash
# =============================================================================
# ci-cd-functions — helpers shared by the JVM tasks (maven, ...).
# Requires lib/common.sh to be sourced first.
# =============================================================================

[[ -n "${CICDFN_JVM_LOADED:-}" ]] && return 0
CICDFN_JVM_LOADED=1

# Default password of the JDK cacerts (public, not a secret)
readonly CICDFN_JVM_STOREPASS="changeit"

# cicdfn_jvm_home: java.home of the java found in PATH (follows mise / JAVA_HOME)
cicdfn_jvm_home() {
  java -XshowSettings:properties -version 2>&1 |
    awk -F' = ' '/^ *java\.home = / { print $2; exit }'
}

# cicdfn_jvm_truststore <path...>
# Copies the JDK cacerts to a temporary truststore and imports into it every
# CA certificate found in the given files or folders (*.crt, *.pem, *.cer).
# PEM bundles are split (keytool only imports the first certificate of a
# file); files without a PEM marker are imported as DER.
# The JDK itself is never modified. The copy is deleted when the task exits.
# Sets:
#   CICDFN_JVM_TRUSTSTORE  path of the temporary truststore (PKCS12)
#   CICDFN_JVM_CA_COUNT    number of certificates imported
cicdfn_jvm_truststore() {
  local java_home keytool cacerts tmp_root work path file name parts n i cert
  local files=()

  # 1. The files to import (checked before touching anything)
  for path in "$@"; do
    if [[ -d "$path" ]]; then
      local found=0
      for file in "$path"/*.crt "$path"/*.pem "$path"/*.cer; do
        [[ -f "$file" ]] || continue
        files+=("$file")
        found=1
      done
      [[ $found -eq 1 ]] ||
        cicdfn_die "$CICDFN_EXIT_USAGE" "no CA certificate (*.crt, *.pem, *.cer) in folder: $path"
    elif [[ -f "$path" ]]; then
      files+=("$path")
    else
      cicdfn_die "$CICDFN_EXIT_USAGE" "CA certificate not found: $path"
    fi
  done
  [[ ${#files[@]} -gt 0 ]] || cicdfn_die "$CICDFN_EXIT_USAGE" "no CA certificate given"

  # 2. The JDK in use, its keytool and its cacerts
  java_home="$(cicdfn_jvm_home)"
  [[ -n "$java_home" ]] ||
    cicdfn_die "$CICDFN_EXIT_MISSING_TOOL" "unable to find java.home of the java in PATH"
  keytool="$java_home/bin/keytool"
  cacerts="$java_home/lib/security/cacerts"
  [[ -x "$keytool" ]] || cicdfn_die "$CICDFN_EXIT_MISSING_TOOL" "keytool not found: $keytool"
  [[ -f "$cacerts" ]] || cicdfn_die "$CICDFN_EXIT_MISSING_TOOL" "JDK truststore not found: $cacerts"

  # 3. Temporary copy, removed when the task exits
  tmp_root="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"
  work="$(mktemp -d "${tmp_root%/}/cicdfn-truststore.XXXXXX")"
  # shellcheck disable=SC2064 # expand $work now, on purpose
  trap "rm -rf '$work'" EXIT
  CICDFN_JVM_TRUSTSTORE="$work/cacerts"
  cp "$cacerts" "$CICDFN_JVM_TRUSTSTORE"
  mkdir "$work/certs"

  # 4. Import every certificate
  CICDFN_JVM_CA_COUNT=0
  for file in "${files[@]}"; do
    name="$(basename "$file")"
    name="${name%.*}"
    parts="$(awk -v dir="$work/certs" -v base="$name" '
      /-----BEGIN CERTIFICATE-----/ { n++; out = dir "/" base "-" n ".pem" }
      out != "" { print > out }
      /-----END CERTIFICATE-----/ { close(out); out = "" }
      END { print n + 0 }
    ' "$file")"
    if [[ "$parts" -eq 0 ]]; then
      # No PEM marker: a single DER certificate
      cp "$file" "$work/certs/$name-1.der"
      set -- "$work/certs/$name-1.der"
    else
      set --
      for ((i = 1; i <= parts; i++)); do
        set -- "$@" "$work/certs/$name-$i.pem"
      done
    fi
    n=0
    for cert in "$@"; do
      n=$((n + 1))
      cicdfn_run "$keytool" -importcert -noprompt \
        -keystore "$CICDFN_JVM_TRUSTSTORE" -storepass "$CICDFN_JVM_STOREPASS" \
        -alias "cicdfn-$name-$n" -file "$cert" >&2
      CICDFN_JVM_CA_COUNT=$((CICDFN_JVM_CA_COUNT + 1))
    done
  done
  export CICDFN_JVM_TRUSTSTORE CICDFN_JVM_CA_COUNT
}
