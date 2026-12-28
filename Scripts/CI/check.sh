#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
unset KAZUMI_NETWORK_TESTS KAZUMI_RULES_DIR
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode_27.3.app/Contents/Developer ]]; then
    export DEVELOPER_DIR=/Applications/Xcode_27.3.app/Contents/Developer
fi
xcodebuild -version
xcrun swift --version
xcodebuild -showsdks
xcrun simctl list runtimes
mkdir -p .builds
case "$1" in
    core)
        echo "仅离线测试。联网目录及未提供的外部规则样本单列为跳过。"
        xcrun swift test --package-path Core --scratch-path .builds/core --jobs 2 \
            --xunit-output "$PWD/.builds/core.xml"
        python3 Scripts/CI/core_results.py .builds/core-swift-testing.xml
        ;;
    phone|pad)
        python3 Scripts/PrepareAssets.py
        bash Scripts/CI/mobile.sh "$1"
        ;;
    network)
        echo "仅联网抽检。外部接口的状态不影响离线 PR 结果。"
        KAZUMI_NETWORK_TESTS=1 xcrun swift test --package-path Core --scratch-path .builds/network \
            --jobs 2 --filter 'publicCatalog|publicRuleCatalog|onlineCatalogPagesHaveRealContinuations'
        ;;
    *) echo "未配置的检查目标 $1" >&2; exit 2 ;;
esac
