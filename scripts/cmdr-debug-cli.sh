#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${CMDR_TAG:-}" ]]; then
  cat >&2 <<'EOF'
CMDR_TAG is required.

Usage:
  CMDR_TAG=<tag> scripts/cmdr-debug-cli.sh <cmdr-command> [args...]

Example:
  CMDR_TAG=codext scripts/cmdr-debug-cli.sh list-workspaces
EOF
  exit 2
fi

if [[ ! "$CMDR_TAG" =~ ^[A-Za-z0-9._-]+$ ]]; then
  echo "Invalid CMDR_TAG: $CMDR_TAG" >&2
  exit 2
fi

if [[ $# -eq 0 ]]; then
  echo "Usage: CMDR_TAG=$CMDR_TAG scripts/cmdr-debug-cli.sh <cmdr-command> [args...]" >&2
  exit 2
fi

sanitize_bundle() {
  local raw="$1"
  local cleaned
  cleaned="$(printf '%s' "$raw" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/./g; s/^\.+//; s/\.+$//; s/\.+/./g')"
  if [[ -z "$cleaned" ]]; then
    cleaned="agent"
  fi
  printf '%s\n' "$cleaned"
}

sanitize_path() {
  local raw="$1"
  local cleaned
  cleaned="$(printf '%s' "$raw" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//; s/-+/-/g')"
  if [[ -z "$cleaned" ]]; then
    cleaned="agent"
  fi
  printf '%s\n' "$cleaned"
}

tag_slug="$(sanitize_path "$CMDR_TAG")"
tag_bundle_id="$(sanitize_bundle "$CMDR_TAG")"

socket_path="/tmp/cmdr-debug-${tag_slug}.sock"
if [[ ! -S "$socket_path" ]]; then
  cat >&2 <<EOF
Tagged cmdr socket not found:
  $socket_path

Launch the tagged app first:
  ./scripts/reload.sh --tag $CMDR_TAG --launch
EOF
  exit 1
fi

# Same default as reload.sh: a checkout that exports CMDR_DERIVED_DATA builds every tag there.
derived_data="${CMDR_DERIVED_DATA:-${HOME}/Library/Developer/Xcode/DerivedData/cmdr-${tag_slug}}"
if [[ "$derived_data" != /* ]]; then
  echo "error: CMDR_DERIVED_DATA must be an absolute path, got '$derived_data'" >&2
  exit 1
fi
cli_path="${derived_data}/Build/Products/Debug/cmdr DEV ${tag_slug}.app/Contents/Resources/bin/cmdr"
# reload.sh --release builds the same tagged app under Build/Products/Release.
release_cli_path="${derived_data}/Build/Products/Release/cmdr DEV ${tag_slug}.app/Contents/Resources/bin/cmdr"
if [[ ! -x "$cli_path" && -x "$release_cli_path" ]]; then
  cli_path="$release_cli_path"
fi
# A fleet build restored with `cmdr-ci publish-hq` lives in the HQ Tag Opener cache.
cached_cli_path="${HOME}/Library/Application Support/cmdr/tag-app-cache/cmdr-${tag_slug}/cmdr DEV ${tag_slug}.app/Contents/Resources/bin/cmdr"
if [[ ! -x "$cli_path" && -x "$cached_cli_path" ]]; then
  cli_path="$cached_cli_path"
fi
if [[ ! -x "$cli_path" ]]; then
  cat >&2 <<EOF
Tagged cmdr CLI not found:
  $cli_path
  $cached_cli_path

Build the tagged app first:
  ./scripts/reload.sh --tag $CMDR_TAG
EOF
  exit 1
fi

unset CMDR_SOCKET
unset CMDR_SOCKET_PASSWORD
unset CMDR_WORKSPACE_ID
unset CMDR_SURFACE_ID
unset CMDR_TAB_ID
unset CMDR_PANEL_ID
unset CMDRD_UNIX_PATH
unset CMDR_DEBUG_LOG
export CMDR_SOCKET_PATH="$socket_path"
export CMDR_TAG="$tag_slug"
export CMDR_BUNDLE_ID="com.cmdrterm.app.debug.${tag_bundle_id}"
export CMDR_BUNDLED_CLI_PATH="$cli_path"
exec "$cli_path" "$@"
