#!/bin/bash
# unpatch.sh: revert every live patch to stock (called on plugin removal). Exits nonzero if any file
# could not be put back, so that Unraid keeps the plugin and the removal can be repeated.
. /usr/local/emhttp/plugins/docker.page.speedup/common.sh || exit 1
if ! take_lock; then
  say "removal stopped: another run is still busy"
  echo "Another run is still busy. Nothing was removed; please try again."; exit 1
fi

failed=0
restore "$DC" "$DCBAK" || failed=1
restore "$DL" "$DLBAK" || failed=1
restore "$PG" "$PGBAK" || failed=1
respawn_pusher
if [ $failed -ne 0 ]; then
  echo "A stock Docker page file could not be put back, so the plugin stays installed."
  echo "Restart the server and remove it again. Details are in the syslog (docker-page-speedup)."; exit 1
fi
# Still holding the lock: an Apply that waits behind this sees that the plugin is gone and stops.
rm -f "$DIR/apply.sh"
exit 0
