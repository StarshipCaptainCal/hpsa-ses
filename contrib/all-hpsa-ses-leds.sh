#!/bin/sh
# ZFS event daemon (ZED) hook: after any disk or pool state change, make the
# enclosure's fault lights match ZFS. Install as /etc/zfs/zed.d/all-hpsa-ses-leds.sh
case "$ZEVENT_SUBCLASS" in
  statechange|vdev_remove|vdev_attach|vdev_clear|vdev_online|vdev_spare|resilver_finish|config_sync|io|checksum) ;;
  *) exit 0 ;;
esac
/usr/local/sbin/hpsa-ses leds 2>&1 | logger -t hpsa-ses
exit 0
