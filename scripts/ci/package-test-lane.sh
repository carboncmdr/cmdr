#!/usr/bin/env bash
# The swift-package-tests lane of ci-macos.yml as one script, so the same code
# runs on a GitHub runner and as a fleet ci-step (`cmdr-ci run`, hq#794) from a
# fresh checkout of the commit on a mini.
#
# Usage: package-test-lane.sh [run|select|bonsplit|packages|ghostty-sha]
#          [--event[=]NAME] [--full-suite[=]true|false]
#
#   run       (default) select, then set up what the selection needs (Xcode,
#             GhosttyKit.xcframework, Rust) and run the Bonsplit and package
#             tests.
#   select    choose the packages. Under Actions it writes the step outputs
#             (selected_packages, selected_count, bonsplit, needs_ghosttykit,
#             needs_rust, changed_files) to GITHUB_OUTPUT.
#   bonsplit  run the Bonsplit package tests.
#   packages  run the packages listed in the file SELECTED_PACKAGES.
#   prebuild-one PACKAGE LOG
#             build PACKAGE and its tests into LOG; the packages phase runs
#             several of these at once before its serial test pass.
#   ghostty-sha  print the GhosttyKit revision a download would use (empty
#             when a ghostty submodule checkout provides it).
#
# --event and --full-suite default to EVENT_NAME and FULL_SUITE. Run from the
# repository root; every helper path is relative to it.
set -euo pipefail

phase=run
case "${1:-}" in
  run|select|bonsplit|packages|ghostty-sha) phase="$1"; shift ;;
  prebuild-one) phase="$1"; prebuild_package="$2"; prebuild_log="$3"; shift 3 ;;
esac
event="${EVENT_NAME:-}"
full_suite="${FULL_SUITE:-false}"
while [ "$#" -gt 0 ]; do
  case "$1" in
    --event) event="$2"; shift 2 ;;
    --event=*) event="${1#*=}"; shift ;;
    --full-suite) full_suite="$2"; shift 2 ;;
    --full-suite=*) full_suite="${1#*=}"; shift ;;
    *) echo "package-test-lane.sh: unknown argument $1" >&2; exit 2 ;;
  esac
done

lane_script="${BASH_SOURCE[0]}"
work="${RUNNER_TEMP:-}"
if [ -z "$work" ]; then
  work="$(mktemp -d -t package-test-lane.XXXXXX)"
fi

output() {
  if [ -n "${GITHUB_OUTPUT:-}" ]; then
    echo "$1" >> "$GITHUB_OUTPUT"
  fi
}

# A fleet step starts from a worktree without submodules. Bonsplit is a local
# package of several packages and is read by the selector, so it has to be
# there before anything else. A GitHub checkout already has it.
ensure_bonsplit() {
  if [ ! -f vendor/bonsplit/Package.swift ]; then
    git submodule update --init vendor/bonsplit
  fi
}

# The selection needs the commit's first parent. A GitHub checkout fetches
# depth 2; a fleet step's worktree may be shallow, so fetch the parent there.
ensure_parent() {
  if git rev-parse -q --verify 'HEAD^1^{commit}' >/dev/null || [ "${GITHUB_ACTIONS:-}" = true ]; then
    return 0
  fi
  local remote
  remote="$(git remote get-url origin 2>/dev/null || echo https://github.com/manaflow-ai/cmux.git)"
  git fetch --no-tags --no-write-fetch-head --depth=2 "$remote" "$(git rev-parse HEAD)" || true
}

# A same-repository pull request run (the workflow sets CMDR_PACKAGE_REUSE=1)
# keys each selected package's test inputs (scripts/ci/package_input_key.py)
# and, unless it is the full suite, drops the packages whose key passed on an
# earlier run of this branch (scripts/ci/reuse_package_results.py). The select
# step looks once; the run step selects again and drops the same packages.
# record_passed publishes the keys that pass for the next run to reuse.
package_keys="$work/package-input-keys.json"
reused_packages="$work/reused-packages.txt"
reuse_package_results() {
  [ "${CMDR_PACKAGE_REUSE:-0}" = 1 ] && [ -s "$selected" ] || return 0
  if [ ! -f "$package_keys" ] && ! python3 scripts/ci/package_input_key.py --packages-file "$selected" \
      --extra "xcode=${CMDR_CI_XCODE_APP:-}" --extra "macos=$(sw_vers -productVersion 2>/dev/null || true)" \
      --output "$package_keys"; then
    rm -f "$package_keys"
    return 0
  fi
  if [ "${CMDR_PACKAGE_REUSE:-0}" = 1 ] && [ "$full_suite" != "true" ] && [ "$event" = "pull_request" ]; then
    if [ ! -f "$reused_packages" ]; then
      python3 scripts/ci/reuse_package_results.py --repository "${GITHUB_REPOSITORY:-}" \
        --branch "${CMDR_PACKAGE_REUSE_BRANCH:-}" --current-run-id "${GITHUB_RUN_ID:-0}" \
        --selected "$selected" --keys "$package_keys" --reused "$reused_packages" || : > "$reused_packages"
    fi
    grep -vxF -f "$reused_packages" "$selected" > "$selected.remaining" || true
    mv "$selected.remaining" "$selected"
  fi
}

# record_passed PACKAGE...: write the input keys of these packages (each passed
# here or was reused) as passed-packages.json for the workflow to publish.
record_passed() {
  [ -f "$package_keys" ] && [ "$#" -gt 0 ] || return 0
  local directory="$work/passed-packages"
  mkdir -p "$directory"
  python3 - "$package_keys" "$directory/passed-packages.json" "$@" <<'PY'
import json, sys
keys = json.load(open(sys.argv[1], encoding="utf-8"))
passed = {package: keys[package] for package in sys.argv[3:] if package in keys}
json.dump(passed, open(sys.argv[2], "w", encoding="utf-8"), sort_keys=True)
PY
  output "passed_packages=$directory"
}

select_packages() {
  PACKAGES=(
    CMDRAuthCore
    CmdrBrowser
    CmdrCanvasUI
    CmdrCloud
    CmdrCloudMachines
    CmdrCloudTui
    CmdrComputerUse
    CmdrCore
    CmdrRemoteDaemon
    CmdrRemoteWorkspace
    CmdrRemoteSession
    CmdrAgentChat
    CmdrAgentSessionStore
    CmdrAuthRuntime
    CmdrWorkspacePresence
    CmdrIrohTransport
    CmdrIrxTransport
    CmdrHive
    CmdrCommandPalette
    CmdrControlSocket
    CmdrFoundation
    CmdrGit
    CmdrMobileTerminalKit
    CmdrMobileWorkspace
    CmdrNotifications
    CmdrSettings
    CmdrSettingsUI
    CmdrSidebarGit
    CmdrSurfaceCatalogModel
    CmdrSudoBroker
    CmdrSudoBrokerUI
    CmdrTerminal
    CmdrTerminalCore
    CmdrTerminalImport
    CmdrTerminalPrediction
    CmdrUpdater
    CmdrWorkspaces
    CMDRAgentLaunch
    CmdrAgentJournal
    CmdrFilePreviewCore
    CmdrSyntaxHighlighting
    CmdrAppKitSupportUI
    CmdrCanvas
    CmdrCloudBannerCore
    CmdrCloudImagePaste
    CmdrCloudTunnelCore
    CMDRDebugLog
    CmdrExtensionKit
    CmdrFeedback
    CmdrLiveEval
    CmdrPanes
    CmdrPhonePush
    CMDRProjectModel
    CmdrSidebar
    CmdrSidebarInterpreterService
    CmdrSimulator
    CmdrSwiftRender
    CmdrSwiftRenderUI
    CmdrTestSupport
    CmdrUpdaterUI
    CmdrWindowing
  )

  changed="$work/changed-files.txt"
  selected="$work/selected-packages.txt"
  run_bonsplit=false
  if { [ "$event" = "pull_request" ] || [ "$event" = "merge_group" ]; } \
    && git diff --no-renames --name-only HEAD^1 HEAD > "$changed" 2>/dev/null; then
    output "changed_files=$changed"
    # vendor/bonsplit is a submodule, so a revision bump is the bare path.
    if grep -qE '^vendor/bonsplit(/|$)' "$changed" || grep -qxF '.github/workflows/ci.yml' "$changed"; then
      run_bonsplit=true
    fi
    selection_args=(--changed-files "$changed")
    if [ "$full_suite" != "true" ]; then
      # Match the router's candidate filtering even for mixed PRs.
      # A package edit plus a workflow edit must not become a full sweep.
      selection_args+=(--routed-inputs-only)
    fi
    python3 scripts/ci/select_package_tests.py "${selection_args[@]}" "${PACKAGES[@]}" > "$selected"
  else
    if [ "$full_suite" != "true" ]; then
      echo "::error::Diff unavailable for targeted package tests; refusing a full sweep."
      exit 1
    fi
    echo "Diff unavailable; running every package."
    run_bonsplit=true
    printf '%s\n' "${PACKAGES[@]}" > "$selected"
  fi
  reuse_package_results
  if [ "$run_bonsplit" = true ]; then
    output "bonsplit=true"
  fi

  count="$(wc -l < "$selected" | tr -d ' ')"
  output "selected_packages=$selected"
  output "selected_count=$count"

  if grep -qxE 'CmdrTerminal|CmdrTerminalCore|CmdrCloudTui|CmdrCloud' "$selected"; then
    needs_ghosttykit=true
  else
    needs_ghosttykit=false
  fi
  # Every selected package runs even after another one fails, so one
  # broken or hung package cannot hide the results of the packages
  # after it. test_package returns the package's status instead of
  # exiting; the summary at the end fails the lane.
  prebuild_packages
  test_package() {
    local pkg="$1"
    package_args "$pkg" || return 1
    case "$pkg" in
    # CmdrFoundation has several process-tree suites whose child
    # fixtures share global process resources; run each suite in its
    # own Swift Testing process just like the auth/transport suites.
    CmdrAgentChat|CmdrAuthRuntime|CmdrFoundation|CmdrIrohTransport|CmdrIrxTransport)
      ./scripts/ci/run-swift-testing-suites.sh "$pkgdir" || return $?
      ;;
    CmdrTerminal|CmdrTerminalCore|CmdrCloudTui|CmdrCloud)
      run_swift_test
      if [ "$test_status" -ne 0 ]; then
        if [ "$test_status" -eq 1 ] \
          && grep -Eq 'error:.*unexpected binary' "$log" \
          && python3 scripts/ci/require_swift_test_execution.py --log "$log" \
          && ! grep -Eq 'with [1-9][0-9]* failures?' "$log" \
          && ! grep -Fq 'Exited with unexpected signal code' "$log" \
          && ! has_other_error; then
          echo "Tolerated cosmetic GhosttyKit binaryTarget diagnostic; all tests passed."
        else
          return "$test_status"
        fi
      else
        python3 scripts/ci/require_swift_test_execution.py --log "$log" || return $?
      fi
      ;;
    *)
      # Blacksmith macOS runners intermittently abort a package's
      # test runner at startup (signal 5/6 immediately after "Build
      # complete!", zero test output). That is a runner flake, not a
      # test failure: retry exactly once, and only when no test
      # output was emitted.
      run_swift_test
      if [ "$test_status" -ne 0 ] \
        && grep -Fq 'Build complete!' "$log" \
        && grep -Eq 'Exited with unexpected signal code [56]([^0-9]|$)' "$log" \
        && ! grep -Eq '^(Test Suite|Test Case|◇ |↳ |✔ |✘ )' "$log"; then
        echo "Test runner crashed at startup (runner flake); retrying $pkg once."
        run_swift_test
      fi
      if [ "$test_status" -ne 0 ]; then
        return "$test_status"
      fi
      python3 scripts/ci/require_swift_test_execution.py --log "$log" || return $?
      ;;
    esac
  }

  summary=()
  passed=()
  if [ -f "$reused_packages" ]; then
    while IFS= read -r pkg; do
      [ -n "$pkg" ] && passed+=("$pkg")
    done < "$reused_packages"
  fi
  failed=0
  first_failure_status=0
  while IFS= read -r pkg; do
    [ -n "$pkg" ] || continue
    echo "::group::swift test $pkg"
    started=$SECONDS
    package_status=0
    test_package "$pkg" < /dev/null || package_status=$?
    echo "::endgroup::"
    seconds=$((SECONDS - started))
    if [ "$package_status" -eq 0 ]; then
      result=passed
      passed+=("$pkg")
    else
      failed=$((failed + 1))
      [ "$first_failure_status" -ne 0 ] || first_failure_status="$package_status"
      if [ "$package_status" -eq 124 ]; then
        # The watchdog already annotated the stall with the tests it
        # stopped; one annotation per package is enough.
        result=stalled
      else
        result="failed (exit $package_status)"
        echo "::error title=Swift package tests failed::$pkg failed with exit status $package_status after ${seconds}s"
      fi
    fi
    summary+=("$(printf '%-34s %-18s %6ss' "$pkg" "$result" "$seconds")")
  done < "$selected"

  table="$(
    printf '%-34s %-18s %7s\n' package result time
    printf '%s\n' ${summary[@]+"${summary[@]}"}
  )"
  printf 'Swift package test results:\n%s\n' "$table"
  record_passed ${passed[@]+"${passed[@]}"}
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    printf '### Swift package tests\n\n```\n%s\n```\n' "$table" >> "$GITHUB_STEP_SUMMARY"
  fi
  if [ "$failed" -ne 0 ]; then
    echo "$failed of ${#summary[@]} Swift packages failed."
    exit "$first_failure_status"
  fi
}

case "$phase" in
  prebuild-one)
    prebuild_one "$prebuild_package" "$prebuild_log"
    ;;
  ghostty-sha)
    resolve_ghostty_sha
    echo "${GHOSTTY_SHA:-}"
    ;;
  select)
    ensure_bonsplit
    ensure_parent
    select_packages
    ;;
  bonsplit)
    run_bonsplit_tests
    ;;
  packages)
    run_package_tests
    ;;
  run)
    ensure_bonsplit
    ensure_parent
    # Under Actions the select step already wrote the outputs; this run only
    # needs the files.
    GITHUB_OUTPUT="" select_packages
    select_xcode
    interface_fingerprint
    if [ "$needs_ghosttykit" = true ]; then
      ensure_ghosttykit
    fi
    if [ "$needs_rust" = true ]; then
      install_rust
    fi
    if [ "$run_bonsplit" = true ]; then
      run_bonsplit_tests
    fi
    SELECTED_PACKAGES="$selected" SELECTED_COUNT="$count" run_package_tests
    ;;
esac
