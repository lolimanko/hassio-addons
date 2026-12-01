#!/bin/bash
set -u

NAME=waydroid-runtime
DOCKER_SOCK=/run/docker.sock

die() { echo "[ERROR] $*"; sleep 30; exit 1; }
dapi() { curl -sS --unix-socket "$DOCKER_SOCK" "$@"; }

###################################################################
# OUTER: runs as the Home Assistant add-on. Starts a privileged
# sibling container (same image) through the Docker socket.
###################################################################
outer_main() {
  echo "[INFO] run.sh v13 (launcher)"

  [ -S "$DOCKER_SOCK" ] || \
    die "no Docker socket at $DOCKER_SOCK. Turn Protection mode OFF and rebuild the add-on (docker_api: true)"
  [ "$(dapi http://localhost/_ping 2>&1)" = "OK" ] || \
    die "Docker API not reachable through $DOCKER_SOCK"

  SELF_ID=$(grep -oE '/containers/[0-9a-f]{64}' /proc/self/mountinfo | head -1 | cut -d/ -f3)
  [ -n "$SELF_ID" ] || SELF_ID="addon_$(hostname | tr - _)"
  SELF=$(dapi "http://localhost/containers/$SELF_ID/json")
  echo "$SELF" | jq -e '.Image' >/dev/null 2>&1 || die "cannot inspect own container ($SELF_ID): $SELF"

  IMAGE=$(echo "$SELF" | jq -r '.Image')
  SELF_ID=$(echo "$SELF" | jq -r '.Id')
  BINDS=$(echo "$SELF" | jq -c '[.Mounts[]
      | select(.Destination=="/config" or .Destination=="/data" or .Destination=="/media")
      | "\(.Source):\(.Destination):rw"]')
  echo "$BINDS" | jq -e 'map(select(endswith(":/config:rw"))) | length > 0' >/dev/null \
    || die "own /config mount not found: $BINDS"
  echo "[INFO] image=$IMAGE binds=$BINDS"

  dapi -X DELETE "http://localhost/containers/$NAME?force=true" >/dev/null 2>&1

  BODY=$(jq -n --arg img "$IMAGE" --arg net "container:$SELF_ID" --argjson binds "$BINDS" '{
    Image: $img,
    Entrypoint: ["/bin/bash", "/run.sh"],
    Env: ["WAYDROID_INNER=1"],
    Tty: true,
    HostConfig: {
      Privileged: true,
      NetworkMode: $net,
      Binds: $binds,
      Init: true,
      ShmSize: 536870912,
      SecurityOpt: ["apparmor=unconfined"],
      RestartPolicy: { Name: "no" }
    }
  }')
  RESP=$(dapi -X POST -H 'Content-Type: application/json' -d "$BODY" \
         "http://localhost/containers/create?name=$NAME")
  CID=$(echo "$RESP" | jq -r '.Id // empty')
  [ -n "$CID" ] || die "container create failed: $RESP"

  cleanup_outer() {
    echo "[INFO] stopping $NAME"
    dapi -X POST "http://localhost/containers/$NAME/stop?t=8" >/dev/null 2>&1
    dapi -X DELETE "http://localhost/containers/$NAME?force=true" >/dev/null 2>&1
  }
  trap 'cleanup_outer; exit 0' TERM INT

  CODE=$(dapi -o /tmp/start.out -w '%{http_code}' -X POST "http://localhost/containers/$CID/start")
  case "$CODE" in
    204|304) ;;
    *) die "container start failed (HTTP $CODE): $(cat /tmp/start.out)" ;;
  esac
  echo "[INFO] started $NAME ($CID)"

  dapi -N "http://localhost/containers/$CID/logs?follow=1&stdout=1&stderr=1&tail=all" &
  LPID=$!
  dapi -o /tmp/wait.json -X POST "http://localhost/containers/$CID/wait" &
  WPID=$!
  wait $WPID
  sleep 1
  kill $LPID 2>/dev/null
  echo "[WARN] $NAME exited: $(cat /tmp/wait.json 2>/dev/null)"
  dapi -X DELETE "http://localhost/containers/$NAME?force=true" >/dev/null 2>&1
  exit 1
}

###################################################################
# INNER: runs in the privileged sibling container
###################################################################
inner_main() {
  OPT=/data/options.json
  RES=$(jq -r '.resolution' $OPT)
  IMG=$(jq -r '.image_type' $OPT)
  GPU=$(jq -r '.gpu_mode' $OPT)
  UID_A=1000

  mkdir -p /config
  rm -f /config/lxc-run.log /config/logcat.txt /config/state-timeline.log \
        /config/lxc-debug.log /config/stop-reason.log /config/boot-watch.log \
        /config/logcat-last.txt /config/android-dmesg.log /config/lxc-trace.log \
        /config/net-debug.log /config/net-trace.log /config/screen-debug.log \
        /config/logcat-full.txt /config/logcat-stream.txt /config/crash-summary.txt

  echo "[INFO] run.sh v13 (inner, privileged) gpu_mode=$GPU"
  echo "[INFO] $(grep CapBnd /proc/self/status)"

  # ---- 1. binder ----
  mkdir -p /dev/binderfs || die "cannot create /dev/binderfs"
  grep -qw binder /proc/filesystems || \
    modprobe binder_linux devices="binder,hwbinder,vndbinder" 2>/dev/null
  grep -qw binder /proc/filesystems || die "Kernel has no binder support"
  mountpoint -q /dev/binderfs || \
    mount -t binder binder /dev/binderfs || die "mount binderfs failed"

  # ---- 2. iptables-legacy -> nf_tables (kernel has no ip_tables) ----
  for t in iptables ip6tables; do
    if [ -x /usr/sbin/${t}-nft ]; then
      rm -f /usr/sbin/${t}-legacy
      printf '#!/bin/sh\nexec /usr/sbin/%s-nft "$@"\n' "$t" > /usr/sbin/${t}-legacy
      chmod +x /usr/sbin/${t}-legacy
    fi
  done

  sed -i -E 's#^([[:space:]]*echo [^>]*> /proc/sys/[^[:space:]]*)[[:space:]]*(2>/dev/null \|\| true)?[[:space:]]*$#\1 2>/dev/null || true#' \
    /usr/lib/waydroid/data/scripts/waydroid-net.sh

  # ---- 3. user + persistence ----
  id android >/dev/null 2>&1 || useradd -m -u $UID_A -s /bin/bash android
  mkdir -p /config/waydroid-data /config/waydroid-home /home/android/.local/share
  rm -rf /var/lib/waydroid
  ln -sfn /config/waydroid-data /var/lib/waydroid
  rm -rf /home/android/.local/share/waydroid
  ln -sfn /config/waydroid-home /home/android/.local/share/waydroid

  # IMPORTANT: never chown -R waydroid-home. It holds Android's /data, whose
  # files belong to many different Android uids (keystore, system, apps...).
  chown android:android /config/waydroid-home /home/android /home/android/.local /home/android/.local/share

  # one-time repair: v1-v8 ran "chown -R" on it and corrupted Android's /data
  if [ ! -f /config/waydroid-home/.data-owner-fixed ]; then
    if [ -d /config/waydroid-home/data ]; then
      mv /config/waydroid-home/data /config/waydroid-home/data.old-chown-bug \
        && echo "[INFO] moved the old Android /data to waydroid-home/data.old-chown-bug (safe to delete later)"
    fi
    touch /config/waydroid-home/.data-owner-fixed
  fi

  # ---- 4. system dbus ----
  mkdir -p /run/dbus
  rm -f /run/dbus/pid
  dbus-daemon --system --fork

  # ---- 5. waydroid init (first time only) ----
  if [ ! -f /var/lib/waydroid/waydroid.cfg ]; then
    if [ "$IMG" = "GAPPS" ]; then
      waydroid init -s GAPPS -f || die "waydroid init failed"
    else
      waydroid init -f || die "waydroid init failed"
    fi
  fi

  BASEPROP=/var/lib/waydroid/waydroid_base.prop
  touch $BASEPROP
  sed -i '/^ro.logd.kernel=/d;/^ro.logd.auditd=/d' $BASEPROP

  # GPU props: always set explicitly (Waydroid does not fill them in by itself)
  sed -i '/^ro.hardware.gralloc=/d;/^ro.hardware.egl=/d' $BASEPROP
  if [ "$GPU" = "software" ]; then
    printf 'ro.hardware.gralloc=default\nro.hardware.egl=swiftshader\n' >> $BASEPROP
  else
    printf 'ro.hardware.gralloc=gbm\nro.hardware.egl=mesa\n' >> $BASEPROP
  fi

  LXC_CFG=/var/lib/waydroid/lxc/waydroid/config
  grep -q 'lxc.log.file' $LXC_CFG 2>/dev/null || \
    printf 'lxc.log.file = /config/lxc-run.log\nlxc.log.level = INFO\n' >> $LXC_CFG

  # ---- 6. container manager ----
  waydroid container start &
  CPID=$!
  sleep 5

  # ---- 7. user side: dbus, pulseaudio, sway (headless), wayvnc, session ----
  RT=/run/user/$UID_A
  mkdir -p $RT && chown android:android $RT && chmod 700 $RT

  mkdir -p /home/android/.config/sway
  cat > /home/android/.config/sway/config <<EOF
output HEADLESS-1 resolution ${RES} position 0,0
default_border none
EOF
  chown -R android:android /home/android/.config

  # PulseAudio: anonymous socket for Android and a virtual speaker.
  # ffmpeg (below) records the speaker and serves it as MP3 on port 4714.
  cat > /tmp/pa.pa <<EOF
load-module module-native-protocol-unix auth-anonymous=1 socket=$RT/pulse/native
load-module module-null-sink sink_name=waydroid sink_properties=device.description=Waydroid
set-default-sink waydroid
EOF
  chmod 644 /tmp/pa.pa

  # The compositor always renders on the CPU. Debian bookworm's Mesa does not
  # know the Pi 5 GPU (V3D 7.1), so gles2 fails. Android's GPU is separate.
  REND=pixman

  cat > /tmp/user_session.sh <<EOF
#!/bin/bash
export XDG_RUNTIME_DIR=$RT
export WLR_BACKENDS=headless
export WLR_LIBINPUT_NO_DEVICES=1
export WLR_RENDERER=$REND
export WLR_RENDERER_ALLOW_SOFTWARE=1
export DBUS_SESSION_BUS_ADDRESS=unix:path=$RT/bus

dbus-daemon --session --fork --address=\$DBUS_SESSION_BUS_ADDRESS

mkdir -p $RT/pulse
rm -f $RT/pulse/native
if command -v pulseaudio >/dev/null 2>&1; then
  pulseaudio --daemonize=yes --exit-idle-time=-1 -n -F /tmp/pa.pa --log-target=stderr \
    || echo "[WARN] pulseaudio failed to start"
  for i in \$(seq 1 10); do [ -S $RT/pulse/native ] && break; sleep 1; done
fi
if [ -S $RT/pulse/native ]; then
  if command -v ffmpeg >/dev/null 2>&1; then
    (
      while true; do
        ffmpeg -nostdin -hide_banner -loglevel error \
          -f pulse -fragment_size 4096 -i waydroid.monitor \
          -ac 2 -ar 44100 -c:a libmp3lame -b:a 128k \
          -flush_packets 1 -f mp3 -content_type audio/mpeg \
          -listen 1 http://0.0.0.0:4714/stream.mp3
        sleep 1
      done
    ) &
    echo "[INFO] audio stream: http://<HA-IP>:4714/stream.mp3"
  else
    echo "[WARN] ffmpeg not installed, no audio stream"
  fi
else
  echo "[WARN] no pulseaudio socket, creating placeholder (no audio)"
  touch $RT/pulse/native
fi

sway &
for i in \$(seq 1 20); do
  [ -S $RT/wayland-1 ] && break
  sleep 1
done
export WAYLAND_DISPLAY=wayland-1

wayvnc 0.0.0.0 5900 &

waydroid session start &
SESS_PID=\$!

(
  for i in \$(seq 1 120); do
    sleep 5
    if waydroid status 2>/dev/null | grep -q 'Session:.*RUNNING'; then
      waydroid show-full-ui
      break
    fi
  done
) &

wait \$SESS_PID
echo "[WARN] waydroid session exited"
EOF
  chmod +x /tmp/user_session.sh

  runuser -u android -- /tmp/user_session.sh &
  UPID=$!

  # ---- 8. diagnostics (background) ----
  # 8a. container state changes
  (
    prev=""
    for i in $(seq 1 3000); do
      st=$(lxc-info -P /var/lib/waydroid/lxc -n waydroid -sH 2>&1)
      [ "$st" != "$prev" ] && echo "$(date +%T) $st" >> /config/state-timeline.log
      prev=$st
      sleep 1
    done
  ) &

  # 8b. stream the full logcat to a file (retries until logd is up)
  (
    for i in $(seq 1 90); do
      if lxc-info -P /var/lib/waydroid/lxc -n waydroid -sH 2>/dev/null | grep -q RUNNING; then
        lxc-attach -P /var/lib/waydroid/lxc -n waydroid --clear-env -- \
          /system/bin/logcat -b all -v threadtime 2>&1 | head -c 60000000 >> /config/logcat-stream.txt
      fi
      sleep 2
    done
  ) &

  # 8c. summary 150s after start
  (
    sleep 150
    F=/config/logcat-stream.txt
    D=/config/waydroid-home/data
    {
      echo "== t=150s $(date +%T)  gpu_mode=$GPU  logcat-stream: $(wc -c < $F 2>/dev/null) bytes"
      echo "== base prop gpu lines"
      grep -E '^ro.hardware' $BASEPROP 2>&1
      runuser -u android -- env XDG_RUNTIME_DIR=$RT waydroid status 2>&1 | grep -E 'Session|Container|IP'
      lxc-attach -P /var/lib/waydroid/lxc -n waydroid --clear-env -- /system/bin/sh -c '
        echo boot_completed=$(getprop sys.boot_completed) bootanim=$(getprop init.svc.bootanim)
        echo gralloc=$(getprop ro.hardware.gralloc) egl=$(getprop ro.hardware.egl)
        ps -A | grep -E "system_server|surfaceflinger|keystore2|launcher|trebuchet"' 2>&1
      echo "== audio"
      ls -l $RT/pulse/ 2>&1
      runuser -u android -- env XDG_RUNTIME_DIR=$RT pactl list short sinks 2>&1
      runuser -u android -- env XDG_RUNTIME_DIR=$RT pactl list short clients 2>&1
      runuser -u android -- env XDG_RUNTIME_DIR=$RT pactl list short sink-inputs 2>&1
      grep -i pulse /var/lib/waydroid/lxc/waydroid/config_session 2>&1
      pgrep -a ffmpeg 2>&1
      grep -n -i -E 'audio_hw|pulse' $F 2>/dev/null | grep -i -E ' E |error|fail' | head -15 | cut -c1-240
      echo "== /dev/dri"
      ls -l /dev/dri 2>&1
      echo "== gpu/egl/gralloc related log lines"
      grep -n -i -E 'egl|gralloc|gbm|v3d|mesa|swrast|drm' $F 2>/dev/null | head -40 | cut -c1-240
      echo "== host dmesg: zygote exits"
      dmesg 2>&1 | grep -E "init: Service '(zygote|zygote_secondary)'|critical process|InitFatalReboot" | head -20
      echo "== crash marker lines"
      grep -n -E 'Fatal signal|FATAL EXCEPTION IN SYSTEM PROCESS|WATCHDOG KILLING|keystore2.*panicked' $F 2>/dev/null | head -30
      M=$(grep -n -m1 'FATAL EXCEPTION IN SYSTEM PROCESS' $F 2>/dev/null | cut -d: -f1)
      if [ -n "$M" ]; then
        S=$((M-6)); [ $S -lt 1 ] && S=1
        echo "== context around first system_server fatal (line $M)"
        sed -n "${S},$((M+30))p" $F | cut -c1-240
      fi
      echo "== newest tombstone"
      T=$(ls -t $D/tombstones/tombstone_* 2>/dev/null | grep -v '\.pb$' | head -1)
      if [ -n "$T" ]; then ls -l "$T"; head -40 "$T"; fi
    } > /config/crash-summary.txt 2>&1
  ) &

  # ---- 9. supervise ----
  trap 'lxc-stop -P /var/lib/waydroid/lxc -n waydroid -k 2>/dev/null; exit 0' TERM INT
  wait -n $CPID $UPID
  echo "container manager or user session exited, stopping"
  exit 1
}

if [ "${WAYDROID_INNER:-0}" = "1" ]; then
  inner_main
else
  outer_main
fi