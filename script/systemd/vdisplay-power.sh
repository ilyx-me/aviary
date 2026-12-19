#!/bin/sh

shopt -s nullglob
conns=(/sys/class/drm/card?-$1)

if (( ${#conns[@]} == 0 )); then
    echo "ERROR: HDMI-A-1 connector not found" >&2
    exit 1
elif (( ${#conns[@]} > 1 )); then
    echo "WARNING: multiple connectors matched, using first" >&2
fi

# Power on/off the virtual display
conn="${conns[0]}"
printf '%s' "$2" > "$conn/status"

# If on, wait for compositor to enable display
if [ "$2" = "on" ]; then

    timeout=5
    i=0
    while [ "$(cat "$conn/enabled" 2>/dev/null)" != "enabled" ]; do
        i=$((i + 1))
        [ "$i" -ge "$timeout" ] && { echo "connector still disabled after ${timeout}s" >&2; exit 1; }
        sleep 1
    done
    echo "connector enabled after ${i}s"
fi
