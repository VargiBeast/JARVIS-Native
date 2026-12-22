#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(uname -s)" == Darwin ]] || { echo "macOS required" >&2; exit 1; }
sw_vers
sysctl -n machdep.cpu.brand_string hw.memsize
xcodebuild -version
swift --version
swift package describe
bash scripts/test-ambient.sh
swift build -Xswiftc -strict-concurrency=complete
swift test --filter 'emptyModelResponseIsReportedAsFailure|applicationCoreReportsProviderErrorsAndMissingModels'
swift test
swift test -c release
bash scripts/package-mac.sh
