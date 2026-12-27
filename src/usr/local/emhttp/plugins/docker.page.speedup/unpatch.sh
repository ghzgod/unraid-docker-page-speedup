#!/bin/bash
# unpatch.sh: revert every live patch to stock (called on plugin removal).
. /usr/local/emhttp/plugins/docker.page.speedup/common.sh || exit 1
take_lock || say "another run is still busy; restoring the stock files anyway"

[ -f "$DCBAK" ] && restore "$DC" "$DCBAK" && say "restored stock DockerClient.php"
[ -f "$DLBAK" ] && restore "$DL" "$DLBAK" && say "restored stock docker_load"
[ -f "$PGBAK" ] && restore "$PG" "$PGBAK" && say "restored stock DockerContainers.page"
respawn_pusher
exit 0
