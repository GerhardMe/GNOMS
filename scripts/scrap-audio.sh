#!/usr/bin/env bash
# Silence / un-silence a program sent to the awesome "scrap" tag.
#   scrap-audio.sh mute   <pid>  -> pause its MPRIS players + mute its audio streams
#   scrap-audio.sh unmute <pid>  -> unmute its audio streams (playback stays paused)
# Matches the window's PID and all its child processes, since browsers play
# audio from helper processes (Chromium audio service, Firefox content procs).

ACTION=$1
ROOT_PID=$2

if [[ -z "$ACTION" || -z "$ROOT_PID" ]]; then
    echo "Usage: $0 [mute|unmute] <pid>"
    exit 1
fi

# PID + all descendants
PIDS=("$ROOT_PID")
queue=("$ROOT_PID")
while ((${#queue[@]})); do
    parent=${queue[0]}
    queue=("${queue[@]:1}")
    for child in $(pgrep -P "$parent"); do
        PIDS+=("$child")
        queue+=("$child")
    done
done
PID_JSON=$(printf '%s\n' "${PIDS[@]}" | jq -R . | jq -s .)

# Pause media players (MPRIS) owned by those processes
if [[ "$ACTION" == "mute" ]]; then
    for player in $(playerctl -l 2>/dev/null); do
        owner=$(busctl --user call org.freedesktop.DBus /org/freedesktop/DBus \
            org.freedesktop.DBus GetConnectionUnixProcessID s \
            "org.mpris.MediaPlayer2.$player" 2>/dev/null | awk '{print $2}')
        if [[ -n "$owner" ]] && printf '%s\n' "${PIDS[@]}" | grep -qx "$owner"; then
            playerctl -p "$player" pause 2>/dev/null
        fi
    done
fi

# Mute / unmute PipeWire output streams owned by those processes
MUTE=1
[[ "$ACTION" == "unmute" ]] && MUTE=0

pw-dump | jq -r --argjson pids "$PID_JSON" '
    .[]
    | select(.type == "PipeWire:Interface:Node")
    | select(.info.props["media.class"] == "Stream/Output/Audio")
    | select((.info.props["application.process.id"] | tostring) as $p | $pids | index($p))
    | .id' |
    while read -r node; do
        wpctl set-mute "$node" "$MUTE"
    done
