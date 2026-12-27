#!/bin/bash
set -euo pipefail
umask 077
for name in ASC_KEY_ID ASC_ISSUER_ID ASC_PRIVATE_KEY DISTRIBUTION_P12 P12_PASSWORD; do
  if [[ -z "${!name:-}" ]]; then
    echo "::error::Missing testflight environment secret $name"
    exit 1
  fi
done
if [[ "${VERSION:-}" != 1.5 || "${GITHUB_REF:-}" != refs/heads/fix/reference-scan ]]; then
  echo "::error::This release requires fix/reference-scan and version 1.5"
  exit 1
fi
export SIGN_DIR
SIGN_DIR=$(mktemp -d "$RUNNER_TEMP/frameshift.XXXXXX")
trap 'rm -rf "$SIGN_DIR"' EXIT
printf '%s' "$DISTRIBUTION_P12" | base64 -D > "$SIGN_DIR/distribution.p12"
unset DISTRIBUTION_P12
export FASTLANE_SKIP_UPDATE_CHECK=1 FASTLANE_OPT_OUT=1
fastlane ios beta
