#!/bin/bash
# Production Instant Links and download renaming with an isolated profile, files and HTTP fixture.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/cra-max-actions.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
source scripts/harness-cracore.sh
xcrun swiftc -swift-version 5 -parse-as-library -whole-module-optimization -emit-module -emit-object -module-name CraEngine \
  Tests/Support/TidyDownloadsEngine.swift Tests/MaxRemoteActionsBrowser.swift \
  -emit-module-path "$TEST_DIR/CraEngine.swiftmodule" -o "$TEST_DIR/CraEngine.o"
S=Sources/Cra/Services
xcrun swiftc -swift-version 5 -parse-as-library ${CRA_TEST_SWIFTC_FLAGS:-} "${CRACORE[@]}" -I "$TEST_DIR" \
  "$TEST_DIR/CraEngine.o" Sources/Cra/Perf/Perf.swift Sources/Cra/App/EngineFramework.swift \
  "$S"/Import/*.swift "$S"/{SidebarStore,SidebarIntegrity,Persistence,FaviconCache,SafeStorage,CraLog,Scheduler}.swift \
  "$S"/{TidyTabsService,TidyTabsModel,TidyGroupNamesService,LanguageModelFailure}.swift \
  "$S"/{TidyDownloadsService,TidyDownloadFiles,DownloadHistory,DownloadDestinations,InstantLinksService}.swift \
  Tests/Support/{ManualScheduler,LegacyLiveFolderResults,TidyDownloadsHistory}.swift \
  Tests/MaxRemoteActionsHarness.swift -o "$TEST_DIR/max-remote-actions"
export CRA_DATA_DIR="$TEST_DIR/profile" CRA_ARC_DIR="$TEST_DIR/no-arc" CRA_TIDY_FAKE_MODEL=not-offered
unset CRA_INSTANT_LINKS_SEARCH
python3 -I Tests/MaxRemoteActionsServer.py "$TEST_DIR/max-remote-actions"
