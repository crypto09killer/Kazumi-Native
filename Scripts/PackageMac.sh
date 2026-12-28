#!/bin/bash
# Retain the standalone Mac rehearsal entry point. The common builder checks both ZIP and DMG.
set -euo pipefail
if [[ "$#" -gt 1 || ( "$#" = 1 && "$1" != "--dmg" ) ]]; then
    echo "Usage: bash Scripts/PackageMac.sh [--dmg]" >&2
    exit 2
fi
cd "$(dirname "$0")/.."
version=$(awk '$1 == "MARKETING_VERSION" {print $3}' Config/Versions.xcconfig)
python3 Scripts/CI/release.py build --rehearse --tag "macos-v$version" \
    --output ".builds/mac-rehearsal-$(git rev-parse --short HEAD)-$(uuidgen)"
