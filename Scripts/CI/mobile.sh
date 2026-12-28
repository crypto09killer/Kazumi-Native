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
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    device=$(python3 Scripts/CI/simulator.py "$family")
else
    temporary=$(python3 Scripts/CI/simulator.py "$family" --temporary)
    device="$temporary"
fi
xcrun simctl bootstatus "$device" -b
result="$work/$(uuidgen).xcresult"
xcodebuild -project Kazumi.xcodeproj -scheme Kazumi -configuration Debug \
    -destination "platform=iOS Simulator,id=$device" -derivedDataPath "$work/DerivedData" \
    -disableAutomaticPackageResolution -jobs 2 -parallel-testing-enabled NO \
    -resultBundlePath "$result" \
    -only-testing:KazumiTests/CatalogPagerTests \
    -only-testing:KazumiTests/StorageTests \
    -only-testing:KazumiTests/AutomaticPlaybackTests/testOnlyTheCurrentEpisodeCanInheritWorkAndStoppingCancelsIt \
    -only-testing:KazumiTests/MediaSelectionTests/testStaleStandbyRetriesItsExactRoadOnceAheadOfUnprovenSites \
    -only-testing:KazumiTests/MediaSelectionTests/testClosingDuringPreviewDiscardsLateResults \
    -only-testing:KazumiUITests/KazumiUITests/testLocalLibrarySearch \
    -only-testing:KazumiUITests/KazumiUITests/testSearchAndRestartAnEpisode \
    -only-testing:KazumiUITests/KazumiUITests/testShortcutColdLaunchAndResume \
    test
python3 Scripts/CI/results.py "$result"
