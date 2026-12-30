#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RELOAD_ORIGINAL_ARGS=("$@")
# shellcheck source=scripts/lib/mobile-attach.sh
source "$SCRIPT_DIR/lib/mobile-attach.sh"
# shellcheck source=scripts/lib/dev-secrets.sh
source "$SCRIPT_DIR/lib/dev-secrets.sh"

APP_NAME="cmdr DEV"
BUNDLE_ID="com.cmdrterm.app.debug"
BASE_APP_NAME="cmdr DEV"
# The configuration xcodebuild builds and the app it produces (Release: cmdr.app).
BUILD_CONFIGURATION="Debug"
PRODUCT_APP_NAME="$BASE_APP_NAME"
DERIVED_DATA=""
NAME_SET=0
BUNDLE_SET=0
DERIVED_SET=0
TAG=""
LAUNCH=0
BUILD_ONLY=0
CMDR_DEBUG_LOG=""
CMDR_DEV_PORT=""
CMDR_DEV_PORT_END=""
CMDR_DEV_PORT_RANGE=""
CMDR_DEV_ORIGIN=""
CMDR_DEV_API_BASE_URL_VALUE=""
CMDR_IROH_BROKER_BASE_URL_VALUE=""
CMDR_IROH_V2_ENVIRONMENT_VALUE=""
CMDR_IROH_V2_BASE_URL_VALUE=""
CMDR_IROH_V2_FORCE_RELAY_VALUE="0"
CMDR_AUTH_WWW_ORIGIN_VALUE=""
CMDR_WWW_ORIGIN_VALUE=""
PROD_AUTH=0
AUTH_CREDENTIALS_FILE=""
AUTH_PROFILE=""
AUTH_EXPECTED_ACCOUNT=""
CMDR_TUI_CLIENT_MANIFEST_URL_VALUE=""
CLI_PATH=""
NO_GLOBAL_CLI_LINKS="${CMDR_RELOAD_NO_GLOBAL_CLI_LINKS:-0}"
# Matches CmdrStateDirectory (non-TCC ~/.local/state/cmdr) where the app/CLI now
# read the last-socket-path markers (https://github.com/manaflow-ai/cmux/issues/5146).
# Resolve the real account home via getpwuid (the same syscall
# homeDirectoryForCurrentUser uses) rather than $HOME, which a shell can override.
# perl ships with macOS and returns the full home path even when it contains spaces;
# `dscl ... | awk` mis-parses such paths because dscl wraps a value with spaces onto
# a second line. `|| true` keeps the lookup from aborting the script under
# `set -euo pipefail`; an empty result falls back to $HOME.
_cmdr_account_home="$(perl -e 'print((getpwuid($<))[7])' 2>/dev/null || true)"
LAST_SOCKET_PATH_DIR="${_cmdr_account_home:-$HOME}/.local/state/cmdr"
LEGACY_SOCKET_PATH_DIR="${_cmdr_account_home:-$HOME}/Library/Application Support/cmdr"
SWIFT_FRONTEND_WORKAROUND=0
XCODEBUILD_STARTED=0
XCODEBUILD_OUTPUT_VALID=0
XCODEBUILD_CLEANED_OUTPUTS=0
CAN_PUBLISH_RELOAD_STATE=1
RELOAD_PUBLICATION_SKIP_REASON=""

reload_socket_is_live() {
  local socket_path="$1"
  [[ -S "$socket_path" ]] || return 1
  if command -v perl >/dev/null 2>&1; then
    # A listener with a saturated Unix-socket backlog can leave a blocking
    # connect() parked forever. Make the probe non-blocking and give the
    # kernel at most two seconds to complete it. A timeout (or an
    # indeterminate probe error) is treated as live so stale cleanup never
    # races a listener that is merely unable to accept right now.
    perl -MFcntl=:DEFAULT -MSocket -MIO::Select -MErrno=EAGAIN,EWOULDBLOCK,EINPROGRESS,EALREADY,EISCONN,ECONNREFUSED,ENOENT -e '
      my $path = shift;
      exit 1 unless -S $path;
      socket(my $socket, PF_UNIX, SOCK_STREAM, 0) or exit 0;
      my $flags = fcntl($socket, F_GETFL, 0);
      defined($flags) && fcntl($socket, F_SETFL, $flags | O_NONBLOCK) or exit 0;
      if (connect($socket, sockaddr_un($path))) {
        close($socket);
        exit 0;
      }
      my $connect_error = 0 + $!;
      unless ($connect_error == EINPROGRESS || $connect_error == EALREADY
          || $connect_error == EAGAIN || $connect_error == EWOULDBLOCK) {
        close($socket);
        exit(($connect_error == ECONNREFUSED || $connect_error == ENOENT) ? 1 : 0);
      }
      my $selector = IO::Select->new($socket);
      my @ready = $selector->can_write(2);
      unless (@ready) {
        close($socket);
        exit 0;
      }
      my $error_bytes = getsockopt($socket, SOL_SOCKET, SO_ERROR);
      unless (defined($error_bytes)) {
        close($socket);
        exit 0;
      }
      my $socket_error = unpack("i", $error_bytes);
      close($socket);
      exit 0 if $socket_error == 0 || $socket_error == EISCONN;
      exit 1 if $socket_error == ECONNREFUSED || $socket_error == ENOENT;
      exit 0;
    ' "$socket_path" >/dev/null 2>&1
    return $?
  fi
  if command -v nc >/dev/null 2>&1 && nc -z -U -w 2 "$socket_path" </dev/null >/dev/null 2>&1; then
    return 0
  fi
  return 1
}

reload_cleanup_tag_state_with_lock() {
  local socket_path="$1"
  local slug="$2"
  local marker_path="$3"
  local legacy_marker_path="$4"
  local tmp_marker="$5"
  local pointer_path="$6"
  local publish_socket_path="${7:-}"
  local publish_cli_path="${8:-}"
  local lock_path="${socket_path}.lock"
  perl -MFcntl=:DEFAULT -MFcntl=:flock -MSocket -MIO::Select -MFile::Basename=dirname -MFile::Temp=tempfile -MErrno=EEXIST,ECONNREFUSED,ENOENT,EAGAIN,EWOULDBLOCK,EINPROGRESS,EALREADY,EISCONN -e '
    my ($socket_path, $lock_path, $slug, @discovery_paths) = @ARGV;
    my ($publish_socket_path, $publish_cli_path) = ("", "");
    if (@discovery_paths >= 6) {
      $publish_cli_path = pop @discovery_paths;
      $publish_socket_path = pop @discovery_paths;
    }
    my $pointer_path = pop @discovery_paths;
    my $pointer_lock_path = "${pointer_path}.lock";
    my $created_lock = 0;
    my $fh;

    sub current_path_matches_handle {
      my ($path, $before) = @_;
      my @after = lstat($path);
      return @after && $before->[0] == $after[0] && $before->[1] == $after[1];
    }

    sub unlink_created_lock {
      my ($path, $handle_stat, $created) = @_;
      unlink($path) if $created && current_path_matches_handle($path, $handle_stat);
    }

    sub read_owned_discovery_file {
      my ($path) = @_;
      sysopen(my $read_fh, $path, O_RDONLY | O_NOFOLLOW) or return;
      my @identity = stat($read_fh);
      unless (@identity && (($identity[2] & 0170000) == 0100000)
          && $identity[4] == $< && $identity[3] == 1
          && $identity[7] >= 0 && $identity[7] <= 4096) {
        close($read_fh);
        return;
      }
      my $value = "";
      my $count = sysread($read_fh, $value, 4097);
      close($read_fh);
      return unless defined($count) && $count <= 4096;
      $value =~ s/^\s+|\s+$//g;
      return (\@identity, $value);
    }

    sub clear_matching_discovery_file {
      my ($path, $expected, $is_suffix) = @_;
      my ($before, $value) = read_owned_discovery_file($path);
      return 1 unless $before;
      my $matches = $is_suffix
        ? length($value) >= length($expected) && substr($value, -length($expected)) eq $expected
        : $value eq $expected;
      return 1 unless $matches;

      my ($after, $current) = read_owned_discovery_file($path);
      return 0 unless $after && $before->[0] == $after->[0] && $before->[1] == $after->[1];
      my $still_matches = $is_suffix
        ? length($current) >= length($expected) && substr($current, -length($expected)) eq $expected
        : $current eq $expected;
      return 0 unless $still_matches;
      return unlink($path) || $! == ENOENT;
    }

    sub socket_is_live_or_unknown {
      my ($path) = @_;
      return 0 unless -S $path;
      socket(my $probe, PF_UNIX, SOCK_STREAM, 0) or return 1;
      my $flags = fcntl($probe, F_GETFL, 0);
      return 1 unless defined($flags) && fcntl($probe, F_SETFL, $flags | O_NONBLOCK);
      if (connect($probe, sockaddr_un($path))) {
        close($probe);
        return 1;
      }
      my $connect_error = 0 + $!;
      unless ($connect_error == EINPROGRESS || $connect_error == EALREADY
          || $connect_error == EAGAIN || $connect_error == EWOULDBLOCK) {
        close($probe);
        return ($connect_error == ECONNREFUSED || $connect_error == ENOENT) ? 0 : 1;
      }
      my $selector = IO::Select->new($probe);
      my @ready = $selector->can_write(2);
      unless (@ready) {
        close($probe);
        return 1;
      }
      my $error_bytes = getsockopt($probe, SOL_SOCKET, SO_ERROR);
      unless (defined($error_bytes)) {
        close($probe);
        return 1;
      }
      my $socket_error = unpack("i", $error_bytes);
      close($probe);
      return 1 if $socket_error == 0 || $socket_error == EISCONN;
      return 0 if $socket_error == ECONNREFUSED || $socket_error == ENOENT;
      return 1;
    }

    sub write_discovery_file {
      my ($path, $value) = @_;
      return 0 unless defined($value) && length($value) <= 4095 && $value !~ /[\r\n\0]/;
      my $directory = dirname($path);
      return 0 unless -d $directory;
      my @target = lstat($path);
      if (@target) {
        return 0 unless (($target[2] & 0170000) == 0100000)
            && $target[4] == $< && $target[3] == 1;
      } elsif ($! != ENOENT) {
        return 0;
      }
      my ($temporary_fh, $temporary_path) = eval {
        tempfile(".cmdr-discovery.XXXXXX", DIR => $directory, UNLINK => 0)
      };
      return 0 unless $temporary_fh && $temporary_path;
      my $ok = print {$temporary_fh} $value, "\n";
      $ok = 0 unless close($temporary_fh);
      unless ($ok && rename($temporary_path, $path)) {
        unlink($temporary_path);
        return 0;
      }
      return 1;
    }

    sub acquire_owned_file_lock {
      my ($path) = @_;
      my $lock_fh;
      for (1 .. 3) {
        if (sysopen($lock_fh, $path, O_CREAT | O_EXCL | O_RDWR | O_NOFOLLOW, 0600)) {
          last;
        }
        return unless $! == EEXIST;
        if (sysopen($lock_fh, $path, O_RDWR | O_NOFOLLOW)) {
          last;
        }
        return unless $! == ENOENT;
      }
      return unless $lock_fh;

      my @handle_identity = stat($lock_fh);
      unless (@handle_identity && (($handle_identity[2] & 0170000) == 0100000)
          && $handle_identity[4] == $< && $handle_identity[3] == 1) {
        close($lock_fh);
        return;
      }
      my $locked = eval {
        local $SIG{ALRM} = sub { die "pointer lock timeout\n" };
        alarm 10;
        my $result = flock($lock_fh, LOCK_EX);
        alarm 0;
        $result;
      };
      alarm 0;
      unless ($locked) {
        close($lock_fh);
        return;
      }

      my @path_identity = lstat($path);
      unless (@path_identity && $path_identity[0] == $handle_identity[0]
          && $path_identity[1] == $handle_identity[1]) {
        flock($lock_fh, LOCK_UN);
        close($lock_fh);
        return;
      }
      return $lock_fh;
    }

    # Claim the lock inode before unlinking anything. If a replacement listener
    # follows the same protocol, either it owns this lock or we do; there is no
    # unlocked unlink window between the liveness check and cleanup.
    if (sysopen($fh, $lock_path, O_CREAT | O_EXCL | O_RDWR | O_NOFOLLOW, 0600)) {
      $created_lock = 1;
    } elsif ($! == EEXIST && sysopen($fh, $lock_path, O_RDWR | O_NOFOLLOW)) {
      $created_lock = 0;
    } else {
      exit 1;
    }

    my @lock_stat = stat($fh);
    unless (@lock_stat && (($lock_stat[2] & 0170000) == 0100000)
        && $lock_stat[4] == $< && $lock_stat[3] == 1
        && flock($fh, LOCK_EX | LOCK_NB)) {
      close($fh);
      unlink($lock_path) if $created_lock;
      exit 1;
    }

    # The non-blocking probe has a bounded poll deadline. A timeout or any
    # indeterminate result protects the path; only ECONNREFUSED/ENOENT prove
    # that the listener is stale. Age and inode timestamps are never consulted.
    if (socket_is_live_or_unknown($socket_path)) {
      unlink_created_lock($lock_path, \@lock_stat, $created_lock);
      flock($fh, LOCK_UN);
      close($fh);
      exit 1;
    }

    # Remove only a current-user socket inode. A regular file, symlink, or
    # foreign-owned node is protected even when no listener answers.
    my @socket_stat = lstat($socket_path);
    if (@socket_stat) {
      unless (($socket_stat[2] & 0170000) == 0140000 && $socket_stat[4] == $<
          && $socket_stat[3] == 1) {
        unlink_created_lock($lock_path, \@lock_stat, $created_lock);
        flock($fh, LOCK_UN);
        close($fh);
        exit 1;
      }
      my @current_socket_stat = lstat($socket_path);
      if (@current_socket_stat && $current_socket_stat[0] == $socket_stat[0]
          && $current_socket_stat[1] == $socket_stat[1]) {
        unlink($socket_path) or do {
          flock($fh, LOCK_UN);
          close($fh);
          exit 1;
        };
      }
    }

    # Marker cleanup and (for a successful tagged reload) marker publication
    # stay inside the same lock ownership window. A replacement listener cannot
    # publish new state until every conditional removal and write has finished.
    if (length($publish_socket_path)) {
      unless (write_discovery_file($discovery_paths[0], $publish_socket_path)
          && write_discovery_file($discovery_paths[2], $publish_socket_path)
          && clear_matching_discovery_file($discovery_paths[1], $socket_path, 0)) {
        flock($fh, LOCK_UN);
        close($fh);
        exit 1;
      }
    } else {
      for my $marker (@discovery_paths) {
        unless (clear_matching_discovery_file($marker, $socket_path, 0)) {
          flock($fh, LOCK_UN);
          close($fh);
          exit 1;
        }
      }
    }
    # The pointer is global across tags, so its own persistent lock must cover
    # the final ownership check and unlink. A per-tag socket lock alone cannot
    # exclude another tag publishing a replacement pointer.
    my $pointer_lock_fh = acquire_owned_file_lock($pointer_lock_path);
    unless ($pointer_lock_fh) {
      flock($fh, LOCK_UN);
      close($fh);
      exit 1;
    }
    my $cli_suffix = "/cmdr DEV ${slug}.app/Contents/Resources/bin/cmdr";
    my $pointer_ok = length($publish_cli_path)
      ? write_discovery_file($pointer_path, $publish_cli_path)
      : clear_matching_discovery_file($pointer_path, $cli_suffix, 1);
    unless ($pointer_ok) {
      flock($pointer_lock_fh, LOCK_UN);
      close($pointer_lock_fh);
      flock($fh, LOCK_UN);
      close($fh);
      exit 1;
    }
    flock($pointer_lock_fh, LOCK_UN);
    close($pointer_lock_fh);

    # Do not unlink a lock pathname that was replaced while we held the old
    # inode. This also handles a listener that intentionally recreated its lock.
    my @current_lock_stat = lstat($lock_path);
    if (@current_lock_stat && $current_lock_stat[0] == $lock_stat[0]
        && $current_lock_stat[1] == $lock_stat[1]) {
      unlink($lock_path) or do {
        flock($fh, LOCK_UN);
        close($fh);
        exit 1;
      };
    }
    flock($fh, LOCK_UN);
    close($fh);
    exit 0;
  ' "$socket_path" "$lock_path" "$slug" "$marker_path" "$legacy_marker_path" "$tmp_marker" "$pointer_path" "$publish_socket_path" "$publish_cli_path" >/dev/null 2>&1
}

derive_socket_marker_names() {
  local bundle_id="${1:-}"
  local tag_slug="${2:-}"
  local variant_slug=""

  # Keep this table in lockstep with SocketPathMarkerFiles.variant. In
  # particular, an identifier that is not one of the known cmdr flavors is
  # stable (rather than an implicitly-tagged dev build), and an empty suffix
  # uses the unscoped nightly/rc/staging/dev marker name.
  bundle_id="$(printf '%s' "$bundle_id" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')"
  CMDR_RELOAD_MARKER_NAME="last-socket-path"
  CMDR_RELOAD_TMP_MARKER="/tmp/cmdr-last-socket-path"
  case "$bundle_id" in
    com.cmdrterm.app.nightly)
      CMDR_RELOAD_MARKER_NAME="nightly-last-socket-path"
      CMDR_RELOAD_TMP_MARKER="/tmp/cmdr-nightly-last-socket-path"
      ;;
    com.cmdrterm.app.nightly.*)
      variant_slug="$(sanitize_path "${bundle_id#com.cmdrterm.app.nightly.}")"
      if [[ -n "$variant_slug" ]]; then
        CMDR_RELOAD_MARKER_NAME="nightly-${variant_slug}-last-socket-path"
        CMDR_RELOAD_TMP_MARKER="/tmp/cmdr-nightly-${variant_slug}-last-socket-path"
      else
        CMDR_RELOAD_MARKER_NAME="nightly-last-socket-path"
        CMDR_RELOAD_TMP_MARKER="/tmp/cmdr-nightly-last-socket-path"
      fi
      ;;
    com.cmdrterm.app.rc)
      CMDR_RELOAD_MARKER_NAME="rc-last-socket-path"
      CMDR_RELOAD_TMP_MARKER="/tmp/cmdr-rc-last-socket-path"
      ;;
    com.cmdrterm.app.rc.*)
      variant_slug="$(sanitize_path "${bundle_id#com.cmdrterm.app.rc.}")"
      if [[ -n "$variant_slug" ]]; then
        CMDR_RELOAD_MARKER_NAME="rc-${variant_slug}-last-socket-path"
        CMDR_RELOAD_TMP_MARKER="/tmp/cmdr-rc-${variant_slug}-last-socket-path"
      else
        CMDR_RELOAD_MARKER_NAME="rc-last-socket-path"
        CMDR_RELOAD_TMP_MARKER="/tmp/cmdr-rc-last-socket-path"
      fi
      ;;
    com.cmdrterm.app.staging)
      CMDR_RELOAD_MARKER_NAME="staging-last-socket-path"
      CMDR_RELOAD_TMP_MARKER="/tmp/cmdr-staging-last-socket-path"
      ;;
    com.cmdrterm.app.staging.*)
      variant_slug="$(sanitize_path "${bundle_id#com.cmdrterm.app.staging.}")"
      if [[ -n "$variant_slug" ]]; then
        CMDR_RELOAD_MARKER_NAME="staging-${variant_slug}-last-socket-path"
        CMDR_RELOAD_TMP_MARKER="/tmp/cmdr-staging-${variant_slug}-last-socket-path"
      else
        CMDR_RELOAD_MARKER_NAME="staging-last-socket-path"
        CMDR_RELOAD_TMP_MARKER="/tmp/cmdr-staging-last-socket-path"
      fi
      ;;
    com.cmdrterm.app.debug)
      variant_slug="$(sanitize_path "$tag_slug")"
      if [[ -n "$variant_slug" ]]; then
        CMDR_RELOAD_MARKER_NAME="dev-${variant_slug}-last-socket-path"
        CMDR_RELOAD_TMP_MARKER="/tmp/cmdr-dev-${variant_slug}-last-socket-path"
      else
        CMDR_RELOAD_MARKER_NAME="dev-last-socket-path"
        CMDR_RELOAD_TMP_MARKER="/tmp/cmdr-dev-last-socket-path"
      fi
      ;;
    com.cmdrterm.app.debug.*)
      variant_slug="$(sanitize_path "${bundle_id#com.cmdrterm.app.debug.}")"
      if [[ -n "$variant_slug" ]]; then
        CMDR_RELOAD_MARKER_NAME="dev-${variant_slug}-last-socket-path"
        CMDR_RELOAD_TMP_MARKER="/tmp/cmdr-dev-${variant_slug}-last-socket-path"
      else
        CMDR_RELOAD_MARKER_NAME="dev-last-socket-path"
        CMDR_RELOAD_TMP_MARKER="/tmp/cmdr-dev-last-socket-path"
      fi
      ;;
  esac
}

cleanup_stale_tag_state() {
  local slug="$1"
  local socket_path="${2:-/tmp/cmdr-debug-${slug}.sock}"
  local publish_socket_path="${3:-}"
  local publish_cli_path="${4:-}"
  derive_socket_marker_names "${BUNDLE_ID:-}" "$slug"
  local marker_name="$CMDR_RELOAD_MARKER_NAME"
  local tmp_marker="$CMDR_RELOAD_TMP_MARKER"
  local marker_path="${LAST_SOCKET_PATH_DIR}/${marker_name}"
  local legacy_marker_path="${LEGACY_SOCKET_PATH_DIR}/${marker_name}"

  # The Perl transaction performs the liveness probe after acquiring the tag
  # lock, so validation, stale-node removal, and publication share one owner.
  local pointer_path="/tmp/cmdr-last-cli-path"
  if [[ -n "$publish_socket_path" ]]; then
    mkdir -p "$LAST_SOCKET_PATH_DIR" || return 1
  fi
  reload_cleanup_tag_state_with_lock \
    "$socket_path" \
    "$slug" \
    "$marker_path" \
    "$legacy_marker_path" \
    "$tmp_marker" \
    "$pointer_path" \
    "$publish_socket_path" \
    "$publish_cli_path"
}

cleanup_stale_cli_pointer_target() {
  local pointer_path="/tmp/cmdr-last-cli-path"
  [[ -f "$pointer_path" && ! -L "$pointer_path" ]] || return 0
  local cli_path=""
  cli_path="$(LC_ALL=C /usr/bin/head -c 4097 "$pointer_path" 2>/dev/null | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' || true)"
  (( ${#cli_path} <= 4096 )) || return 0
  [[ -n "$cli_path" ]] || return 0
  local bundle_path=""
  case "$cli_path" in
    */Contents/Resources/bin/cmdr)
      bundle_path="${cli_path%/Contents/Resources/bin/cmdr}"
      ;;
    *)
      return 0
      ;;
  esac
  local app_name="${bundle_path##*/}"
  app_name="${app_name%.app}"
  [[ "$app_name" == "cmdr DEV "* ]] || return 0
  local slug="${app_name#cmdr DEV }"
  [[ "$slug" =~ ^[A-Za-z0-9_-]+$ ]] || return 0
  local socket_path=""
  if [[ -x /usr/libexec/PlistBuddy && -f "$bundle_path/Contents/Info.plist" ]]; then
    socket_path="$(/usr/libexec/PlistBuddy -c 'Print :LSEnvironment:CMDR_SOCKET_PATH' "$bundle_path/Contents/Info.plist" 2>/dev/null || true)"
  fi
  socket_path="$(printf '%s' "$socket_path" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
  cleanup_stale_tag_state "$slug" "${socket_path:-/tmp/cmdr-debug-${slug}.sock}"
}

wait_for_tag_socket_lock_release() {
  local socket_path="$1"
  local lock_path="${socket_path}.lock"
  if ! command -v perl >/dev/null 2>&1; then
    RELOAD_PUBLICATION_SKIP_REASON="socket lock wait unavailable because perl was not found"
    return 1
  fi

  local wait_status=0
  if perl -MFcntl=:DEFAULT -MFcntl=:flock -MErrno=ENOENT -e '
    my ($lock_path) = @ARGV;
    sysopen(my $fh, $lock_path, O_RDWR | O_NOFOLLOW) or exit($! == ENOENT ? 0 : 4);
    my @before = stat($fh);
    exit 3 unless @before && (($before[2] & 0170000) == 0100000)
        && $before[4] == $< && $before[3] == 1;
    $SIG{ALRM} = sub { exit 2 };
    alarm 10;
    flock($fh, LOCK_EX) or exit 4;
    alarm 0;
    my @after = lstat($lock_path);
    # A clean app stop unlinks the lock pathname before releasing this inode.
    # Absence therefore proves teardown completed; a different inode means a
    # replacement instance claimed the tag and must block publication.
    exit 3 if !@after && $! != ENOENT;
    exit 3 if @after && ($before[0] != $after[0] || $before[1] != $after[1]);
    flock($fh, LOCK_UN);
    close($fh);
    exit 0;
  ' "$lock_path" >/dev/null 2>&1; then
    return 0
  else
    wait_status=$?
  fi

  case "$wait_status" in
    2) RELOAD_PUBLICATION_SKIP_REASON="timed out waiting for the previous tag socket lock to be released" ;;
    3) RELOAD_PUBLICATION_SKIP_REASON="tag socket lock identity changed while waiting for teardown" ;;
    *) RELOAD_PUBLICATION_SKIP_REASON="could not acquire the previous tag socket lock (status ${wait_status})" ;;
  esac
  return 1
}

should_skip_ghostty_cli_helper_zig_build() {
  [[ "${CMDR_SKIP_ZIG_BUILD:-}" == "1" ]]
}

write_dev_cli_shim() {
  local target="$1"
  local fallback_bin="$2"
  local cli_path_file="${3:-/tmp/cmdr-last-cli-path}"
  local cli_path_file_literal=""
  local fallback_bin_literal=""
  local socket_probe_function=""
  printf -v cli_path_file_literal '%q' "$cli_path_file"
  printf -v fallback_bin_literal '%q' "$fallback_bin"
  socket_probe_function="$(declare -f reload_socket_is_live)"
  socket_probe_function="${socket_probe_function/reload_socket_is_live/socket_is_live}"
  mkdir -p "$(dirname "$target")"
  cat > "$target" <<EOF
#!/usr/bin/env bash
# cmdr dev shim (managed by scripts/reload.sh)
set -euo pipefail

CLI_PATH_FILE=${cli_path_file_literal}
SOCKET_ARG=""
EXPECT_SOCKET_VALUE=0
HAS_EXPLICIT_SOCKET=0
for arg in "\$@"; do
  if [[ "\$EXPECT_SOCKET_VALUE" == "1" ]]; then
    SOCKET_ARG="\$arg"
    EXPECT_SOCKET_VALUE=0
    HAS_EXPLICIT_SOCKET=1
    continue
  fi
  case "\$arg" in
    --socket)
      EXPECT_SOCKET_VALUE=1
      HAS_EXPLICIT_SOCKET=1
      ;;
    --socket=*)
      SOCKET_ARG="\${arg#--socket=}"
      HAS_EXPLICIT_SOCKET=1
      ;;
  esac
done

${socket_probe_function}

cli_bundle_for_path() {
  local cli_path="\$1"
  local bundle_path=""
  bundle_path="\$(cd "\$(dirname "\$cli_path")/../../.." 2>/dev/null && pwd -P)" || return 1
  [[ "\$bundle_path" == *.app && -f "\$bundle_path/Contents/Info.plist" ]] || return 1
  printf '%s\\n' "\$bundle_path"
}

bundle_socket_path() {
  local bundle_path="\$1"
  local socket_path=""
  if [[ -x /usr/libexec/PlistBuddy ]]; then
    socket_path="\$(/usr/libexec/PlistBuddy -c 'Print :LSEnvironment:CMDR_SOCKET_PATH' "\$bundle_path/Contents/Info.plist" 2>/dev/null || true)"
  fi
  if [[ -n "\$socket_path" ]]; then
    printf '%s\\n' "\$socket_path"
    return 0
  fi

  local app_name="\${bundle_path##*/}"
  app_name="\${app_name%.app}"
  if [[ "\$app_name" == "cmdr DEV "* ]]; then
    local tag="\${app_name#cmdr DEV }"
    [[ "\$tag" =~ ^[A-Za-z0-9_-]+\$ ]] || return 1
    printf '/tmp/cmdr-debug-%s.sock\\n' "\$tag"
    return 0
  fi
  return 1
}

live_cli_bundle() {
  local cli_path="\$1"
  [[ -f "\$cli_path" && -x "\$cli_path" && "\$cli_path" != "\$0" ]] || return 1
  local bundle_path=""
  bundle_path="\$(cli_bundle_for_path "\$cli_path")" || return 1
  local socket_path=""
  socket_path="\$(bundle_socket_path "\$bundle_path")" || return 1
  socket_is_live "\$socket_path" || return 1
  printf '%s\\n' "\$bundle_path"
}

if [[ -n "\${CMDR_SOCKET_PATH:-}" || -n "\${CMDR_SOCKET:-}" ]]; then
  HAS_EXPLICIT_SOCKET=1
fi
if [[ -n "\$SOCKET_ARG" ]]; then
  SOCKET_NAME="\$(basename "\$SOCKET_ARG")"
  if [[ "\$SOCKET_NAME" == cmdr-debug-*.sock ]]; then
    TAG="\${SOCKET_NAME#cmdr-debug-}"
    TAG="\${TAG%.sock}"
    if [[ "\$TAG" =~ ^[A-Za-z0-9_-]+$ ]]; then
      # reload.sh links /tmp/cmdr-<tag> to the DerivedData it built the tag into,
      # which is not the per-tag default when tags share one.
      TAG_CLI_SUFFIX="cmdr DEV \$TAG.app/Contents/Resources/bin/cmdr"
      for TAG_CLI in "/tmp/cmdr-\$TAG"/Build/Products/{Debug,Release}/"\$TAG_CLI_SUFFIX" \
        "\$HOME/Library/Developer/Xcode/DerivedData/cmdr-\$TAG"/Build/Products/{Debug,Release}/"\$TAG_CLI_SUFFIX"; do
        # /tmp is shared, so only trust a CLI this user owns.
        [[ -O "\$TAG_CLI" ]] || continue
        if live_cli_bundle "\$TAG_CLI" >/dev/null; then
          if [[ "\$HAS_EXPLICIT_SOCKET" == "0" ]] || socket_is_live "\$SOCKET_ARG"; then
            exec "\$TAG_CLI" "\$@"
          fi
        fi
      done
    fi
  fi
fi
if [[ -n "\${CMDR_BUNDLED_CLI_PATH:-}" ]] && [[ -f "\$CMDR_BUNDLED_CLI_PATH" ]] && [[ -x "\$CMDR_BUNDLED_CLI_PATH" ]] && [[ "\$CMDR_BUNDLED_CLI_PATH" != "\$0" ]]; then
  # Inherited terminal identity is authoritative when the caller explicitly
  # supplied a socket. For ambient calls, validate liveness only when the
  # bundle carries reload-managed socket metadata; ordinary installed bundles
  # delegate directly to their own CLI.
  BUNDLED_APP_PATH=""
  BUNDLED_SOCKET_PATH=""
  if [[ "\$HAS_EXPLICIT_SOCKET" == "1" ]]; then
    exec "\$CMDR_BUNDLED_CLI_PATH" "\$@"
  elif BUNDLED_APP_PATH="\$(cli_bundle_for_path "\$CMDR_BUNDLED_CLI_PATH" 2>/dev/null)" &&
       BUNDLED_SOCKET_PATH="\$(bundle_socket_path "\$BUNDLED_APP_PATH" 2>/dev/null)"; then
    if socket_is_live "\$BUNDLED_SOCKET_PATH"; then
      exec "\$CMDR_BUNDLED_CLI_PATH" "\$@"
    fi
  else
    # Stable, nightly, staging, and other installed bundles need not carry the
    # reload-managed socket metadata. Preserve their inherited CLI identity.
    exec "\$CMDR_BUNDLED_CLI_PATH" "\$@"
  fi
fi

CLI_PATH_OWNER="\$(stat -f '%u' "\$CLI_PATH_FILE" 2>/dev/null || stat -c '%u' "\$CLI_PATH_FILE" 2>/dev/null || echo -1)"
if [[ "\$HAS_EXPLICIT_SOCKET" == "0" && -r "\$CLI_PATH_FILE" ]] && [[ ! -L "\$CLI_PATH_FILE" ]] && [[ "\$CLI_PATH_OWNER" == "\$(id -u)" ]]; then
  CLI_PATH="\$(cat "\$CLI_PATH_FILE" 2>/dev/null || true)"
  if live_cli_bundle "\$CLI_PATH" >/dev/null; then
    exec "\$CLI_PATH" "\$@"
  fi
fi

if [[ -x ${fallback_bin_literal} ]]; then
  exec ${fallback_bin_literal} "\$@"
fi

echo "error: no reload-selected dev cmdr CLI found. Run ./scripts/reload.sh --tag <name> first." >&2
exit 1
EOF
  chmod +x "$target"
}

select_cmdr_shim_target() {
  local app_cli_dir="/Applications/cmdr.app/Contents/Resources/bin"
  local marker="cmdr dev shim (managed by scripts/reload.sh)"
  local target=""
  local path_entry=""
  local candidate=""

  IFS=':' read -r -a path_entries <<< "${PATH:-}"
  for path_entry in "${path_entries[@]}"; do
    [[ -z "$path_entry" ]] && continue
    # PATH may contain a literal ~/ prefix; expand that spelling deliberately.
    # shellcheck disable=SC2088
    if [[ "$path_entry" == "~/"* ]]; then
      path_entry="$HOME/${path_entry:2}"
    fi
    if [[ "$path_entry" == "$app_cli_dir" ]]; then
      break
    fi
    [[ -d "$path_entry" && -w "$path_entry" ]] || continue
    candidate="$path_entry/cmdr"
    if [[ ! -e "$candidate" ]]; then
      target="$candidate"
      break
    fi
    if [[ -f "$candidate" ]] && grep -q "$marker" "$candidate" 2>/dev/null; then
      target="$candidate"
      break
    fi
  done

  if [[ -n "$target" ]]; then
    echo "$target"
    return 0
  fi

  # Fallback for PATH layouts where app CLI isn't listed or no earlier entries were writable.
  for path_entry in /opt/homebrew/bin /usr/local/bin "$HOME/.local/bin" "$HOME/bin"; do
    [[ -d "$path_entry" && -w "$path_entry" ]] || continue
    candidate="$path_entry/cmdr"
    if [[ ! -e "$candidate" ]]; then
      echo "$candidate"
      return 0
    fi
    if [[ -f "$candidate" ]] && grep -q "$marker" "$candidate" 2>/dev/null; then
      echo "$candidate"
      return 0
    fi
  done

  return 1
}

publish_reload_cli_links() {
  local cli_path="$1"
  if [[ ! -x "$cli_path" ]]; then
    return 0
  fi
  if [[ "$NO_GLOBAL_CLI_LINKS" == "1" ]]; then
    return 0
  fi

  ln -sfn "$cli_path" /tmp/cmdr-cli || true

  # Stable shim that always follows the last reload-selected dev CLI.
  DEV_CLI_SHIM="$HOME/.local/bin/cmdr-dev"
  write_dev_cli_shim "$DEV_CLI_SHIM" "/Applications/cmdr.app/Contents/Resources/bin/cmdr"

  CMDR_SHIM_TARGET="$(select_cmdr_shim_target || true)"
  if [[ -n "${CMDR_SHIM_TARGET:-}" ]]; then
    write_dev_cli_shim "$CMDR_SHIM_TARGET" "/Applications/cmdr.app/Contents/Resources/bin/cmdr"
  fi
}

publish_reload_cli_path() {
  local cli_path="$1"
  if [[ ! -x "$cli_path" ]]; then
    return 0
  fi
  if [[ "$NO_GLOBAL_CLI_LINKS" == "1" ]]; then
    return 0
  fi

  reload_write_cli_pointer "/tmp/cmdr-last-cli-path" "$cli_path" || return 1
  publish_reload_cli_links "$cli_path"
}

reload_write_cli_pointer() {
  local target="$1"
  local value="$2"

  # The exiting app and every tag reload use this same persistent lock. The
  # pointer rename stays atomic for lock-free readers, while writers/removers
  # cannot invalidate one another between ownership validation and mutation.
  perl -MFcntl=:DEFAULT -MFcntl=:flock -MFile::Basename=dirname -MFile::Temp=tempfile -MErrno=EEXIST,ENOENT -e '
    my ($target, $value) = @ARGV;
    exit 1 if !length($value) || length($value) > 4095 || $value =~ /[\r\n\0]/;
    my $lock_path = "${target}.lock";
    my $lock_fh;
    for (1 .. 3) {
      if (sysopen($lock_fh, $lock_path, O_CREAT | O_EXCL | O_RDWR | O_NOFOLLOW, 0600)) {
        last;
      }
      exit 1 unless $! == EEXIST;
      if (sysopen($lock_fh, $lock_path, O_RDWR | O_NOFOLLOW)) {
        last;
      }
      exit 1 unless $! == ENOENT;
    }
    exit 1 unless $lock_fh;

    my @handle_identity = stat($lock_fh);
    exit 1 unless @handle_identity && (($handle_identity[2] & 0170000) == 0100000)
        && $handle_identity[4] == $< && $handle_identity[3] == 1;
    local $SIG{ALRM} = sub { exit 1 };
    alarm 10;
    flock($lock_fh, LOCK_EX) or exit 1;
    alarm 0;
    my @path_identity = lstat($lock_path);
    exit 1 unless @path_identity && $path_identity[0] == $handle_identity[0]
        && $path_identity[1] == $handle_identity[1];

    my @target_identity = lstat($target);
    if (@target_identity) {
      exit 1 unless (($target_identity[2] & 0170000) == 0100000)
          && $target_identity[4] == $< && $target_identity[3] == 1;
    } else {
      exit 1 unless $! == ENOENT;
    }

    my $directory = dirname($target);
    my ($temporary_fh, $temporary_path) = tempfile(
      ".cmdr-discovery.XXXXXX",
      DIR => $directory,
      UNLINK => 0,
    );
    my $ok = print {$temporary_fh} $value, "\n";
    $ok = 0 unless close($temporary_fh);
    unless ($ok && rename($temporary_path, $target)) {
      unlink($temporary_path);
      exit 1;
    }
    flock($lock_fh, LOCK_UN);
    close($lock_fh);
  ' "$target" "$value" >/dev/null 2>&1
}

reload_write_discovery_file() {
  local target="$1"
  local value="$2"
  local directory=""
  directory="$(dirname "$target")" || return 1
  local temporary=""

  # Discovery files are current-user state. Refuse symlinked or foreign-owned
  # targets, and publish through an atomic same-directory rename so an exiting
  # app can never mistake a partially-written replacement for its own marker.
  [[ ! -L "$target" ]] || return 1
  if [[ -e "$target" ]]; then
    local owner=""
    owner="$(stat -f '%u' "$target" 2>/dev/null || stat -c '%u' "$target" 2>/dev/null || echo -1)"
    [[ "$owner" == "$(id -u)" ]] || return 1
  fi
  mkdir -p "$directory" || return 1
  temporary="$(mktemp "$directory/.cmdr-discovery.XXXXXX")" || return 1
  if ! (umask 077; printf '%s\n' "$value" > "$temporary"); then
    rm -f -- "$temporary"
    return 1
  fi
  if ! mv -f -- "$temporary" "$target"; then
    rm -f -- "$temporary"
    return 1
  fi
}

usage() {
  cat <<'EOF'
Usage: ./scripts/reload.sh --tag <name> [options]

Options:
  --tag <name>           Required. Short tag for parallel builds (e.g., feature-xyz-lol).
                         Sets app name, bundle id, and derived data path unless overridden.
                         After a successful build, terminates any running app with this tag
                         so macOS launches the freshly-built binary on cmd-click or --launch.
  --launch               Launch the app after building. Without this flag, the script
                         builds and prints the app path but does not open it.
  --build-only           Build and validate a tagged app without replacing or
                         stopping the running tagged app, daemon, or tag state.
                         Cannot be combined with --launch.
  --prod-auth            Point this tagged Debug build at production Stack auth,
                         cmdr APIs, and the production Iroh broker.
                         Without it, tagged builds use the shared dev backend, which
                         needs a cmdrterm-hq checkout. Outside one, set
                         CMDR_DEV_BACKEND_MODE=local to use http://localhost:<port>.
  --release              Build the Release configuration (optimized, no DEBUG) of
                         this tagged app, for dogfooding real performance. The
                         debug.* socket commands are compiled out.
  --credentials-file <path>
                         Bake only the path to a current-user-owned 0600 auth file.
                         The credential values never enter argv, Info.plist, or
                         the long-lived Mac process environment.
  --auth-profile <personal|agent>
                         Select one identity class and replace any stale tagged
                         session on launch. Without --credentials-file, resolve
                         the selected profile from the standard secret files.
  --expected-account <email>
                         Fail before building unless the selected profile/file
                         resolves to this normalized account.
  --cmdr-tui-manifest-url <url>
                         Install the cmdr-tui client from this immutable manifest.
  --name <app name>      Override app display/bundle name.
  --bundle-id <id>       Override bundle identifier.
  --derived-data <path>  Override derived data path.
                         Defaults to CMDR_DERIVED_DATA when set (an absolute
                         path to a DerivedData kept warm for this checkout and
                         shared by its tags), else one directory per tag.
  --no-global-cli-links  Do not update /tmp/cmdr-cli, /tmp/cmdr-last-cli-path,
                         or PATH cmdr-dev shims. Useful for isolated dogfood.
  --swift-frontend-workaround
                         Work around Swift arm64 frontend spins for this reload
                         only by disabling batch mode, debug symbol emission,
                         and AArch64 GlobalISel. Also enabled by
                         CMDR_SWIFT_FRONTEND_WORKAROUND=1.
  --swift-disable-global-isel
                         Alias for --swift-frontend-workaround.
  -h, --help             Show this help.
EOF
}

sanitize_bundle() {
  cmdr_attach__bundle_seg "$1"
}

sanitize_path() {
  cmdr_attach__slug_raw "$1"
}

is_valid_port() {
  local port="${1:-}"
  [[ "$port" =~ ^[0-9]+$ ]] || return 1
  local numeric=$((10#$port))
  (( numeric >= 1 && numeric <= 65535 ))
}

is_positive_integer() {
  local value="${1:-}"
  [[ "$value" =~ ^[0-9]+$ ]] || return 1
  local numeric=$((10#$value))
  (( numeric > 0 ))
}

choose_cmdr_dev_port() {
  if is_valid_port "${CMDR_PORT:-}"; then
    echo "$CMDR_PORT"
    return 0
  fi
  if is_valid_port "${PORT:-}"; then
    echo "$PORT"
    return 0
  fi
  echo "3777"
}

choose_cmdr_dev_port_range() {
  if is_positive_integer "${CMDR_PORT_RANGE:-}"; then
    echo "$CMDR_PORT_RANGE"
    return 0
  fi
  echo "1"
}

choose_cmdr_dev_port_end() {
  local start="$1"
  local range="$2"
  if is_valid_port "${CMDR_PORT_END:-}"; then
    echo "$CMDR_PORT_END"
    return 0
  fi
  local start_num=$((10#$start))
  local range_num=$((10#$range))
  local end=$((start_num + range_num - 1))
  if (( end > 65535 )); then
    end="$start_num"
  fi
  echo "$end"
}

set_plist_env() {
  local plist="$1"
  local key="$2"
  local value="$3"
  /usr/libexec/PlistBuddy -c "Set :LSEnvironment:${key} \"${value}\"" "$plist" 2>/dev/null \
    || /usr/libexec/PlistBuddy -c "Add :LSEnvironment:${key} string \"${value}\"" "$plist"
}

set_plist_url_scheme() {
  local plist="$1"
  local scheme="$2"
  /usr/libexec/PlistBuddy -c "Set :CFBundleURLTypes:1:CFBundleURLSchemes:0 \"${scheme}\"" "$plist" 2>/dev/null \
    || true
}

# Prints the selected Xcode's version ("26.3"), or nothing when xcodebuild cannot say.
selected_xcode_version() {
  xcodebuild -version 2>/dev/null | awk 'NR == 1 && $1 == "Xcode" { print $2 }' || true
}

# Whether this reload skips the app's separate Swift module emission, given the
# selected Xcode's version. CMDR_RELOAD_APP_EMIT_MODULE decides when it is set: 1
# emits the module, 0 skips it. Unset, the module is skipped except on Xcode 26.2
# and 26.3, where the build without it stops at the module merge with "type
# mismatch of function ... but used in a swift module as ..." on SwiftUI views
# whose body goes through an opaque return type.
reload_skips_app_module_emission() {
  local xcode_version="${1:-}"
  case "${CMDR_RELOAD_APP_EMIT_MODULE:-}" in
    1) return 1 ;;
    0) return 0 ;;
  esac
  case "$xcode_version" in
    26.2|26.2.*|26.3|26.3.*) return 1 ;;
  esac
  return 0
}

tagged_derived_data_path() {
  local slug="$1"
  echo "$HOME/Library/Developer/Xcode/DerivedData/cmdr-${slug}"
}

# Print the cmdr-tui commit whose published client the bundle will carry. A branch
# that changes cmdr-tui has no published client for its own commits, so explain
# the existing overrides next to the resolver's error.
resolve_cmdr_tui_client_commit() {
  local commit
  local -a resolver_args=()
  if [[ -n "${CMDR_TUI_CLIENT_MAX_FALLBACK:-}" ]]; then
    resolver_args+=(--max-fallback "$CMDR_TUI_CLIENT_MAX_FALLBACK")
  fi
  if ! commit="$("$PWD/scripts/ci/resolve-cmdr-tui-client-commit.sh" ${resolver_args[@]+"${resolver_args[@]}"})"; then
    cat >&2 <<'EOF'
error: no published cmdr-tui client for this checkout, so the app bundle cannot get one.
       A branch that changes cmdr-tui has no published client for its own commits
       until they land on main. Point reload at a cmdr-tui binary built off this Mac
       (Blacksmith Testbox, or this branch's CI artifact):
         CMDR_TUI_CLIENT_LOCAL=/path/to/cmdr-tui ./scripts/reload.sh --tag <tag>
       or install a published manifest with --cmdr-tui-manifest-url <url>
       (or CMDR_TUI_CLIENT_MANIFEST_URL=<url>).
EOF
    return 1
  fi
  printf '%s\n' "$commit"
}

# A tag only changes the bundle id, names, socket and state files. None of those
# are compiler inputs, so a new tag built into a DerivedData that is already warm
# for this checkout recompiles nothing, while a fresh per-tag DerivedData is a full
# cold build. CMDR_DERIVED_DATA lets whatever owns the checkout (a pool of reused
# worktrees, a fleet lease) name that warm directory once, so callers do not have
# to pass --derived-data on every reload. It must be absolute, and only one build
# may use it at a time; that is the owner's lock to hold, not this script's.
resolve_tagged_derived_data() {
  # Precedence: --derived-data, then CMDR_DERIVED_DATA, then one directory per tag.
  local slug="$1" explicit_set="${2:-0}" explicit_path="${3:-}"
  if [[ "$explicit_set" -eq 1 ]]; then
    echo "$explicit_path"
    return 0
  fi
  if [[ -n "${CMDR_DERIVED_DATA:-}" ]]; then
    if [[ "$CMDR_DERIVED_DATA" != /* ]]; then
      echo "error: CMDR_DERIVED_DATA must be an absolute path, got '$CMDR_DERIVED_DATA'" >&2
      return 1
    fi
    echo "$CMDR_DERIVED_DATA"
    return 0
  fi
  tagged_derived_data_path "$slug"
}

remove_app_bundle_output() {
  local path="${1:-}"
  if [[ -z "$path" || ! -e "$path" ]]; then
    return 0
  fi
  if [[ -z "${BUILD_PRODUCTS_DEBUG_DIR:-}" ]]; then
    echo "warning: refusing to remove app output without a build products directory: $path" >&2
    return 0
  fi
  case "$path" in
    "$BUILD_PRODUCTS_DEBUG_DIR"/*.app)
      rm -rf "$path"
      ;;
    *)
      echo "warning: refusing to remove unexpected app output: $path" >&2
      ;;
  esac
}

cleanup_incomplete_xcodebuild_outputs() {
  if [[ "$XCODEBUILD_CLEANED_OUTPUTS" -eq 1 ]]; then
    return 0
  fi
  XCODEBUILD_CLEANED_OUTPUTS=1
  remove_app_bundle_output "${XCODEBUILD_SOURCE_APP_PATH:-}"
  # A normal reload replaces the tagged bundle, so a stale one must not survive a
  # failed build. Build-only never writes it, and a running tagged app executes
  # from it, so leave it alone.
  if [[ "${BUILD_ONLY:-0}" -ne 1 ]]; then
    remove_app_bundle_output "${XCODEBUILD_TAG_APP_PATH:-}"
  fi
  remove_app_bundle_output "${TAG_APP_STAGING_PATH:-}"
}

validate_app_bundle() {
  local app_path="$1"
  local executable_name="$2"
  local executable_path="$app_path/Contents/MacOS/$executable_name"
  local info_plist="$app_path/Contents/Info.plist"

  if [[ ! -d "$app_path" ]]; then
    echo "error: app bundle not found after xcodebuild: $app_path" >&2
    return 1
  fi
  if [[ ! -f "$info_plist" ]]; then
    echo "error: app Info.plist not found after xcodebuild: $info_plist" >&2
    return 1
  fi
  if [[ ! -x "$executable_path" ]]; then
    echo "error: app executable not found after xcodebuild: $executable_path" >&2
    return 1
  fi
}

# Prints the rm -rf targets that hold a tag's build, each escaped for a shell. A DerivedData
# that is not the tag's own may hold other tags, so only the tag's app is removed from it.
tag_build_cleanup_paths() {
  local tag="$1" derived="${2:-}"
  local own="" link="/tmp/cmdr-${tag}"
  own="$(tagged_derived_data_path "$tag")"
  if [[ -z "$derived" && -L "$link" ]]; then
    derived="$(readlink "$link" 2>/dev/null || true)"
  fi
  if [[ -n "$derived" && "$derived" != "$own" && "$derived" != "$link" ]]; then
    printf '%q ' "${derived%/}/Build/Products/Debug/cmdr DEV ${tag}.app" "${derived%/}/Build/Products/Release/cmdr DEV ${tag}.app"
    [[ -d "$own" ]] || return 0
  fi
  printf '%q ' "$own"
}

# Prints the commands that remove one tag's build and state. They are meant to be pasted
# into a shell, and a DerivedData, symlink target, or HOME can hold any character, so every
# argument is escaped with %q instead of being wrapped in quotes.
print_tag_cleanup_commands() {
  local tag="$1" derived="${2:-}"
  printf '  pkill -f %q\n' "cmdr DEV ${tag}.app/Contents/MacOS/cmdr DEV"
  printf '  rm -rf %s%q %q\n' "$(tag_build_cleanup_paths "$tag" "$derived")" "/tmp/cmdr-${tag}" "/tmp/cmdr-debug-${tag}.sock"
  printf '  rm -f %q\n' "/tmp/cmdr-debug-${tag}.log"
  printf '  rm -f %q\n' "$HOME/Library/Application Support/cmdr/cmdrd-dev-${tag}.sock"
}

print_tag_cleanup_reminder() {
  local current_slug="$1"
  local current_derived="${2:-}"
  local path=""
  local tag=""
  local seen=" "
  local -a stale_tags=()

  while IFS= read -r -d '' path; do
    if [[ "$path" == /tmp/cmdr-* ]]; then
      tag="${path#/tmp/cmdr-}"
    elif [[ "$path" == "$HOME/Library/Developer/Xcode/DerivedData/cmdr-"* ]]; then
      tag="${path#"$HOME"/Library/Developer/Xcode/DerivedData/cmdr-}"
    else
      continue
    fi
    if [[ "$tag" == "$current_slug" ]]; then
      continue
    fi
    # Anyone can create a name under /tmp. Only a tag slug names a build of ours.
    if [[ ! "$tag" =~ ^[A-Za-z0-9_-]+$ ]]; then
      continue
    fi
    # Only surface stale debug tag builds.
    if [[ ! -d "$path/Build/Products/Debug" && ! -d "$path/Build/Products/Release" ]]; then
      continue
    fi
    if [[ "$seen" == *" $tag "* ]]; then
      continue
    fi
    seen="${seen}${tag} "
    stale_tags+=("$tag")
  done < <(
    # The trailing slash makes find descend when /tmp is itself a symlink.
    find /tmp/ -maxdepth 1 -name 'cmdr-*' -print0 2>/dev/null
    find "$HOME/Library/Developer/Xcode/DerivedData" -maxdepth 1 -type d -name 'cmdr-*' -print0 2>/dev/null
  )

  echo
  echo "Tag cleanup status:"
  echo "  current tag: ${current_slug} (keep this running until you verify)"
  if [[ "${#stale_tags[@]}" -eq 0 ]]; then
    echo "  stale tags: none"
    echo "  stale cleanup: not needed"
  else
    echo "  stale tags:"
    for tag in "${stale_tags[@]}"; do
      echo "    - ${tag}"
    done
    echo "Cleanup stale tags only:"
    for tag in "${stale_tags[@]}"; do
      print_tag_cleanup_commands "$tag"
    done
  fi
  echo "After you verify current tag, cleanup command:"
  print_tag_cleanup_commands "$current_slug" "$current_derived"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --tag)
      TAG="${2:-}"
      if [[ -z "$TAG" ]]; then
        echo "error: --tag requires a value" >&2
        exit 1
      fi
      shift 2
      ;;
    --name)
      APP_NAME="${2:-}"
      if [[ -z "$APP_NAME" ]]; then
        echo "error: --name requires a value" >&2
        exit 1
      fi
      NAME_SET=1
      shift 2
      ;;
    --bundle-id)
      BUNDLE_ID="${2:-}"
      if [[ -z "$BUNDLE_ID" ]]; then
        echo "error: --bundle-id requires a value" >&2
        exit 1
      fi
      BUNDLE_ID_LOWER="$(printf '%s' "$BUNDLE_ID" | tr '[:upper:]' '[:lower:]')"
      if [[ "$BUNDLE_ID_LOWER" == "com.cmdrterm.app" || ( "$BUNDLE_ID_LOWER" == com.cmdrterm.app.* && "$BUNDLE_ID_LOWER" != com.cmdrterm.app.debug.* ) ]]; then
        echo "error: --bundle-id $BUNDLE_ID is not a com.cmdrterm.app.debug.* id; reload.sh would quit a user's running cmdr" >&2
        exit 1
      fi
      BUNDLE_SET=1
      shift 2
      ;;
    --launch)
      LAUNCH=1
      shift
      ;;
    --build-only)
      BUILD_ONLY=1
      shift
      ;;
    --prod-auth)
      PROD_AUTH=1
      shift
      ;;
    --release)
      BUILD_CONFIGURATION="Release"
      shift
      ;;
    --credentials-file)
      AUTH_CREDENTIALS_FILE="${2:-}"
      if [[ -z "$AUTH_CREDENTIALS_FILE" ]]; then
        echo "error: --credentials-file requires a value" >&2
        exit 1
      fi
      shift 2
      ;;
    --auth-profile)
      AUTH_PROFILE="${2:-}"
      [[ -n "$AUTH_PROFILE" ]] || { echo "error: --auth-profile requires a value" >&2; exit 1; }
      shift 2
      ;;
    --expected-account)
      AUTH_EXPECTED_ACCOUNT="${2:-}"
      [[ -n "$AUTH_EXPECTED_ACCOUNT" ]] || { echo "error: --expected-account requires an email" >&2; exit 1; }
      shift 2
      ;;
    --cmdr-tui-manifest-url)
      CMDR_TUI_CLIENT_MANIFEST_URL_VALUE="${2:-}"
      [[ -n "$CMDR_TUI_CLIENT_MANIFEST_URL_VALUE" ]] \
        || { echo "error: --cmdr-tui-manifest-url requires a URL" >&2; exit 1; }
      [[ "$CMDR_TUI_CLIENT_MANIFEST_URL_VALUE" == https://* ]] \
        || { echo "error: --cmdr-tui-manifest-url requires HTTPS" >&2; exit 1; }
      shift 2
      ;;
    --derived-data)
      DERIVED_DATA="${2:-}"
      if [[ -z "$DERIVED_DATA" ]]; then
        echo "error: --derived-data requires a value" >&2
        exit 1
      fi
      if [[ "$DERIVED_DATA" != /* ]]; then
        echo "error: --derived-data must be an absolute path, got '$DERIVED_DATA'" >&2
        exit 1
      fi
      DERIVED_SET=1
      shift 2
      ;;
    --no-global-cli-links)
      NO_GLOBAL_CLI_LINKS=1
      shift
      ;;
    --swift-disable-global-isel)
      SWIFT_FRONTEND_WORKAROUND=1
      shift
      ;;
    --swift-frontend-workaround)
      SWIFT_FRONTEND_WORKAROUND=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "error: unknown option $1" >&2
      usage
      exit 1
      ;;
  esac
done

if [[ "$BUILD_ONLY" -eq 1 && "$LAUNCH" -eq 1 ]]; then
  echo "error: --build-only cannot be combined with --launch" >&2
  exit 1
fi

if [[ -z "$TAG" ]]; then
  echo "error: --tag is required (example: ./scripts/reload.sh --tag fix-sidebar-theme)" >&2
  usage
  exit 1
fi

# Release's product is cmdr.app, which the tag step stages as the tagged app. It
# bundles the pinned cmdr-tui by default; dogfood the checkout's own instead. Its
# entitlements need a signing team, and the tagged app is signed ad hoc.
if [[ "$BUILD_CONFIGURATION" == Release ]]; then
  PRODUCT_APP_NAME="cmdr"
  export CMDR_NEXT_TUI_MODE=tree
fi

# Tagged builds normally compile the base product name and stage a distinct
# tag-named bundle. An explicit base-name override removes that staging
# boundary, so build-only would overwrite the bundle a running tagged process
# can be executing from. Refuse that shape before any cleanup or build starts.
if [[ "$BUILD_ONLY" -eq 1 && "$NAME_SET" -eq 1 && "$APP_NAME" == "$PRODUCT_APP_NAME" ]]; then
  echo "error: --build-only cannot use --name '$PRODUCT_APP_NAME'; omit --name or choose a distinct tagged app name" >&2
  exit 1
fi

# A tagged launch is a dogfood surface, so it must have an explicit identity
# before the app is started.  Keeping this gate here covers agents that call
# reload.sh directly instead of the higher-level dev-setup wrapper.
if [[ "$LAUNCH" -eq 1 && -n "$TAG" && -z "$AUTH_PROFILE" ]]; then
  AUTH_PROFILE="personal"
  if [[ -z "$AUTH_CREDENTIALS_FILE" ]]; then
    for candidate in "${HOME:-}/.secrets/cmdrterm-dev.env" "${HOME:-}/.secrets/cmdr.env"; do
      if [[ -f "$candidate" ]]; then
        AUTH_CREDENTIALS_FILE="$candidate"
        break
      fi
    done
  fi
  if [[ -z "$AUTH_CREDENTIALS_FILE" || ! -f "$AUTH_CREDENTIALS_FILE" ]]; then
    echo "error: tagged launches require authenticated dev credentials" >&2
    echo "error: configure ~/.secrets/cmdrterm-dev.env with scripts/setup-team-dev.sh" >&2
    exit 2
  fi
fi

if [[ -n "$AUTH_CREDENTIALS_FILE" ]]; then
  cmdr_dev_secrets_validate_file "$AUTH_CREDENTIALS_FILE"
  AUTH_CREDENTIALS_FILE="$(cd "$(dirname "$AUTH_CREDENTIALS_FILE")" && pwd -P)/$(basename "$AUTH_CREDENTIALS_FILE")"
fi
if [[ -n "$AUTH_PROFILE" || -n "$AUTH_EXPECTED_ACCOUNT" ]]; then
  [[ "$AUTH_PROFILE" == "personal" || "$AUTH_PROFILE" == "agent" ]] \
    || { echo "error: --auth-profile must be personal or agent" >&2; exit 1; }
  auth_loader_args=(--profile "$AUTH_PROFILE")
  [[ -n "$AUTH_CREDENTIALS_FILE" ]] \
    && auth_loader_args+=(--credentials-file "$AUTH_CREDENTIALS_FILE")
  [[ -n "$AUTH_EXPECTED_ACCOUNT" ]] \
    && auth_loader_args+=(--expected-account "$AUTH_EXPECTED_ACCOUNT")
  # Resolve in a short-lived subshell. The loader exports the password for
  # callers that need to launch an app, but reload itself only needs the
  # normalized account; build tools and package plugins must never inherit the
  # credential while Xcode is running.
  AUTH_EXPECTED_ACCOUNT="$(
    cmdr_dev_secrets_load "${auth_loader_args[@]}" >/dev/null
    printf '%s' "$CMDR_DEV_AUTH_ACCOUNT"
  )" || exit $?
fi

if [[ -n "$TAG" ]]; then
  if ! cmdr_attach_validate_dev_tag "$TAG"; then
    exit 1
  fi
  TAG_ID="$(sanitize_bundle "$TAG")"
  TAG_SLUG="$(sanitize_path "$TAG")"
  # Serialize the complete reload, including cleanup and log publication.
  # Xcode's database lock alone is too late: a losing reload's cleanup can
  # delete the active build's generated app before it finishes signing.
  if [[ "${CMDR_RELOAD_TAG_LOCK_OWNER:-}" != "$PPID" ]]; then
    exec python3 "$SCRIPT_DIR/lib/tagged-reload-lock.py" \
      "$TAG_SLUG" "$0" "${RELOAD_ORIGINAL_ARGS[@]}"
  fi
  if [[ "$NAME_SET" -eq 0 ]]; then
    APP_NAME="cmdr DEV ${TAG_SLUG}"
  fi
  if [[ "$BUNDLE_SET" -eq 0 ]]; then
    BUNDLE_ID="com.cmdrterm.app.debug.${TAG_ID}"
  fi
  DERIVED_DATA="$(resolve_tagged_derived_data "$TAG_SLUG" "$DERIVED_SET" "${DERIVED_DATA:-}")"
  if [[ "$BUILD_ONLY" -ne 1 ]]; then
    cleanup_stale_cli_pointer_target || true
    cleanup_stale_tag_state "$TAG_SLUG" || true
  fi
fi

# Resolve the published cmdr-tui client before the dev backend, GhosttyKit and
# xcodebuild, so a checkout without one fails in seconds rather than after a full
# build. The install step after the build reuses this commit. The same overrides
# skip it: --cmdr-tui-manifest-url, CMDR_TUI_CLIENT_MANIFEST_URL, and
# CMDR_TUI_CLIENT_LOCAL. CMDR_SKIP_CMDR_TUI_CLIENT=1 defers to the install step,
# which keeps an existing bundled copy and resolves only when there is none. The
# resolver's progress lines go to the reload log; they print here only on failure.
CMDR_TUI_CLIENT_COMMIT=""
CMDR_TUI_CLIENT_RESOLVE_LOG=""
if [[ "${CMDR_SKIP_CMDR_TUI_CLIENT:-}" != "1" \
      && -z "$CMDR_TUI_CLIENT_MANIFEST_URL_VALUE" \
      && -z "${CMDR_TUI_CLIENT_MANIFEST_URL:-}" \
      && -z "${CMDR_TUI_CLIENT_LOCAL:-}" ]]; then
  cmdr_tui_resolve_stderr="$(mktemp "${TMPDIR:-/tmp}/cmdr-reload-tui-resolve.XXXXXX")"
  cmdr_tui_resolve_rc=0
  CMDR_TUI_CLIENT_COMMIT="$(resolve_cmdr_tui_client_commit 2>"$cmdr_tui_resolve_stderr")" \
    || cmdr_tui_resolve_rc=$?
  CMDR_TUI_CLIENT_RESOLVE_LOG="$(cat "$cmdr_tui_resolve_stderr")"
  rm -f "$cmdr_tui_resolve_stderr"
  if [[ "$cmdr_tui_resolve_rc" -ne 0 ]]; then
    printf '%s\n' "$CMDR_TUI_CLIENT_RESOLVE_LOG" >&2
    exit 1
  fi
fi

CMDR_DEV_PORT="$(choose_cmdr_dev_port)"
CMDR_DEV_PORT_RANGE="$(choose_cmdr_dev_port_range)"
CMDR_DEV_PORT_END="$(choose_cmdr_dev_port_end "$CMDR_DEV_PORT" "$CMDR_DEV_PORT_RANGE")"
CMDR_DEV_ORIGIN="http://localhost:${CMDR_DEV_PORT}"
if [[ -n "$TAG" && "$PROD_AUTH" -eq 0 ]]; then
  source "$PWD/scripts/lib/dev-backend-origin.sh"
  CMDR_DEV_ORIGIN="$(cmdr_resolve_tagged_backend "$TAG_SLUG" "$PWD" "$CMDR_DEV_ORIGIN")" || exit 1
  # Local mode has no shared backend to bake into the app or the Iroh broker default.
  if [[ "${CMDR_DEV_BACKEND_MODE:-remote}" != "local" ]]; then
    export CMDR_DEV_BACKEND_URL="$CMDR_DEV_ORIGIN"
  fi
fi
CMDR_DEV_API_BASE_URL_VALUE="$(cmdr_attach_resolve_dev_api_base_url "$CMDR_DEV_ORIGIN")"
CMDR_IROH_BROKER_BASE_URL_VALUE="${CMDR_DEV_BACKEND_URL:-${CMDR_IROH_BROKER_BASE_URL:-https://cmdr-staging.vercel.app}}"
CMDR_IROH_V2_ENVIRONMENT_VALUE="${CMDR_IROH_V2_ENVIRONMENT:-development}"
CMDR_IROH_V2_BASE_URL_VALUE="${CMDR_IROH_V2_BASE_URL:-https://cmdr-v2-development.debussy.workers.dev}"
CMDR_IROH_V2_FORCE_RELAY_VALUE="${CMDR_IROH_V2_FORCE_RELAY:-0}"
CMDR_AUTH_WWW_ORIGIN_VALUE="$CMDR_DEV_ORIGIN"
CMDR_WWW_ORIGIN_VALUE="$CMDR_DEV_ORIGIN"
if [[ "$PROD_AUTH" -eq 1 ]]; then
  if [[ -n "${CMDR_DEV_API_BASE_URL:-}" && "$CMDR_DEV_API_BASE_URL" != "https://cmdr.com" ]]; then
    echo "error: --prod-auth cannot use API origin '$CMDR_DEV_API_BASE_URL'; production builds must use https://cmdr.com" >&2
    exit 1
  fi
  if [[ -n "${CMDR_IROH_BROKER_BASE_URL:-}" && "$CMDR_IROH_BROKER_BASE_URL" != "https://cmdr.com" ]]; then
    echo "error: --prod-auth cannot use Iroh broker origin '$CMDR_IROH_BROKER_BASE_URL'; production builds must use https://cmdr.com" >&2
    exit 1
  fi
  CMDR_DEV_API_BASE_URL_VALUE="https://cmdr.com"
  CMDR_IROH_BROKER_BASE_URL_VALUE="https://cmdr.com"
  CMDR_AUTH_WWW_ORIGIN_VALUE="https://cmdr.com"
  CMDR_WWW_ORIGIN_VALUE="https://cmdr.com"
fi

# Quiet logging: capture all noisy build output (xcodebuild, zig, codesign,
# plistbuddy, etc.) to a single log file. On success we print only a one-line
# summary plus the App/CLI paths. On failure we dump the log.
RELOAD_LOG="/tmp/cmdr-reload-${TAG_SLUG}.log"
RELOAD_START_TIME="$(date +%s)"
: > "$RELOAD_LOG"

BUILD_PRODUCTS_DEBUG_DIR=""
XCODEBUILD_SOURCE_APP_NAME="$APP_NAME"
XCODEBUILD_SOURCE_APP_PATH=""
XCODEBUILD_TAG_APP_PATH=""
TAG_APP_FINAL_PATH=""
TAG_APP_STAGING_PATH=""
if [[ -n "$DERIVED_DATA" ]]; then
  BUILD_PRODUCTS_DEBUG_DIR="${DERIVED_DATA}/Build/Products/${BUILD_CONFIGURATION}"
  if [[ -n "$TAG" ]]; then
    XCODEBUILD_SOURCE_APP_NAME="$PRODUCT_APP_NAME"
  fi
  XCODEBUILD_SOURCE_APP_PATH="${BUILD_PRODUCTS_DEBUG_DIR}/${XCODEBUILD_SOURCE_APP_NAME}.app"
  if [[ -n "$TAG" && "$APP_NAME" != "$XCODEBUILD_SOURCE_APP_NAME" ]]; then
    XCODEBUILD_TAG_APP_PATH="${BUILD_PRODUCTS_DEBUG_DIR}/${APP_NAME}.app"
  fi
fi

# Save the original stdout/stderr so the EXIT trap can write the user-facing
# summary after the body redirect, then redirect bulk output into the log.
exec 3>&1 4>&2
exec >>"$RELOAD_LOG" 2>&1
if [[ -n "$CMDR_TUI_CLIENT_RESOLVE_LOG" ]]; then
  printf '%s\n' "$CMDR_TUI_CLIENT_RESOLVE_LOG"
fi

reload_finalize() {
  local rc=$?
  trap - EXIT
  exec 1>&3 2>&4
  local elapsed=$(( $(date +%s) - RELOAD_START_TIME ))
  if [[ "$rc" -ne 0 ]]; then
    if [[ "$XCODEBUILD_STARTED" -eq 1 && "$XCODEBUILD_OUTPUT_VALID" -ne 1 ]]; then
      cleanup_incomplete_xcodebuild_outputs
      echo "==> removed incomplete xcodebuild app outputs" >&2
    elif [[ -n "${TAG_APP_STAGING_PATH:-}" && -e "$TAG_APP_STAGING_PATH" ]]; then
      remove_app_bundle_output "$TAG_APP_STAGING_PATH"
      echo "==> removed incomplete staged tagged app" >&2
    fi
    if [[ -s "$RELOAD_LOG" ]]; then
      cat "$RELOAD_LOG" >&2
    fi
    echo "" >&2
    echo "==> reload FAILED (exit $rc) after ${elapsed}s" >&2
    echo "==> log: $RELOAD_LOG" >&2
    exit "$rc"
  fi
  echo "==> reload succeeded in ${elapsed}s"
  echo "==> log: $RELOAD_LOG"
  if [[ "$BUILD_ONLY" -ne 1 && -n "${APP_PATH:-}" ]]; then
    echo
    echo "App path:"
    echo "  $APP_PATH"
  fi
  if [[ -n "${CMDR_DEV_ORIGIN:-}" ]]; then
    echo
    echo "Dev web origin:"
    echo "  $CMDR_DEV_ORIGIN"
    echo "Dev API origin:"
    echo "  $CMDR_DEV_API_BASE_URL_VALUE"
    echo "Iroh broker origin:"
    echo "  $CMDR_IROH_BROKER_BASE_URL_VALUE"
    if [[ -n "${TAG_SLUG:-}" ]]; then
      echo "Dev web command:"
      echo "  cd web && CMDR_PORT=$CMDR_DEV_PORT CMDR_PORT_RANGE=$CMDR_DEV_PORT_RANGE CMDR_PORT_END=$CMDR_DEV_PORT_END CMDR_AUTH_CALLBACK_SCHEME=cmdr-dev-$TAG_SLUG bun dev"
    fi
  fi
  if [[ "$BUILD_ONLY" -ne 1 && -x "${CLI_PATH:-}" ]]; then
    echo
    echo "CLI path:"
    echo "  $CLI_PATH"
    echo "CLI helpers:"
    if [[ "$NO_GLOBAL_CLI_LINKS" == "1" ]]; then
      echo "  preserved existing global cmdr CLI links (--no-global-cli-links)"
    elif [[ "${CAN_PUBLISH_RELOAD_STATE:-1}" -ne 1 ]]; then
      echo "  not published: ${RELOAD_PUBLICATION_SKIP_REASON:-tag discovery ownership could not be verified}"
    else
      echo "  /tmp/cmdr-cli ..."
      echo "  $HOME/.local/bin/cmdr-dev ..."
      if [[ -n "${CMDR_SHIM_TARGET:-}" ]]; then
        echo "  $CMDR_SHIM_TARGET ..."
      fi
      echo "If your shell still resolves the old cmdr, run: rehash"
    fi
  fi
  if [[ "${SWIFT_FRONTEND_WORKAROUND_EFFECTIVE:-0}" -eq 1 ]]; then
    echo
    echo "Swift workaround:"
    echo "  batch mode, debug symbols, and AArch64 GlobalISel disabled for this reload"
  fi
  if [[ "$BUILD_ONLY" -eq 1 ]]; then
    echo
    echo "Build-only validation complete. The running tagged app, cmdrd, and tag state were left unchanged."
    if [[ -n "${TAG_APP_STAGING_PATH:-}" && -e "$TAG_APP_STAGING_PATH" ]]; then
      remove_app_bundle_output "$TAG_APP_STAGING_PATH"
      echo "==> removed temporary build-only artifact"
    fi
  elif [[ "$LAUNCH" -eq 0 ]]; then
    echo
    echo "Build complete. Pass --launch to open the app, or cmd-click the path above."
  fi
}
trap reload_finalize EXIT

# Tell the user we're starting (visible even though body output is redirected).
echo "==> reload starting (tag: ${TAG}, log: ${RELOAD_LOG})" >&3

# 代码签名身份（Issue #121）：统一走 scripts/resolve-sign-identity.sh。
# 在构建之前解析，配错的身份（拼写错、本机没装证书）立刻失败，而不是等几十分钟
# 编完才发现签不了；未设置 CMDR_DEV_SIGN_IDENTITY 时解析成 `-`（ad-hoc），与以前
# 的默认行为完全一致。解析器的 stderr 已重定向进 reload 日志，成功路径不多打行。
SIGN_IDENTITY="$("$SCRIPT_DIR/resolve-sign-identity.sh")"

# Managed profiles already supply their own SourcePackages path. Warm that
# exact path from local seeds before resolution; cache warming never downloads
# on the reload path, and populated native state is never replaced.
if [[ "${GITHUB_ACTIONS:-false}" != "true" && -n "${CMDR_SOURCE_PACKAGES_DIR:-}" && "${CMDR_LOCAL_CACHE_PREFLIGHT:-1}" == "1" ]]; then
  CACHE_PREFLIGHT_RECEIPT="${RELOAD_LOG}.cache.json"
  if python3 "$PWD/scripts/local-build-cache-preflight.py" \
      --local-only --source-packages-dir "$CMDR_SOURCE_PACKAGES_DIR" --receipt "$CACHE_PREFLIGHT_RECEIPT"; then
    if python3 - "$CACHE_PREFLIGHT_RECEIPT" <<'PY'
import json
import sys
with open(sys.argv[1]) as stream:
    verified = json.load(stream).get("ghosttykit", {}).get("verified_install") is True
raise SystemExit(0 if verified else 1)
PY
    then
      export CMDR_GHOSTTYKIT_PREPROVISIONED=1
    fi
  else
    echo "==> Build cache preflight unavailable; using normal dependency setup."
  fi
fi

# CI can verify/download the xcframework before deciding whether Zig is needed.
# Fail closed if that caller assertion is inconsistent with the checkout.
if [[ "${CMDR_GHOSTTYKIT_PREPROVISIONED:-0}" == "1" ]]; then
  if [[ ! -d "$PWD/GhosttyKit.xcframework" ]]; then
    echo "error: CMDR_GHOSTTYKIT_PREPROVISIONED=1 but GhosttyKit.xcframework is missing" >&2
    exit 1
  fi
  echo "==> Reusing caller-provisioned GhosttyKit.xcframework"
else
  "$PWD/scripts/ensure-ghosttykit.sh"
fi

if should_skip_ghostty_cli_helper_zig_build; then
  export CMDR_SKIP_ZIG_BUILD=1
fi

XCODEBUILD_ARGS=(
  -project cmdr.xcodeproj
  -scheme cmdr
  -configuration "$BUILD_CONFIGURATION"
  -destination 'platform=macOS'
)
if [[ -n "$DERIVED_DATA" ]]; then
  XCODEBUILD_ARGS+=(-derivedDataPath "$DERIVED_DATA")
fi
if [[ -n "${CMDR_SOURCE_PACKAGES_DIR:-}" ]]; then
  mkdir -p "$CMDR_SOURCE_PACKAGES_DIR"
  XCODEBUILD_ARGS+=(-clonedSourcePackagesDirPath "$CMDR_SOURCE_PACKAGES_DIR")
fi
if [[ "${CMDR_DISABLE_AUTOMATIC_PACKAGE_RESOLUTION:-}" == "1" ]]; then
  XCODEBUILD_ARGS+=(-disableAutomaticPackageResolution)
fi
if [[ -z "$TAG" ]]; then
  XCODEBUILD_ARGS+=(
    INFOPLIST_KEY_CFBundleName="$APP_NAME"
    INFOPLIST_KEY_CFBundleDisplayName="$APP_NAME"
  )
fi
XCODEBUILD_ARGS+=(PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID")
if [[ "$BUILD_CONFIGURATION" == Release ]]; then
  XCODEBUILD_ARGS+=(CODE_SIGN_ENTITLEMENTS=)
fi
# The helper is assembled before Xcode emits the host's processed Info.plist.
# Pass the final tagged display name explicitly so its TCC entry matches the
# app the user is dogfooding instead of falling back to the untagged product.
XCODEBUILD_ARGS+=(CMDR_CUA_HELPER_DISPLAY_NAME="cmdr Computer Use")
if [[ "$PROD_AUTH" -eq 1 ]]; then
  XCODEBUILD_ARGS+=(-xcconfig "$SCRIPT_DIR/../config/IrohRelayPolicyProduction.xcconfig")
fi
# Scope the sidebar ExtensionKit point per build tag so concurrent dev builds (and
# their tagged sample extensions) don't share one point. The host bundle declares
# the point under Contents/Extensions, and Info.plist carries the same identifier.
if [[ -n "$TAG" ]]; then
  XCODEBUILD_ARGS+=(CMDR_SIDEBAR_EXTENSION_POINT_ID="${BUNDLE_ID}.cmdr.sidebar")
fi
# Forward explicit CMDR_SKIP_ZIG_BUILD to xcodebuild run script phases.
if [[ "${CMDR_SKIP_ZIG_BUILD:-}" == "1" ]]; then
  XCODEBUILD_ARGS+=(CMDR_SKIP_ZIG_BUILD=1)
fi
SWIFT_OTHER_FLAGS='$(inherited)'
if [[ "$SWIFT_FRONTEND_WORKAROUND" -eq 1 || "${CMDR_SWIFT_FRONTEND_WORKAROUND:-}" == "1" || "${CMDR_SWIFT_DISABLE_GLOBAL_ISEL:-}" == "1" ]]; then
  SWIFT_FRONTEND_WORKAROUND_EFFECTIVE=1
  echo "==> Swift frontend workaround enabled for this reload"
  XCODEBUILD_ARGS+=(SWIFT_ENABLE_BATCH_MODE=NO)
  XCODEBUILD_ARGS+=(DEBUG_INFORMATION_FORMAT=)
  XCODEBUILD_ARGS+=(GCC_GENERATE_DEBUGGING_SYMBOLS=NO)
  SWIFT_OTHER_FLAGS+=" -Xllvm -aarch64-enable-global-isel-at-O=-1"
else
  SWIFT_FRONTEND_WORKAROUND_EFFECTIVE=0
fi
if [[ "${CMDR_SWIFT_INCREMENTAL_DIAGNOSTICS:-0}" == "1" ]]; then
  SWIFT_INCREMENTAL_DIAGNOSTICS_EFFECTIVE=1
  echo "==> Swift incremental diagnostics enabled for this reload"
  # These Swift driver diagnostics report scheduling/rebuild decisions and job
  # lifecycle without changing the incremental dependency decision itself.
  SWIFT_OTHER_FLAGS+=" -v -driver-show-incremental -driver-show-job-lifecycle -driver-time-compilation"
  XCODEBUILD_ARGS+=(-showBuildTimingSummary)
else
  SWIFT_INCREMENTAL_DIAGNOSTICS_EFFECTIVE=0
fi
if reload_skips_app_module_emission "$(selected_xcode_version)"; then
  # A dev build runs the app; nothing imports its Swift module (only cmdrTests,
  # which reload never builds) and no Objective-C includes its generated header.
  # Xcode's integrated driver still emits the module in a separate job that
  # type-checks every declaration in the app. The standalone driver with
  # -no-emit-module-separately emits none, the same change #14364 made for
  # cmdrTests; the app's Debug configuration generates no Objective-C header.
  # Settings are per target, so packages and the CLI are unchanged. App edits
  # rebuild ~13 s faster on a 12-core runner. lldb's po/expr in app frames need
  # the module: set CMDR_RELOAD_APP_EMIT_MODULE=1 to emit it again. Xcode 26.2
  # and 26.3 emit it without being asked; see reload_skips_app_module_emission.
  # shellcheck disable=SC2016 # Xcode expands $(TARGET_NAME), not the shell
  XCODEBUILD_ARGS+=(
    'SWIFT_USE_INTEGRATED_DRIVER=$(CMDR_RELOAD_INTEGRATED_DRIVER_$(TARGET_NAME):default=YES)'
    CMDR_RELOAD_INTEGRATED_DRIVER_cmdr=NO
    'SWIFT_INSTALL_MODULE=$(CMDR_RELOAD_INSTALL_MODULE_$(TARGET_NAME):default=YES)'
    CMDR_RELOAD_INSTALL_MODULE_cmdr=NO
  )
  # shellcheck disable=SC2016
  SWIFT_OTHER_FLAGS+=' $(CMDR_RELOAD_SWIFT_FLAGS_$(TARGET_NAME))'
  XCODEBUILD_ARGS+=(CMDR_RELOAD_SWIFT_FLAGS_cmdr=-no-emit-module-separately)
fi
if [[ "$SWIFT_OTHER_FLAGS" != '$(inherited)' ]]; then
  XCODEBUILD_ARGS+=("OTHER_SWIFT_FLAGS=$SWIFT_OTHER_FLAGS")
fi
XCODEBUILD_ARGS+=(build)

if [[ -n "$BUILD_PRODUCTS_DEBUG_DIR" ]]; then
  mkdir -p "$BUILD_PRODUCTS_DEBUG_DIR"
  cleanup_incomplete_xcodebuild_outputs
  XCODEBUILD_CLEANED_OUTPUTS=0
fi

XCODEBUILD_LOCK_DIR="${TMPDIR:-/tmp}/cmdr-xcodebuild-$(id -u).locks"
XCODEBUILD_LOCK_CONCURRENCY="${CMDR_XCODEBUILD_LOCK_CONCURRENCY:-5}"
if ! is_positive_integer "$XCODEBUILD_LOCK_CONCURRENCY"; then
  echo "error: xcodebuild lock concurrency must be a positive integer" >&2
  exit 1
fi
XCODEBUILD_LOCK_WAIT_SECONDS="${CMDR_XCODEBUILD_LOCK_WAIT_SECONDS:-1800}"
if ! is_positive_integer "$XCODEBUILD_LOCK_WAIT_SECONDS"; then
  echo "error: xcodebuild lock wait timeout must be a positive integer" >&2
  exit 1
fi
# Xcode 26's SWBBuildService is a per-user singleton. Too many concurrent
# xcodebuild invocations can trample that daemon, so cap reload.sh builds at
# five per user while still allowing useful parallel tagged builds.
XCODEBUILD_STARTED=1
python3 -c '
import array
import fcntl
import os
import select
import signal
import socket
import sys

lock_dir = sys.argv[1]
concurrency = int(sys.argv[2])
wait_seconds = int(sys.argv[3])
command = sys.argv[4:]

try:
    os.makedirs(lock_dir, mode=0o700, exist_ok=True)
except OSError as exc:
    raise SystemExit(f"error: create lock dir: {exc}")

def open_slot(slot):
    lock_path = os.path.join(lock_dir, f"slot-{slot}.lock")
    try:
        fd = os.open(lock_path, os.O_CREAT | os.O_RDWR, 0o600)
    except OSError as exc:
        raise SystemExit(f"error: open lock slot: {exc}")

    try:
        os.set_inheritable(fd, True)
    except OSError as exc:
        os.close(fd)
        raise SystemExit(f"error: fcntl lock fd: {exc}")
    return fd, lock_path

def try_acquire_any_slot():
    for slot in range(1, concurrency + 1):
        fd, lock_path = open_slot(slot)
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            return fd, slot, lock_path
        except BlockingIOError:
            os.close(fd)
        except OSError as exc:
            os.close(fd)
            raise SystemExit(f"error: flock: {exc}")
    return None, None, None

def stop_waiters(children):
    for pid in children:
        try:
            os.kill(pid, signal.SIGTERM)
        except ProcessLookupError:
            pass
        except OSError:
            pass
    for pid in children:
        try:
            os.waitpid(pid, 0)
        except ChildProcessError:
            pass
        except OSError:
            pass

def wait_for_any_slot():
    parent_sock, child_sock = socket.socketpair()
    children = []
    try:
        for slot in range(1, concurrency + 1):
            pid = os.fork()
            if pid == 0:
                try:
                    parent_sock.close()
                    fd, _ = open_slot(slot)
                    fcntl.flock(fd, fcntl.LOCK_EX)
                    payload = array.array("i", [fd])
                    child_sock.sendmsg(
                        [f"{slot}".encode()],
                        [(socket.SOL_SOCKET, socket.SCM_RIGHTS, payload)],
                    )
                except BaseException:
                    os._exit(1)
                os._exit(0)
            children.append(pid)
        child_sock.close()

        ready, _, _ = select.select([parent_sock], [], [], wait_seconds)
        if not ready:
            raise SystemExit(
                f"error: timed out waiting for xcodebuild slot after {wait_seconds}s; "
                "check for stuck xcodebuild processes"
            )

        msg, ancdata, _, _ = parent_sock.recvmsg(
            16,
            socket.CMSG_LEN(array.array("i").itemsize),
        )
        received = array.array("i")
        for level, ctype, data in ancdata:
            if level == socket.SOL_SOCKET and ctype == socket.SCM_RIGHTS:
                received.frombytes(data[: array.array("i").itemsize])
        if not received:
            raise SystemExit("error: failed to receive xcodebuild lock slot")
        fd = received[0]
        os.set_inheritable(fd, True)
        try:
            slot = int(msg.decode())
        except ValueError:
            slot = 0
        lock_path = os.path.join(lock_dir, f"slot-{slot}.lock")
        return fd, slot, lock_path
    finally:
        stop_waiters(children)
        parent_sock.close()
        try:
            child_sock.close()
        except OSError:
            pass

fd, slot, lock_path = try_acquire_any_slot()
if fd is None:
    msg = (
        f"==> xcodebuild concurrency limit reached ({concurrency}); "
        "waiting for the next available slot...\n"
    )
    # reload.sh saves the original stderr on fd 4 before redirecting to the
    # log file. Surface the wait notice to the terminal so the user knows
    # they are queued, not hung. Fall back to stderr (the log) if fd 4 is
    # unavailable (e.g. when this script is run standalone).
    try:
        os.write(4, msg.encode())
    except OSError:
        sys.stderr.write(msg)
        sys.stderr.flush()
    fd, slot, lock_path = wait_for_any_slot()

try:
    os.execvp(command[0], command)
except OSError as exc:
    raise SystemExit(f"error: exec: {exc}")
' "$XCODEBUILD_LOCK_DIR" "$XCODEBUILD_LOCK_CONCURRENCY" "$XCODEBUILD_LOCK_WAIT_SECONDS" xcodebuild "${XCODEBUILD_ARGS[@]}"
sleep 0.2
if LC_ALL=C grep -q 'BUILD INTERRUPTED' "$RELOAD_LOG"; then
  echo "error: xcodebuild reported ** BUILD INTERRUPTED **; refusing to reuse DerivedData app artifacts" >&2
  exit 65
fi

FALLBACK_APP_NAME="$PRODUCT_APP_NAME"
SEARCH_APP_NAME="$APP_NAME"
APP_EXECUTABLE_NAME="$SEARCH_APP_NAME"
if [[ -n "$TAG" ]]; then
  SEARCH_APP_NAME="$PRODUCT_APP_NAME"
  APP_EXECUTABLE_NAME="$PRODUCT_APP_NAME"
fi
if [[ -n "$DERIVED_DATA" ]]; then
  APP_PATH="${DERIVED_DATA}/Build/Products/${BUILD_CONFIGURATION}/${SEARCH_APP_NAME}.app"
  if [[ ! -d "${APP_PATH}" && "$SEARCH_APP_NAME" != "$FALLBACK_APP_NAME" ]]; then
    APP_PATH="${DERIVED_DATA}/Build/Products/${BUILD_CONFIGURATION}/${FALLBACK_APP_NAME}.app"
    APP_EXECUTABLE_NAME="$FALLBACK_APP_NAME"
  fi
else
  APP_BINARY="$(
    find "$HOME/Library/Developer/Xcode/DerivedData" -path "*/Build/Products/${BUILD_CONFIGURATION}/${SEARCH_APP_NAME}.app/Contents/MacOS/${SEARCH_APP_NAME}" -print0 \
    | xargs -0 /usr/bin/stat -f "%m %N" 2>/dev/null \
    | sort -nr \
    | head -n 1 \
    | cut -d' ' -f2-
  )"
  if [[ -n "${APP_BINARY}" ]]; then
    APP_PATH="$(dirname "$(dirname "$(dirname "$APP_BINARY")")")"
  fi
  if [[ -z "${APP_PATH}" && "$SEARCH_APP_NAME" != "$FALLBACK_APP_NAME" ]]; then
    APP_BINARY="$(
      find "$HOME/Library/Developer/Xcode/DerivedData" -path "*/Build/Products/${BUILD_CONFIGURATION}/${FALLBACK_APP_NAME}.app/Contents/MacOS/${FALLBACK_APP_NAME}" -print0 \
      | xargs -0 /usr/bin/stat -f "%m %N" 2>/dev/null \
      | sort -nr \
      | head -n 1 \
      | cut -d' ' -f2-
    )"
    if [[ -n "${APP_BINARY}" ]]; then
      APP_PATH="$(dirname "$(dirname "$(dirname "$APP_BINARY")")")"
      APP_EXECUTABLE_NAME="$FALLBACK_APP_NAME"
    fi
  fi
fi
if [[ -z "${APP_PATH}" || ! -d "${APP_PATH}" ]]; then
  echo "${APP_NAME}.app not found in DerivedData" >&2
  exit 1
fi
validate_app_bundle "$APP_PATH" "$APP_EXECUTABLE_NAME"
XCODEBUILD_OUTPUT_VALID=1

if [[ "${SWIFT_INCREMENTAL_DIAGNOSTICS_EFFECTIVE:-0}" -eq 1 ]]; then
  incremental_receipt="${RELOAD_LOG}.incremental.json"
  if python3 "$SCRIPT_DIR/ci/swift_incremental_diagnostics.py" \
      --log "$RELOAD_LOG" --output "$incremental_receipt"; then
    echo "==> Swift incremental diagnostics: $incremental_receipt"
  else
    echo "==> Swift incremental diagnostics parser failed; raw evidence remains in $RELOAD_LOG" >&2
  fi
fi

if [[ "$BUILD_ONLY" -ne 1 && -n "${TAG_SLUG:-}" ]]; then
  TMP_COMPAT_DERIVED_LINK="/tmp/cmdr-${TAG_SLUG}"
  if [[ "$DERIVED_DATA" != "$TMP_COMPAT_DERIVED_LINK" ]]; then
    ABS_DERIVED_DATA="$(cd "$DERIVED_DATA" && pwd)"
    rm -rf "$TMP_COMPAT_DERIVED_LINK"
    ln -s "$ABS_DERIVED_DATA" "$TMP_COMPAT_DERIVED_LINK"
  fi
fi

if [[ -n "$TAG" && "$APP_NAME" != "$SEARCH_APP_NAME" ]]; then
  TAG_APP_FINAL_PATH="$(dirname "$APP_PATH")/${APP_NAME}.app"
  TAG_APP_STAGING_PATH="$(dirname "$APP_PATH")/.${APP_NAME}.reload-$$.app"
  rm -rf "$TAG_APP_STAGING_PATH"
  /bin/cp -cR "$APP_PATH" "$TAG_APP_STAGING_PATH"
  INFO_PLIST="$TAG_APP_STAGING_PATH/Contents/Info.plist"
  if [[ -f "$INFO_PLIST" ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleName $APP_NAME" "$INFO_PLIST" 2>/dev/null \
      || /usr/libexec/PlistBuddy -c "Add :CFBundleName string $APP_NAME" "$INFO_PLIST"
    /usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName $APP_NAME" "$INFO_PLIST" 2>/dev/null \
      || /usr/libexec/PlistBuddy -c "Add :CFBundleDisplayName string $APP_NAME" "$INFO_PLIST"
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID" "$INFO_PLIST" 2>/dev/null \
      || /usr/libexec/PlistBuddy -c "Add :CFBundleIdentifier string $BUNDLE_ID" "$INFO_PLIST"
    if [[ -n "${TAG_SLUG:-}" ]]; then
      APP_SUPPORT_DIR="$HOME/Library/Application Support/cmdr"
      CMDRD_SOCKET="${APP_SUPPORT_DIR}/cmdrd-dev-${TAG_SLUG}.sock"
      CMDR_SOCKET_PATH_VALUE="/tmp/cmdr-debug-${TAG_SLUG}.sock"
      CMDR_DEBUG_LOG="/tmp/cmdr-debug-${TAG_SLUG}.log"
      CMDR_AUTH_CALLBACK_SCHEME_VALUE="cmdr-dev-${TAG_SLUG}"
      if [[ "$BUILD_ONLY" -ne 1 ]]; then
        echo "$CMDR_DEBUG_LOG" > /tmp/cmdr-last-debug-log-path || true
      fi
      /usr/libexec/PlistBuddy -c "Add :LSEnvironment dict" "$INFO_PLIST" 2>/dev/null || true
      set_plist_url_scheme "$INFO_PLIST" "$CMDR_AUTH_CALLBACK_SCHEME_VALUE"
      set_plist_env "$INFO_PLIST" CMDR_BUNDLE_ID "$BUNDLE_ID"
      set_plist_env "$INFO_PLIST" CMDRD_UNIX_PATH "$CMDRD_SOCKET"
      set_plist_env "$INFO_PLIST" CMDR_SOCKET_PATH "$CMDR_SOCKET_PATH_VALUE"
      set_plist_env "$INFO_PLIST" CMDR_DEBUG_LOG "$CMDR_DEBUG_LOG"
      set_plist_env "$INFO_PLIST" CMDR_TAG "$TAG_SLUG"
      # Keep Cloud dogfood policy in the artifact so Finder and HQ cache
      # restores enable both gates on the Mac that actually launches it.
      # The app additionally requires a compiled Debug identity before using it.
      case "${CMDR_DEV_CLOUD_ENABLED:-1}" in
        0|1) ;;
        *) echo "error: CMDR_DEV_CLOUD_ENABLED must be 0 or 1" >&2; exit 1 ;;
      esac
      /usr/libexec/PlistBuddy -c 'Delete :CMDRCloudDogfoodEnabled' "$INFO_PLIST" 2>/dev/null || true
      /usr/libexec/PlistBuddy -c "Add :CMDRCloudDogfoodEnabled bool ${CMDR_DEV_CLOUD_ENABLED:-1}" "$INFO_PLIST"
      set_plist_env "$INFO_PLIST" CMDR_AUTH_CALLBACK_SCHEME "$CMDR_AUTH_CALLBACK_SCHEME_VALUE"
      set_plist_env "$INFO_PLIST" CMDR_SOCKET_ENABLE "1"
      set_plist_env "$INFO_PLIST" CMDR_SOCKET_MODE "allowAll"
      set_plist_env "$INFO_PLIST" CMDR_REMOTE_DAEMON_ALLOW_LOCAL_BUILD "1"
      set_plist_env "$INFO_PLIST" CMDRTERM_REPO_ROOT "$PWD"
      BUNDLED_APP_PATH="$TAG_APP_FINAL_PATH"
      if [[ "$BUILD_ONLY" -eq 1 ]]; then
        BUNDLED_APP_PATH="$TAG_APP_STAGING_PATH"
      fi
      set_plist_env "$INFO_PLIST" CMDR_BUNDLED_CLI_PATH "$BUNDLED_APP_PATH/Contents/Resources/bin/cmdr"
      set_plist_env "$INFO_PLIST" CMDR_SHELL_INTEGRATION_DIR "$BUNDLED_APP_PATH/Contents/Resources/shell-integration"
      set_plist_env "$INFO_PLIST" CMDR_PORT "$CMDR_DEV_PORT"
      set_plist_env "$INFO_PLIST" CMDR_PORT_END "$CMDR_DEV_PORT_END"
      set_plist_env "$INFO_PLIST" CMDR_PORT_RANGE "$CMDR_DEV_PORT_RANGE"
      set_plist_env "$INFO_PLIST" PORT "$CMDR_DEV_PORT"
      set_plist_env "$INFO_PLIST" CMDR_AUTH_WWW_ORIGIN "$CMDR_AUTH_WWW_ORIGIN_VALUE"
      set_plist_env "$INFO_PLIST" CMDR_WWW_ORIGIN "$CMDR_WWW_ORIGIN_VALUE"
      if [[ -n "${CMDR_DEV_BACKEND_URL:-}" ]]; then
        set_plist_env "$INFO_PLIST" CMDR_DEV_BACKEND_URL "$CMDR_DEV_BACKEND_URL"
        set_plist_env "$INFO_PLIST" CMDR_DEV_BACKEND_TRANSPORT direct
        set_plist_env "$INFO_PLIST" CMDR_DEV_BACKEND_TAILSCALE_HOST cmdr-dev-backend-1.tail137216.ts.net
      fi
      set_plist_env "$INFO_PLIST" CMDR_API_BASE_URL "$CMDR_DEV_API_BASE_URL_VALUE"
      set_plist_env "$INFO_PLIST" CMDR_VM_API_BASE_URL "$CMDR_DEV_API_BASE_URL_VALUE"
      set_plist_env "$INFO_PLIST" CMDR_IROH_BROKER_BASE_URL "$CMDR_IROH_BROKER_BASE_URL_VALUE"
      set_plist_env "$INFO_PLIST" CMDR_IROH_V2_ENVIRONMENT "$CMDR_IROH_V2_ENVIRONMENT_VALUE"
      set_plist_env "$INFO_PLIST" CMDR_IROH_V2_BASE_URL "$CMDR_IROH_V2_BASE_URL_VALUE"
      set_plist_env "$INFO_PLIST" CMDR_IROH_V2_FORCE_RELAY "$CMDR_IROH_V2_FORCE_RELAY_VALUE"
      if [[ "$PROD_AUTH" -eq 1 ]]; then
        set_plist_env "$INFO_PLIST" CMDR_AUTH_ENVIRONMENT production
      fi
      if [[ -n "$AUTH_CREDENTIALS_FILE" ]]; then
        set_plist_env "$INFO_PLIST" CMDR_AUTH_CREDENTIALS_FILE "$AUTH_CREDENTIALS_FILE"
      fi
      if [[ -n "$AUTH_PROFILE" ]]; then
        set_plist_env "$INFO_PLIST" CMDR_DEV_AUTH_PROFILE "$AUTH_PROFILE"
        set_plist_env "$INFO_PLIST" CMDR_DEV_AUTH_REPLACE_SESSION "1"
      fi
      if [[ "$BUILD_ONLY" -ne 1 && -S "$CMDRD_SOCKET" ]]; then
        for PID in $(lsof -t "$CMDRD_SOCKET" 2>/dev/null); do
          kill "$PID" 2>/dev/null || true
        done
        rm -f "$CMDRD_SOCKET"
      fi
    fi
  fi
  APP_PATH="$TAG_APP_STAGING_PATH"
fi

CLI_PATH="$(dirname "$APP_PATH")/cmdr"

# Build cmdrd and ensure helper binaries are present (needed for both launch and no-launch).
CMDRD_SRC="$PWD/cmdrd/zig-out/bin/cmdrd"
if [[ -d "$PWD/cmdrd" ]]; then
  (cd "$PWD/cmdrd" && zig build -Doptimize=ReleaseFast)
fi
if [[ -d "$PWD/ghostty" ]]; then
  BIN_DIR="$APP_PATH/Contents/Resources/bin"
  GHOSTTY_HELPER_DEST="$BIN_DIR/ghostty"
  if [[ -x "$GHOSTTY_HELPER_DEST" ]]; then
    echo "Preserving Xcode-built ghostty CLI helper at $GHOSTTY_HELPER_DEST"
  elif [[ "${CMDR_SKIP_ZIG_BUILD:-}" == "1" ]]; then
    echo "Skipping direct ghostty CLI helper zig build (CMDR_SKIP_ZIG_BUILD=1)"
  else
    mkdir -p "$BIN_DIR"
    "$PWD/scripts/build-ghostty-cli-helper.sh" --output "$GHOSTTY_HELPER_DEST"
  fi
fi
CMDR_CUA_HELPER_APP="$APP_PATH/Contents/Library/cmdr Computer Use.app"
if [[ -x "$CMDR_CUA_HELPER_APP/Contents/MacOS/cmdr-cua" ]]; then
  echo "Preserving Xcode-built cmdr Computer Use helper at $CMDR_CUA_HELPER_APP"
else
  "$PWD/scripts/build-cmdr-cua.sh" --output "$PWD/build/cmdr-cua/cmdr-cua" \
    --helper-app "$CMDR_CUA_HELPER_APP"
fi
if [[ -x "$CMDRD_SRC" ]]; then
  BIN_DIR="$APP_PATH/Contents/Resources/bin"
  mkdir -p "$BIN_DIR"
  cp "$CMDRD_SRC" "$BIN_DIR/cmdrd"
  chmod +x "$BIN_DIR/cmdrd"
fi
# The cmdr-tui client the Machines panel uses for cloud sessions ships inside the
# bundle like the Ghostty helper. Resolve its published inputs from this source
# history unless CMDR_TUI_CLIENT_MANIFEST_URL / CMDR_TUI_CLIENT_LOCAL overrides it.
# CMDR_SKIP_CMDR_TUI_CLIENT=1 preserves an existing copy for offline reloads.
if [[ "${CMDR_SKIP_CMDR_TUI_CLIENT:-}" == "1" && -x "$APP_PATH/Contents/Resources/bin/cmdr-tui" ]]; then
  echo "Preserving bundled cmdr-tui client (CMDR_SKIP_CMDR_TUI_CLIENT=1)"
else
  # Local Debug builds run on this Mac; fetch only its client slice. The
  # installer's universal default remains available to distribution workflows.
  cmdr_tui_install_args=(
    "$APP_PATH"
    --arch native
    --require-capability wireguard-hub
    --require-capability browser-proxy
  )
  if [[ -n "$CMDR_TUI_CLIENT_MANIFEST_URL_VALUE" ]]; then
    cmdr_tui_install_args+=(
      --manifest-url "$CMDR_TUI_CLIENT_MANIFEST_URL_VALUE"
    )
  elif [[ -z "${CMDR_TUI_CLIENT_MANIFEST_URL:-}" && -z "${CMDR_TUI_CLIENT_LOCAL:-}" ]]; then
    # Resolved before the build unless CMDR_SKIP_CMDR_TUI_CLIENT=1 deferred it.
    if [[ -z "$CMDR_TUI_CLIENT_COMMIT" ]]; then
      CMDR_TUI_CLIENT_COMMIT="$(resolve_cmdr_tui_client_commit)" || exit 1
    fi
    cmdr_tui_manifest_base="${CMDR_TUI_CLIENT_MANIFEST_BASE:-https://files.cmdr.com/cmdr-tui}"
    cmdr_tui_install_args+=(
      --manifest-url "${cmdr_tui_manifest_base%/}/$CMDR_TUI_CLIENT_COMMIT/manifest.json"
      --expected-commit "$CMDR_TUI_CLIENT_COMMIT"
    )
  fi
  # The installer verifies the published manifest's build-provenance attestation
  # through gh. A dev Mac without an authenticated gh is the one explicit
  # exception; the installer prints the unattested warning in that case.
  if ! command -v gh >/dev/null 2>&1 || ! gh auth token >/dev/null 2>&1; then
    cmdr_tui_install_args+=(--allow-unattested)
  fi
  "$PWD/scripts/install-cmdr-tui-client.sh" "${cmdr_tui_install_args[@]}"
fi
"$PWD/scripts/install-coderouter-client.sh" "$APP_PATH"
if command -v xattr >/dev/null 2>&1; then
  xattr -cr "$APP_PATH" || true
fi
if ! /usr/bin/codesign --force --sign "$SIGN_IDENTITY" --timestamp=none --generate-entitlement-der "$APP_PATH" >/dev/null 2>&1; then
  if [[ "${CMDR_ALLOW_UNSIGNED_DEV_APP:-}" == "1" ]]; then
    echo "warning: codesign failed for $APP_PATH; continuing because CMDR_ALLOW_UNSIGNED_DEV_APP=1" >&2
  else
    echo "error: codesign failed for $APP_PATH" >&2
    exit 1
  fi
fi

TAG_LAUNCHD_LABEL=""
TAG_LAUNCHD_DOMAIN=""
if [[ -n "${TAG_SLUG:-}" ]]; then
  TAG_LAUNCHD_LABEL="${BUNDLE_ID}.reload"
  TAG_LAUNCHD_DOMAIN="gui/$(id -u)"
fi

# Terminate the existing same-tag instance before replacing its bundle. The
# running process resolves SwiftPM resources through its app path; removing
# that path first can make Bundle.module trap during startup while the old
# process is still initializing.
if [[ -n "$TAG" && "$BUILD_ONLY" -ne 1 ]]; then
  /usr/bin/osascript -e "tell application id \"${BUNDLE_ID}\" to quit" >/dev/null 2>&1 || true
  sleep 0.3
  TAG_PROCESS_PATTERN="${APP_NAME}.app/Contents/MacOS/${PRODUCT_APP_NAME}"
  pkill -f "$TAG_PROCESS_PATTERN" || true
  for _ in {1..20}; do
    if ! pgrep -f "$TAG_PROCESS_PATTERN" >/dev/null 2>&1; then
      break
    fi
    sleep 0.1
  done
  # A startup process may not service its quit event yet. Do not replace the
  # resource-bearing bundle while it is still mapped; force only this tagged
  # executable after the bounded graceful window.
  pkill -KILL -f "$TAG_PROCESS_PATTERN" >/dev/null 2>&1 || true
  # Tagged --launch runs are handed off to launchd so they survive the terminal
  # or automation process that invoked reload.sh. Remove a still-registered
  # prior job before publishing the replacement bundle.
  /bin/launchctl bootout "$TAG_LAUNCHD_DOMAIN/$TAG_LAUNCHD_LABEL" >/dev/null 2>&1 || true
  /bin/launchctl remove "$TAG_LAUNCHD_LABEL" >/dev/null 2>&1 || true
fi

if [[ "$BUILD_ONLY" -eq 1 && -n "${TAG_APP_STAGING_PATH:-}" ]]; then
  # Keep the staged artifact separate from the running tagged app. This mode is
  # explicitly for compilation/validation and must not mutate the active bundle.
  APP_PATH="$TAG_APP_STAGING_PATH"
elif [[ -n "${TAG_APP_FINAL_PATH:-}" && -n "${TAG_APP_STAGING_PATH:-}" ]]; then
  rm -rf "$TAG_APP_FINAL_PATH"
  mv "$TAG_APP_STAGING_PATH" "$TAG_APP_FINAL_PATH"
  APP_PATH="$TAG_APP_FINAL_PATH"
fi
CLI_PATH="$APP_PATH/Contents/Resources/bin/cmdr"

if [[ "$BUILD_ONLY" -eq 1 ]]; then
  CAN_PUBLISH_RELOAD_STATE=0
  RELOAD_PUBLICATION_SKIP_REASON="build-only mode left the running tagged app and tag state unchanged"
elif [[ -n "$TAG" ]] && ! wait_for_tag_socket_lock_release "/tmp/cmdr-debug-${TAG_SLUG}.sock"; then
  CAN_PUBLISH_RELOAD_STATE=0
fi
if [[ "$CAN_PUBLISH_RELOAD_STATE" -eq 1 && -n "${TAG_SLUG:-}" ]]; then
  # A forced quit can release the flock without running the app's synchronous
  # cleanup hook. Re-run the liveness-gated cleanup after the process is gone,
  # and publish this reload's marker and pointer while the same tag lock is
  # still held. This closes the handoff window where a parallel reload could
  # publish state for a socket it does not own.
  RELOAD_PUBLISH_CLI_PATH=""
  if [[ "$NO_GLOBAL_CLI_LINKS" != "1" && -x "$CLI_PATH" ]]; then
    RELOAD_PUBLISH_CLI_PATH="$CLI_PATH"
  fi
  if ! cleanup_stale_tag_state \
      "$TAG_SLUG" \
      "/tmp/cmdr-debug-${TAG_SLUG}.sock" \
      "/tmp/cmdr-debug-${TAG_SLUG}.sock" \
      "$RELOAD_PUBLISH_CLI_PATH"; then
    # A replacement process may have reclaimed this tag while the old app was
    # terminating. Do not overwrite its discovery marker or ambient CLI pointer.
    CAN_PUBLISH_RELOAD_STATE=0
    RELOAD_PUBLICATION_SKIP_REASON="tag socket stayed live or its lock is owned by a replacement instance"
  fi
fi
if [[ "$CAN_PUBLISH_RELOAD_STATE" -eq 1 && "$NO_GLOBAL_CLI_LINKS" != "1" ]]; then
  # The pointer itself was published in the tag-lock transaction above. These
  # convenience links/shims do not participate in socket ownership and can be
  # updated after the transaction without changing discovery semantics.
  if ! publish_reload_cli_links "$CLI_PATH"; then
    CAN_PUBLISH_RELOAD_STATE=0
    RELOAD_PUBLICATION_SKIP_REASON="could not update the ambient CLI convenience links"
  fi
fi

if [[ "$LAUNCH" -eq 1 ]]; then
  if [[ -z "$TAG" ]]; then
    # Non-tag mode: kill any running instance (across any DerivedData path) to avoid socket conflicts.
    /usr/bin/osascript -e "tell application id \"${BUNDLE_ID}\" to quit" >/dev/null 2>&1 || true
    sleep 0.3
    pkill -f "/${BASE_APP_NAME}.app/Contents/MacOS/${BASE_APP_NAME}" || true
    sleep 0.3
  fi

  # Avoid inheriting cmdr/ghostty environment variables from the terminal that
  # runs this script (often inside another cmdr instance), which can cause
  # socket and resource-path conflicts.
  OPEN_CLEAN_ENV=(
    env
    -u CMDR_SOCKET
    -u CMDR_SOCKET_PASSWORD
    -u CMDR_SOCKET_PATH
    -u CMDR_WORKSPACE_ID
    -u CMDR_SURFACE_ID
    -u CMDR_TAB_ID
    -u CMDR_PANEL_ID
    -u CMDRD_UNIX_PATH
    -u CMDR_TAG
    -u CMDR_DEBUG_LOG
    -u CMDR_BUNDLE_ID
    -u CMDR_BUNDLED_CLI_PATH
    -u CMDR_SHELL_INTEGRATION
    -u CMDR_SHELL_INTEGRATION_DIR
    -u CMDR_LOAD_GHOSTTY_ZSH_INTEGRATION
    -u CMDR_AUTH_ENVIRONMENT
    -u CMDR_STACK_PROJECT_ID
    -u CMDR_STACK_PUBLISHABLE_CLIENT_KEY
    -u CMDR_AUTH_CREDENTIALS_FILE
    -u CMDR_DEV_AUTH_PROFILE
    -u CMDR_DEV_AUTH_REPLACE_SESSION
    -u CMDR_DOGFOOD_STACK_EMAIL
    -u CMDR_DOGFOOD_STACK_PASSWORD
    -u CMDR_UITEST_STACK_EMAIL
    -u CMDR_UITEST_STACK_PASSWORD
    -u GHOSTTY_BIN_DIR
    -u GHOSTTY_RESOURCES_DIR
    -u GHOSTTY_SHELL_FEATURES
    -u GHOSTTY_SURFACE_ID
    # Dev shells (including CI/Codex) often force-disable paging by exporting these.
    # Don't leak that into cmdr, otherwise `git diff` won't page even with PAGER=less.
    -u GIT_PAGER
    -u GH_PAGER
    -u TERMINFO
    -u XDG_DATA_DIRS
  )

  # DEBUG dogfood auto-sign-in needs no env injection here: the in-app resolver
  # reads ~/.secrets/cmdrterm-dev.env (then ~/.secrets/cmdr.env) directly on
  # launch, which fires for every launch method including Finder / the CMDR Tag
  # Opener that this script's TAG_LAUNCH_ENV never reaches. Exporting the Stack
  # password into the long-lived GUI process environment would leak it to every
  # child terminal/CLI it spawns, for zero added coverage, so we deliberately do
  # not set CMDR_UITEST_STACK_* here.
  LAUNCH_AUTH_CALLBACK_SCHEME="cmdr-dev"
  if [[ -n "${TAG_SLUG:-}" ]]; then
    LAUNCH_AUTH_CALLBACK_SCHEME="cmdr-dev-${TAG_SLUG}"
  fi
  TAG_LAUNCH_ENV=(
    CMDR_TAG="${TAG_SLUG:-}"
    CMDR_BUNDLE_ID="$BUNDLE_ID"
    CMDR_AUTH_CALLBACK_SCHEME="$LAUNCH_AUTH_CALLBACK_SCHEME"
    CMDR_SOCKET_ENABLE=1
    CMDR_SOCKET_MODE=allowAll
    CMDR_DEBUG_LOG="$CMDR_DEBUG_LOG"
    CMDR_REMOTE_DAEMON_ALLOW_LOCAL_BUILD=1
    CMDRTERM_REPO_ROOT="$PWD"
    CMDR_BUNDLED_CLI_PATH="$CLI_PATH"
    CMDR_SHELL_INTEGRATION_DIR="$APP_PATH/Contents/Resources/shell-integration"
    CMDR_PORT="$CMDR_DEV_PORT"
    CMDR_PORT_END="$CMDR_DEV_PORT_END"
    CMDR_PORT_RANGE="$CMDR_DEV_PORT_RANGE"
    PORT="$CMDR_DEV_PORT"
    CMDR_AUTH_WWW_ORIGIN="$CMDR_AUTH_WWW_ORIGIN_VALUE"
    CMDR_WWW_ORIGIN="$CMDR_WWW_ORIGIN_VALUE"
    CMDR_API_BASE_URL="$CMDR_DEV_API_BASE_URL_VALUE"
    CMDR_VM_API_BASE_URL="$CMDR_DEV_API_BASE_URL_VALUE"
    CMDR_IROH_BROKER_BASE_URL="$CMDR_IROH_BROKER_BASE_URL_VALUE"
    CMDR_IROH_V2_ENVIRONMENT="$CMDR_IROH_V2_ENVIRONMENT_VALUE"
    CMDR_IROH_V2_BASE_URL="$CMDR_IROH_V2_BASE_URL_VALUE"
    CMDR_IROH_V2_FORCE_RELAY="$CMDR_IROH_V2_FORCE_RELAY_VALUE"
  )
  if [[ "$PROD_AUTH" -eq 1 ]]; then
    TAG_LAUNCH_ENV+=(CMDR_AUTH_ENVIRONMENT=production)
  fi
  if [[ -n "$AUTH_CREDENTIALS_FILE" ]]; then
    TAG_LAUNCH_ENV+=(CMDR_AUTH_CREDENTIALS_FILE="$AUTH_CREDENTIALS_FILE")
  fi
  if [[ -n "$AUTH_PROFILE" ]]; then
    TAG_LAUNCH_ENV+=(
      CMDR_DEV_AUTH_PROFILE="$AUTH_PROFILE"
      CMDR_DEV_AUTH_REPLACE_SESSION=1
    )
  fi

  LAUNCH_CMD=()
  LAUNCH_RETRY_CMD=()
  if [[ -n "${TAG_SLUG:-}" ]]; then
    # Launch tagged apps through an explicit one-shot launchd job. `launchctl
    # submit` infers KeepAlive for app executables, which relaunches the app after
    # the user chooses Quit. A loaded plist with KeepAlive=false still survives
    # the invoking terminal/automation process, while a normal exit stays exited.
    # It also avoids LaunchServices reusing stale LSEnvironment values.
    APP_EXECUTABLE="$APP_PATH/Contents/MacOS/${PRODUCT_APP_NAME}"
    if [[ ! -x "$APP_EXECUTABLE" ]]; then
      echo "error: tagged app executable not found: $APP_EXECUTABLE" >&2
      exit 1
    fi
    CMDR_TAG_LAUNCH_LOG_DIRECTORY="$(mktemp -d "${TMPDIR:-/tmp}/cmdr-launch-${TAG_SLUG}.XXXXXX")"
    chmod 0700 "$CMDR_TAG_LAUNCH_LOG_DIRECTORY"
    TAG_LAUNCH_LOG="$CMDR_TAG_LAUNCH_LOG_DIRECTORY/launch.out"
    (umask 077 && : > "$TAG_LAUNCH_LOG")
    chmod 0600 "$TAG_LAUNCH_LOG"
    if [[ -n "${CMDR_SOCKET_PATH_VALUE:-}" ]]; then
      TAG_LAUNCH_ENV+=(
        CMDR_SOCKET_PATH="$CMDR_SOCKET_PATH_VALUE"
        CMDRD_UNIX_PATH="$CMDRD_SOCKET"
      )
    fi
    TAG_LAUNCH_PLIST="$CMDR_TAG_LAUNCH_LOG_DIRECTORY/$TAG_LAUNCHD_LABEL.plist"
    /usr/bin/plutil -create xml1 "$TAG_LAUNCH_PLIST"
    /usr/bin/plutil -insert Label -string "$TAG_LAUNCHD_LABEL" "$TAG_LAUNCH_PLIST"
    # A launchd job inherits the GUI domain environment even when the plist has
    # its own EnvironmentVariables dictionary. That domain can contain stale
    # test/socket overrides from another dev session. Run through `env -i` so
    # the app receives only the ordinary user context and this tag's explicit
    # values; `env` execs the app in place, so launchd still tracks its lifetime.
    TAG_LAUNCH_PROGRAM_ARGUMENTS=(
      /usr/bin/env
      -i
      HOME="${HOME:-/Users/$(id -un)}"
      USER="$(id -un)"
      LOGNAME="$(id -un)"
      SHELL="${SHELL:-/bin/zsh}"
      PATH="/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
      TMPDIR="${TMPDIR:-/tmp}"
    )
    if [[ -n "${SSH_AUTH_SOCK:-}" ]]; then
      TAG_LAUNCH_PROGRAM_ARGUMENTS+=(SSH_AUTH_SOCK="$SSH_AUTH_SOCK")
    fi
    TAG_LAUNCH_PROGRAM_ARGUMENTS+=("${TAG_LAUNCH_ENV[@]}" "$APP_EXECUTABLE")
    /usr/bin/plutil -insert ProgramArguments -array "$TAG_LAUNCH_PLIST"
    for TAG_LAUNCH_ARGUMENT_INDEX in "${!TAG_LAUNCH_PROGRAM_ARGUMENTS[@]}"; do
      /usr/bin/plutil -insert "ProgramArguments.$TAG_LAUNCH_ARGUMENT_INDEX" \
        -string "${TAG_LAUNCH_PROGRAM_ARGUMENTS[$TAG_LAUNCH_ARGUMENT_INDEX]}" \
        "$TAG_LAUNCH_PLIST"
    done
    /usr/bin/plutil -insert RunAtLoad -bool true "$TAG_LAUNCH_PLIST"
    /usr/bin/plutil -insert KeepAlive -bool false "$TAG_LAUNCH_PLIST"
    /usr/bin/plutil -insert ProcessType -string Interactive "$TAG_LAUNCH_PLIST"
    /usr/bin/plutil -insert StandardOutPath -string "$TAG_LAUNCH_LOG" "$TAG_LAUNCH_PLIST"
    /usr/bin/plutil -insert StandardErrorPath -string "$TAG_LAUNCH_LOG" "$TAG_LAUNCH_PLIST"
    chmod 0600 "$TAG_LAUNCH_PLIST"
    if ! /bin/launchctl bootstrap "$TAG_LAUNCHD_DOMAIN" "$TAG_LAUNCH_PLIST"; then
      echo "error: failed to bootstrap one-shot tagged launch job: $TAG_LAUNCHD_LABEL" >&2
      exit 1
    fi
  else
    echo "/tmp/cmdr-debug.sock" > /tmp/cmdr-last-socket-path || true
    echo "/tmp/cmdr-debug.log" > /tmp/cmdr-last-debug-log-path || true
    if [[ -n "${CMDR_SOCKET_PATH_VALUE:-}" ]]; then
      # Ensure explicit socket paths win even if the caller has CMDR_* overrides.
      LAUNCH_CMD=("${OPEN_CLEAN_ENV[@]}" "${TAG_LAUNCH_ENV[@]}" CMDR_SOCKET_PATH="$CMDR_SOCKET_PATH_VALUE" CMDRD_UNIX_PATH="$CMDRD_SOCKET" open -g "$APP_PATH")
      LAUNCH_RETRY_CMD=("${OPEN_CLEAN_ENV[@]}" "${TAG_LAUNCH_ENV[@]}" CMDR_SOCKET_PATH="$CMDR_SOCKET_PATH_VALUE" CMDRD_UNIX_PATH="$CMDRD_SOCKET" open -n -g "$APP_PATH")
    else
      LAUNCH_CMD=("${OPEN_CLEAN_ENV[@]}" "${TAG_LAUNCH_ENV[@]}" open -g "$APP_PATH")
      LAUNCH_RETRY_CMD=("${OPEN_CLEAN_ENV[@]}" "${TAG_LAUNCH_ENV[@]}" open -n -g "$APP_PATH")
    fi
  fi

  if [[ "${#LAUNCH_CMD[@]}" -gt 0 ]] && ! "${LAUNCH_CMD[@]}"; then
    echo "warning: open -g failed; retrying launch with open -n -g" >&2
    "${LAUNCH_RETRY_CMD[@]}"
  fi

  # Safety: ensure only one instance is running.
  sleep 0.2
  # macOS ships Bash 3.2 without mapfile/readarray; pgrep emits one PID per line.
  # shellcheck disable=SC2207
  PIDS=($(pgrep -f "${APP_PATH}/Contents/MacOS/" || true))
  if [[ -n "${TAG_SLUG:-}" && "${#PIDS[@]}" -eq 0 ]]; then
    echo "error: tagged app exited immediately after launch" >&2
    if [[ -n "${TAG_LAUNCH_LOG:-}" && -f "$TAG_LAUNCH_LOG" ]]; then
      echo "Launch log: $TAG_LAUNCH_LOG" >&2
      tail -n 80 "$TAG_LAUNCH_LOG" >&2 || true
    fi
    exit 1
  fi
  if [[ "${#PIDS[@]}" -gt 1 ]]; then
    NEWEST_PID=""
    NEWEST_AGE=999999
    for PID in "${PIDS[@]}"; do
      AGE="$(ps -o etimes= -p "$PID" | tr -d ' ')"
      if [[ -n "$AGE" && "$AGE" -lt "$NEWEST_AGE" ]]; then
        NEWEST_AGE="$AGE"
        NEWEST_PID="$PID"
      fi
    done
    for PID in "${PIDS[@]}"; do
      if [[ "$PID" != "$NEWEST_PID" ]]; then
        kill "$PID" 2>/dev/null || true
      fi
    done
  fi
  if [[ -n "${TAG_SLUG:-}" && -n "${CMDR_SOCKET_PATH_VALUE:-}" ]]; then
    SOCKET_READY=0
    for _ in {1..80}; do
      if [[ -S "$CMDR_SOCKET_PATH_VALUE" ]]; then
        SOCKET_READY=1
        break
      fi
      if ! pgrep -f "${APP_PATH}/Contents/MacOS/" >/dev/null 2>&1; then
        break
      fi
      sleep 0.1
    done
    if [[ "$SOCKET_READY" -ne 1 ]]; then
      echo "error: tagged app did not create socket: $CMDR_SOCKET_PATH_VALUE" >&2
      if [[ -n "${TAG_LAUNCH_LOG:-}" && -f "$TAG_LAUNCH_LOG" ]]; then
        echo "Launch log: $TAG_LAUNCH_LOG" >&2
        tail -n 80 "$TAG_LAUNCH_LOG" >&2 || true
      fi
      exit 1
    fi
  fi
fi

# The user-facing summary (success line, App path, CLI path/helpers, rehash
# hint, "pass --launch") is printed by the reload_finalize EXIT trap. The
# tag-cleanup reminder still runs here, but its output goes to $RELOAD_LOG
# (visible by tail -f or by inspecting the log path printed in the summary).
if [[ -n "${TAG_SLUG:-}" ]]; then
  print_tag_cleanup_reminder "$TAG_SLUG" "$DERIVED_DATA"
fi
