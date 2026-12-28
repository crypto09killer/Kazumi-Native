#!/bin/bash
# Run without private data, a developer team, a remote server or user media.
set -euo pipefail
cd "$(dirname "$0")/../.."
family="$1"
work="$PWD/.builds/ci-$family"
mkdir -p "$work"
temporary=""
cleanup() {
    if [[ -n "$temporary" ]]; then
        xcrun simctl shutdown "$temporary" >/dev/null 2>&1 || true
        xcrun simctl delete "$temporary"
    fi
}
trap cleanup EXIT
if [[ "${GITHUB_ACTIONS:-}" == true && "${RUNNER_ENVIRONMENT:-}" == github-hosted ]]; then
    device=$(python3 Scripts/CI/simulator.py "$family")
else
    temporary=$(python3 Scripts/CI/simulator.py "$family" --temporary)
    device="$temporary"
fi
xcrun simctl bootstatus "$device" -b
python3 Scripts/CI/results.py "$family" "platform=iOS Simulator,id=$device" "$work"
