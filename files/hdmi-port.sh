#!/bin/sh
# Print which HDMI port of a Raspberry Pi 4/5 has a display connected,
# and which output PipeWire currently uses as its default.

for conn in /sys/class/drm/card*-HDMI-A-*; do
    [ -e "$conn/status" ] || continue
    port=$(( ${conn##*-HDMI-A-} - 1 ))
    status=$(cat "$conn/status")
    line="HDMI$port (${conn##*/}): $status"
    if [ "$status" = connected ]; then
        # the ELD keeps the last monitor name after unplugging, so only read it for connected ports
        eld=$(ls /proc/asound/vc4hdmi$port/eld* 2>/dev/null | head -n 1)
        [ -n "$eld" ] && name=$(sed -n 's/^monitor_name[[:space:]]*//p' "$eld")
        [ -n "$name" ] && line="$line, monitor: $name"
        line="$line, ALSA card: vc4hdmi$port"
    fi
    echo "$line"
done

if command -v wpctl >/dev/null; then
    export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    path=$(wpctl inspect @DEFAULT_AUDIO_SINK@ 2>/dev/null | sed -n 's/.*api\.alsa\.path = "\(.*\)"/\1/p')
    case "$path" in
        hdmi:*) echo "PipeWire default output: HDMI${path#hdmi:} ($path)" ;;
        "")     echo "PipeWire default output: unknown (PipeWire not running for this user?)" ;;
        *)      echo "PipeWire default output: $path (not HDMI)" ;;
    esac
fi
