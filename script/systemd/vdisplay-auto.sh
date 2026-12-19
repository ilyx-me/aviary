#!/bin/sh

displayState="on"
for p in /sys/class/drm/*/status; do
    con=''${p%/status}
    displayOut=''${con#*/card?-}
    if [[ "$displayOut" == "$1" ]]; then
        continue
    fi

    if [[ "$(cat $p)" == "connected" ]]; then
        displayState="off"
    fi
done

echo "Turning virtual display $displayState"
systemctl start vdisplay-power@$displayState.service
