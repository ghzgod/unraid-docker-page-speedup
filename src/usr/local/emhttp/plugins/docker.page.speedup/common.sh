#!/bin/bash
# common.sh: shared by apply.sh and unpatch.sh. Defines names and functions only; running it does nothing.
TAG="docker-page-speedup"
DIR="/usr/local/emhttp/plugins/docker.page.speedup"
CFG="/boot/config/plugins/docker.page.speedup/docker.page.speedup.cfg"
LOCK="/var/run/docker-page-speedup.lock"
DC="/usr/local/emhttp/plugins/dynamix.docker.manager/include/DockerClient.php"
DCBAK="$DC.dpspeedup.orig"
DL="/usr/local/emhttp/plugins/dynamix.docker.manager/nchan/docker_load"
DLBAK="$DL.dpspeedup.orig"
PG="/usr/local/emhttp/plugins/dynamix.docker.manager/DockerContainers.page"
PGBAK="$PG.dpspeedup.orig"

say() { logger -t "$TAG" "$1"; }

# One run at a time: install, Settings -> Apply, the boot retry and removal can overlap.
take_lock() { exec 9>"$LOCK" && flock -w 60 9; }

# place FROM TO: make TO an exact copy of FROM in one step. TO is either the old file or the complete
# new one, never half written, and stays untouched if anything fails. (-T: a folder in the way is an error.)
place() {
  local tmp="$2.dpspeedup.tmp"
  if [ -s "$1" ] && cp -pf "$1" "$tmp" && cmp -s "$1" "$tmp" && mv -fT "$tmp" "$2"; then return 0; fi
  rm -f "$tmp"; return 1
}

# is_stock LIVE FILE: does FILE hold none of our changes? LIVE says which of the three files it is.
is_stock() {
  case "$1" in
    "$DC") ! grep -q 'templatesCache' "$2" ;;
    "$PG") ! grep -q 'dpsLabels' "$2" ;;
    "$DL") grep -q 'sleep(1);' "$2" ;;
  esac
}

# usable LIVE BACKUP: is BACKUP a complete stock file? It must parse, hold none of our changes and end
# like the live file does, since no patch touches the ending. A cut-off copy fails this.
ending() { tail -n 3 "$1" | sed 's/sleep([0-9]*)/sleep()/'; }
usable() {
  [ -f "$2" ] && [ -s "$2" ] && is_stock "$1" "$2" && php -l "$2" >/dev/null 2>&1 \
    && [ "$(ending "$1")" = "$(ending "$2")" ]
}

# restore FILE BACKUP: put the stock file back. The backup is removed only once that worked.
restore() {
  [ -f "$1" ] || return 0
  if ! is_stock "$1" "$1"; then
    if ! usable "$1" "$2"; then say "could not restore stock $(basename "$1"): no usable backup. A server restart restores it"; return 1; fi
    if ! place "$2" "$1"; then say "could not restore stock $(basename "$1"); the backup is kept at $2"; return 1; fi
    say "restored stock $(basename "$1")"
  fi
  rm -f "$2"
}

# patch_file FILE BACKUP PATCHER: patch and check a side copy, save the stock file, then swap the copy in.
# Returns 0 patched, 1 not the code the patch expects, 2 failed. FILE stays stock on 1 and 2; WHY says why.
patch_file() {
  local new="$1.dpspeedup.new" name rc; name="$(basename "$1")"; WHY=""
  if ! place "$1" "$new"; then WHY="could not copy $name"; return 2; fi
  php "$DIR/$3" "$new" >/dev/null 2>&1; rc=$?
  if [ $rc -eq 1 ]; then WHY="this Unraid version's $name is not the code the patch expects"
  elif [ $rc -ne 0 ]; then WHY="the patch step could not read or write its copy of $name (exit $rc)"; rc=2
  elif ! php -l "$new" >/dev/null 2>&1; then WHY="the patched $name failed php -l"; rc=2
  elif ! place "$1" "$2"; then WHY="could not save a backup of $name"; rc=2
  elif ! mv -fT "$new" "$1"; then WHY="could not put the patched $name in place"; rc=2
  fi
  rm -f "$new"; return $rc
}

# Respawn the running stats pusher (if the page is open) so a new interval takes effect now.
# Only kill the real pusher (a php process running the script), never a shell that merely
# references the path (matched by cmdline). Check the actual exe.
respawn_pusher() {
  local p
  for p in $(pgrep -f "nchan/docker_load" 2>/dev/null); do
    [ "$p" = "$$" ] && continue
    case "$(readlink -f "/proc/$p/exe" 2>/dev/null)" in */php*) kill "$p" 2>/dev/null;; esac
  done
}
