#!/bin/bash
# apply.sh: config-driven application of the Docker-page optimizations.
#
# Invoked:
#   * at plugin install / every boot  (via the .plg <FILE Run>)
#   * after Settings -> Apply          (via the page's #command)
# Reads /boot/config/plugins/docker.page.speedup/docker.page.speedup.cfg (which
# update.php has already written before calling us) and makes the live webGUI
# match it. Idempotent and fully reversible. Every change is built and checked on
# a side copy first, so a live file is only ever replaced by a complete one.
. /usr/local/emhttp/plugins/docker.page.speedup/common.sh || exit 1
if ! take_lock; then say "another run is still busy; nothing changed"; exit 1; fi
# Waited behind a removal: the plugin is gone, so leave the stock files alone.
[ -f "$DIR/apply.sh" ] || exit 0
failed=0

# --- read config (fall back to sane defaults) ------------------------------
TEMPLATE_CACHE=1
STATS_INTERVAL=5
if [ -f "$CFG" ]; then
  v=$(grep -E '^TEMPLATE_CACHE=' "$CFG" | head -1 | cut -d'"' -f2); [ -n "$v" ] && TEMPLATE_CACHE="$v"
  v=$(grep -E '^STATS_INTERVAL='  "$CFG" | head -1 | cut -d'"' -f2); [ -n "$v" ] && STATS_INTERVAL="$v"
fi
case "$STATS_INTERVAL" in ''|*[!0-9]*) STATS_INTERVAL=5;; esac
[ "$STATS_INTERVAL" -lt 1 ]  && STATS_INTERVAL=1
[ "$STATS_INTERVAL" -gt 60 ] && STATS_INTERVAL=60

# --- 1) DockerClient.php template-read caching (page-load speedup) ----------
if [ -f "$DC" ]; then
  if [ "$TEMPLATE_CACHE" = "1" ]; then
    if ! grep -q 'templatesCache' "$DC"; then
      if patch_file "$DC" "$DCBAK" dockerclient_speedup.php; then
        say "template cache ON (Unraid $(grep -oP 'version="\K[^"]+' /etc/unraid-version 2>/dev/null))"
      else
        [ $? -eq 1 ] || failed=1
        say "template cache not applied: $WHY; left it stock"
      fi
    fi
  elif grep -q 'templatesCache' "$DC"; then
    if restore "$DC" "$DCBAK"; then say "template cache OFF"; else failed=1; fi
  fi
fi

# --- 2) docker_load live-stats refresh interval (CPU/GPU load) --------------
# The stock nchan pusher runs `docker stats` on every container every 1s while
# the Docker page is open, forcing a full table repaint each second (heavy on
# CPU and on the browser GPU). Always start from stock, so it's re-configurable.
if [ -f "$DL" ]; then
  new="$DL.dpspeedup.new"
  if { if is_stock "$DL" "$DL"; then place "$DL" "$DLBAK"; else usable "$DL" "$DLBAK"; fi; } \
     && place "$DLBAK" "$new" \
     && { [ "$STATS_INTERVAL" -eq 1 ] || sed -i "s/sleep(1);/sleep(${STATS_INTERVAL});/" "$new"; } \
     && [ -s "$new" ] && mv -fT "$new" "$DL"; then
    if [ "$STATS_INTERVAL" -gt 1 ]; then say "docker stats refresh = ${STATS_INTERVAL}s"; else say "docker stats refresh = 1s (stock)"; fi
    respawn_pusher
  else
    rm -f "$new"; failed=1; say "docker stats refresh not changed: no usable stock copy of docker_load, or it could not be written"
  fi
fi

# --- 3) DockerContainers.page live-stats lookups (browser CPU load) ----------
# Stock searches the whole page twice per container on every stats refresh. The
# patch searches it once per refresh. Same labels, same values, no setting.
page_failed=0
if [ -f "$PG" ] && ! grep -q 'dpsLabels' "$PG"; then
  patch_file "$PG" "$PGBAK" dockerpage_speedup.php; rc=$?
  if [ $rc -eq 0 ]; then
    say "single-pass live stats ON"
  else
    [ $rc -eq 1 ] || { page_failed=1; failed=1; }
    say "single-pass live stats not applied: $WHY; left it stock"
  fi
fi

# Boot hardening. If a patch was asked for but is not present when we finish,
# retry once after the system settles. DPS_RETRY stops it looping. The waiting
# retry must not hold the lock (9>&-).
cache_missing=0
[ "$TEMPLATE_CACHE" = "1" ] && ! grep -q 'templatesCache' "$DC" 2>/dev/null && cache_missing=1
if [ "${DPS_RETRY:-0}" != "1" ] && [ "$cache_missing$page_failed" != "00" ]; then
  say "a patch was not applied on this pass; retrying in 90s"
  nohup bash -c "sleep 90; DPS_RETRY=1 bash '$DIR/apply.sh'" >/dev/null 2>&1 9>&- &
fi
exit $failed
