#!/bin/bash
# Production Max services against a loopback-only Chat Completions fixture.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/cra-max-remote.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
source scripts/harness-cracore.sh
xcrun swiftc -swift-version 5 -emit-module -emit-object -parse-as-library -module-name CraEngine \
  Tests/LinkSummarySupport/CraEngine.swift -emit-module-path "$TEST_DIR/CraEngine.swiftmodule" -o "$TEST_DIR/CraEngine.o"
S=Sources/Cra/Services
xcrun swiftc -swift-version 5 -parse-as-library ${CRA_TEST_SWIFTC_FLAGS:-} "${CRACORE[@]}" -I "$TEST_DIR" \
  "$TEST_DIR/CraEngine.o" Sources/Cra/Perf/Perf.swift Sources/Cra/App/EngineFramework.swift \
  "$S"/Import/*.swift "$S"/{SidebarStore,SidebarIntegrity,Persistence,FaviconCache,SafeStorage,CraLog,Scheduler}.swift \
  "$S"/{TidyTabsService,TidyTabsModel,TidyGroupNamesService,TidyTitlesService,TidyTitlesModel,ResponsiveTitles}.swift \
  "$S"/{LinkSummaryFetch,LinkSummaryImageFetch,LinkSummaryService,LanguageModelFailure}.swift \
  "$S"/{AskOnPageService,AskOnPagePageSource,MaxRemotePreferences}.swift Sources/Cra/UI/Sidebar/List/TidyTitleLayout.swift \
  Tests/Support/{ManualScheduler,LegacyLiveFolderResults,TidyTitlesServiceSupport}.swift \
  Tests/AskOnPageSupport/BrowserServices.swift Tests/MaxRemoteHarness.swift -o "$TEST_DIR/max-remote"
[ -z "${CRA_TEST_KEEP:-}" ] || cp "$TEST_DIR/max-remote" "$CRA_TEST_KEEP/"
export CRA_DATA_DIR="$TEST_DIR/profile" CRA_ARC_DIR="$TEST_DIR/no-arc" CRA_TIDY_FAKE_MODEL=not-offered
python3 -I Tests/MaxRemoteServer.py "$TEST_DIR/max-remote"
