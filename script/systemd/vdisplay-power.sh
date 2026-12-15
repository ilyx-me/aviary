#!/bin/sh
# display-power on|off — power the DRM connector up or down
printf '%s' "$2" > /sys/class/drm/card1-$1/status
sleep 3
