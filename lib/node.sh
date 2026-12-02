# shellcheck shell=bash
# =============================================================================
# ci-cd-functions — helpers shared by the Node.js tasks (npm, ...).
# Requires lib/common.sh to be sourced first.
# =============================================================================

[[ -n "${CICDFN_NODE_LOADED:-}" ]] && return 0
CICDFN_NODE_LOADED=1

# cicdfn_node_ca_bundle <path...>
# Builds a temporary PEM bundle holding every CA certificate found in the
# given files or folders (*.crt, *.pem, *.cer), for NODE_EXTRA_CA_CERTS.
# PEM files (bundles included) are copied as is; files without a PEM marker
# are converted from DER. A file already named by the caller's
# NODE_EXTRA_CA_CERTS is kept at the top of the bundle (never replaced).
# The bundle is deleted when the task exits.
# Sets:
#   CICDFN_NODE_CA_BUNDLE  path of the temporary bundle
#   CICDFN_NODE_CA_COUNT   number of certificates added (caller's not counted)
cicdfn_node_ca_bundle() {
  local file n

  # 1. The files to add (checked before touching anything)
  cicdfn_ca_files "$@"

  # 2. Temporary bundle, removed when the task exits
  cicdfn_temp_dir node-ca
  CICDFN_NODE_CA_BUNDLE="$CICDFN_TEMP_DIR/ca-bundle.pem"
  : >"$CICDFN_NODE_CA_BUNDLE"
  if [[ -n "${NODE_EXTRA_CA_CERTS:-}" ]]; then
    [[ -f "$NODE_EXTRA_CA_CERTS" ]] ||
      cicdfn_die "$CICDFN_EXIT_USAGE" "NODE_EXTRA_CA_CERTS file not found: $NODE_EXTRA_CA_CERTS"
    cat "$NODE_EXTRA_CA_CERTS" >>"$CICDFN_NODE_CA_BUNDLE"
    printf '\n' >>"$CICDFN_NODE_CA_BUNDLE"
  fi

  # 3. Add every certificate
  CICDFN_NODE_CA_COUNT=0
  for file in "${CICDFN_CA_FILES[@]}"; do
    n="$(LC_ALL=C grep -c -- '-----BEGIN CERTIFICATE-----' "$file" || true)" # binary-safe (DER)
    if [[ "$n" -eq 0 ]]; then
      # No PEM marker: a single DER certificate
      {
        echo "-----BEGIN CERTIFICATE-----"
        base64 <"$file" | tr -d '\n' | fold -w 64
        printf '\n%s\n' "-----END CERTIFICATE-----"
      } >>"$CICDFN_NODE_CA_BUNDLE"
      n=1
    else
      cat "$file" >>"$CICDFN_NODE_CA_BUNDLE"
      printf '\n' >>"$CICDFN_NODE_CA_BUNDLE"
    fi
    CICDFN_NODE_CA_COUNT=$((CICDFN_NODE_CA_COUNT + n))
  done
  export CICDFN_NODE_CA_BUNDLE CICDFN_NODE_CA_COUNT
}
