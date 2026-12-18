#!/bin/bash
# Validate the exported payload, including the nested extension, before upload.
set -euo pipefail
app=${1:?Expected path to FrameShift.app}
version=${2:?Expected marketing version}
number=${3:?Expected build number}
team=23D2L2P29Q
bundle=com.anirudhkamath.frameshift

verify() {
  local target=$1 identifier=$2 key expected requirement
  for key in CFBundleIdentifier CFBundleShortVersionString CFBundleVersion; do
    case "$key" in
      CFBundleIdentifier) expected=$identifier ;;
      CFBundleShortVersionString) expected=$version ;;
      CFBundleVersion) expected=$number ;;
    esac
    if [[ $(plutil -extract "$key" raw "$target/Info.plist") != "$expected" ]]; then
      echo "::error::Unexpected $key in $identifier"
      exit 1
    fi
  done
  requirement="anchor apple generic and certificate leaf[subject.OU] = \"$team\" and entitlement[\"application-identifier\"] = \"$team.$identifier\""
  codesign --verify --strict -R="$requirement" "$target"
  if ! codesign -dv --verbose=2 "$target" 2>&1 | grep '^Authority=Apple Distribution:' >/dev/null; then
    echo "::error::Missing Apple Distribution signature for $identifier"
    exit 1
  fi
  echo "Verified $identifier $version ($number)"
}

verify "$app/PlugIns/FrameShiftControls.appex" "$bundle.controls"
verify "$app" "$bundle"
