#!/bin/sh
# Starts the Linux build on a virtual 1280x720 display inside a detached container, viva-run.
#   linux-app/run.sh /path/to/viva.iso [game options...]
# Then:
#   printf 'start\nwait 1\na\n' > local/run/input.txt     play the scripted pad (input_script.cpp)
#   linux-app/shot.sh name                                 save local/run/shots/name.png
#   docker logs viva-run                                  the game's log
#   docker stop viva-run                                  quit
# The sound goes to a virtual output; RUN_RECORD=1 records it to local/run/sound.wav.
# VIVA_TEXT=name answers the game's keyboard (naming a piñata) with that text.
# The films before the title screen are left out, as in the iPhone app; VIVA_INTROS=1 shows them.
set -eu
project=$(cd "$(dirname "$0")/.." && pwd)
iso=$(realpath "$1")
shift
mkdir -p "$project/local/run/shots"
rm -f "$project/local/run/input.txt"
docker rm -f viva-run >/dev/null 2>&1 || true
exec docker run -d --init --name viva-run --user "$(id -u):$(id -g)" --device /dev/dri/renderD128 \
  --memory 8g --cpus 6 --cpu-shares 256 --shm-size 2g --ulimit core=0 --cap-add SYS_PTRACE \
  -v "$project/local:/work" -v "$iso:/disc/viva.iso:ro" -w /work/run \
  -e HOME=/tmp -e XDG_RUNTIME_DIR=/tmp/xdg -e SDL_AUDIO_DRIVER=pulseaudio -e DISPLAY=:9 -e VIVA_INPUT=/work/run/input.txt \
  -e MESA_VK_WSI_DEBUG=sw -e RUN_RECORD="${RUN_RECORD:-0}" -e VIVA_INTROS="${VIVA_INTROS:-0}" ${VIVA_TEXT:+-e VIVA_TEXT="$VIVA_TEXT"} -e LAUNCH="${LAUNCH:-}" \
  viva-linux sh -c '
    mkdir -m 700 /tmp/xdg
    Xvfb :9 -screen 0 1280x720x24 >/dev/null 2>&1 &
    pulseaudio -n --exit-idle-time=-1 --daemonize=yes \
      -L "module-null-sink sink_name=out" -L "module-native-protocol-unix" >/dev/null 2>&1
    sleep 1
    [ "$RUN_RECORD" = 1 ] && parec -d out.monitor --file-format=wav /work/run/sound.wav &
    exec nice -n 10 $LAUNCH /work/build-linux/viva --app.root=/work/run --title.game_root=/disc/viva.iso \
      --hid.shared_pads=true --kernel.headless=true "$@"' sh "$@"
