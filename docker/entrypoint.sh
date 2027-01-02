#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail

DATA="${IDROID_DATA:-/data}"
DEVICE="${IDROID_DEVICE:-iPhone14,7}"
MAC_DEVICE="MacBookAir10,1"
STATE="$DATA"
if [ "$DEVICE" = "$MAC_DEVICE" ]; then
  # macOS (experimental) keeps its firmware and root beside the phone's, as the Android app
  # does in files/mac/: one /data volume can hold both, and switching IDROID_DEVICE between
  # them never reinstalls either.
  STATE="$DATA/mac"
fi
FW_DIR="$STATE/firmware"
ROOT_DIR="$STATE/root"
PANEL_PORT="${IDROID_PANEL_PORT:-27042}"
WEB_PORT="${IDROID_WEB_PORT:-8080}"
PROFILE="${IDROID_PROFILE:-}"

# IDROID_KSM=1: every process of this container (ikernel and each guest process, gpu-host,
# the viewer) lets the host's kernel merge its identical anonymous pages with any other
# process's, in this container or another (prctl PR_SET_MEMORY_MERGE, Linux 6.4 or later;
# it is inherited by fork and kept by exec, so it is set once, here). It only allows it: pages
# are merged while the host runs KSM (scripts/a1-host-memory.sh on ksm) and not otherwise,
# and on an older kernel the call fails and nothing changes. The a1 profile's default is 1.
# docs/oci-a1.md has what it saved between two containers and what ksmd cost.
[ "$PROFILE" = "a1" ] && : "${IDROID_KSM:=1}"
if [ "${IDROID_KSM:-0}" = "1" ] && [ -z "${IDROID_KSM_DONE:-}" ]; then
  export IDROID_KSM_DONE=1
  exec python3 -c '
import ctypes, os, sys
try:
    libc = ctypes.CDLL(None, use_errno=True)
    if libc.prctl(67, 1, 0, 0, 0) != 0:  # PR_SET_MEMORY_MERGE
        raise OSError(os.strerror(ctypes.get_errno()))
except Exception as e:  # an older kernel, or no prctl: start as without it
    print("[idroid] IDROID_KSM=1: this kernel does not take PR_SET_MEMORY_MERGE (%s); "
          "pages will not be merged" % e, file=sys.stderr, flush=True)
os.execv(sys.argv[1], sys.argv[1:])
' "$0" "$@"
fi

# The CPUs this container may use: the cores it is allowed to run on, or fewer where a quota
# (docker run --cpus) is lower.
cpus_allowed() {
  local n quota period
  n="$(nproc 2>/dev/null || echo 1)"
  if read -r quota period 2>/dev/null < /sys/fs/cgroup/cpu.max && [ "$quota" != "max" ] && [ "${period:-0}" -gt 0 ]; then
    quota=$(( (quota + period - 1) / period ))
    if [ "$quota" -ge 1 ] && [ "$quota" -lt "$n" ]; then n="$quota"; fi
  fi
  echo "$n"
}

# IDROID_PROFILE=a1: defaults for a small host with no GPU that also runs other things (an
# Oracle Cloud Ampere A1 VM: 4 Neoverse-N1 cores). Each is only a default: a variable that is
# set wins. docs/oci-a1.md has the measurements.
case "$PROFILE" in
  a1)
    : "${IDROID_REFRESH:=30}"       # Core Animation's beat: half the frames to draw and send
    : "${IDROID_WEB_FPS:=15}"       # the viewer's stream: half the JPEGs to encode
    export IDROID_WEB_FPS
    # llvmpipe's rasterizer threads: more than the CPUs allowed only adds contention, and more
    # than 2 bought no frames on an 8-core host (README.md). Mesa reads it in gpu-host.
    if [ -z "${LP_NUM_THREADS:-}" ]; then
      LP_NUM_THREADS="$(cpus_allowed)"
      [ "$LP_NUM_THREADS" -gt 2 ] && LP_NUM_THREADS=2
    fi
    export LP_NUM_THREADS
    if [ "$DEVICE" = "$MAC_DEVICE" ]; then
      # macOS jobs this host has no use for (fwprep reads the two lists and prunes again when
      # they change; set either variable, empty for none, to choose otherwise). They are what
      # the fork's earlier base left out or started only on demand: with them the desktop ran
      # 230 processes in 4.4 to 4.7 GB of anonymous memory on an A1, without them 163 in
      # 3.6 GB. Gone with them: iCloud, Photos' library, Software Update, location, App
      # Intents, background activity scheduling, and widgets and System Settings' panes
      # loaded at login rather than when opened.
      # Also out: Wi-Fi (airportd, its menu agent, the peer-to-peer daemon), nearby-device
      # discovery and the media remote. The guest's network is not a Wi-Fi card, a cloud
      # host has no device near it, and nothing here has media keys.
      # And what is left of Siri, which fwprep removes for every macOS root: its action and
      # suggestion daemons. (Spotlight's agent stays: the Dock's Apps launcher is its window. So do linkd, App
      # Intents, and duetexpertd, app suggestions: with either left out that window opens and
      # lists no app.)
      # Telemetry with nobody to report to: rtcreportingd, the power-telemetry registration,
      # input analytics, the wallpaper export.
      A1_MAC_JOBS="com.apple.CoreLocationAgent com.apple.photoanalysisd com.apple.photolibraryd com.apple.replayd com.apple.biometrickitd com.apple.cloudd com.apple.dasd com.apple.locationd com.apple.mobileassetd com.apple.softwareupdated com.apple.suhelperd com.apple.systemkeychain com.apple.airportd com.apple.wifi.WiFiAgent com.apple.wifip2pd com.apple.nearbyd com.apple.mediaremoted com.apple.mediaremoteagent com.apple.siriactionsd com.apple.intelligentroutingd com.apple.milod com.apple.contextstored com.apple.ContextStoreAgent com.apple.rtcreportingd com.apple.PerfPowerTelemetryClientRegistrationService com.apple.inputanalyticsd com.apple.wallpaper.export"
      # Widgets: no widget host (chronod) unless IDROID_MAC_WIDGETS=1. On the desktop and in
      # Notification Centre they were nine processes and some 0.3 GB, redrawn on llvmpipe.
      [ "${IDROID_MAC_WIDGETS:-0}" = "1" ] || A1_MAC_JOBS="$A1_MAC_JOBS com.apple.chronod"
      export IDROID_MAC_DISABLE_JOBS="${IDROID_MAC_DISABLE_JOBS-$A1_MAC_JOBS}"
      export IDROID_MAC_LAZY_JOBS="${IDROID_MAC_LAZY_JOBS-com.apple.chronod com.apple.systemsettingsagent}"
      # gpu-host's malloc arenas: llvmpipe compiles every shader in that process, and a boot
      # with no shader cache yet left it at 4.9 GB of anonymous memory with glibc's arena a
      # thread, 3.5 GB with one arena, at the same frame rate.
      : "${IDROID_GPU_MALLOC_ARENAS:=1}"
    else
      # iOS jobs this host has no hardware or neighbour for (fwprep reads the list and prunes
      # again when it changes; set the variable, empty for none, to choose otherwise):
      # AirDrop and nearby-device discovery (sharingd, rapportd), Find My, the Apple Watch
      # registry, audio-route prediction, the advertising identifier and accessory setup.
      # An online iPhone ran 164 processes in 3.2 GB of anonymous memory two minutes after
      # its Home Screen with them, 130 in 2.3 GB without. (Not the Face ID daemon: without
      # it launchd, SpringBoard and backboardd spin at 1.7 cores.)
      export IDROID_IOS_DISABLE_JOBS="${IDROID_IOS_DISABLE_JOBS-com.apple.sharingd com.apple.rapportd com.apple.icloud.searchpartyd com.apple.findmy.findmylocated com.apple.nanoregistryd com.apple.intelligentroutingd com.apple.adid com.apple.deviceaccessd}"
    fi
    ;;
  "") ;;
  *) echo "[idroid] unknown IDROID_PROFILE=$PROFILE (known: a1); ignoring it" >&2 ;;
esac
REFRESH="${IDROID_REFRESH:-60}"
if [ "$DEVICE" = "$MAC_DEVICE" ]; then
  # This image's GPU host has no display, so every macOS picture goes by the panel link:
  # WindowServer is held to the frames the link's client reads (kernel/iokit.cpp,
  # g_link_pace). IDROID_LINK_PACE=0 lets it run free as before.
  export IDROID_LINK_PACE="${IDROID_LINK_PACE-1}"
  # IDROID_MAC_TRIM: more to leave out, each off unless named (spaces or commas; "all" for
  # every one). They come from trimming macOS 15 in a VM for an agent's use:
  #   services  jobs that start on demand and then stay: Siri and suggestion daemons,
  #             contacts and calendar access,
  #             nearby-device and Wi-Fi peer daemons, media remote, geod, telemetry.
  #   widgets   no widget host (chronod), so no desktop or Notification Centre widgets
  #             (the a1 profile's default already; IDROID_MAC_WIDGETS=1 there keeps them).
  #   motion    Reduce Motion, and no window, Dock or Finder animations.
  #   storage   deletes some 45 apps, Japanese and Korean fonts, other languages' data, unused wallpapers and
  #             logs from the root. For good: only a reinstall brings them back, so "all"
  #             does not include it. A root the a1 profile installs gets it once, before its
  #             first start (IDROID_MAC_STORAGE=0 declines): see the install step below.
  # This fork's a1 profile trims everything that can be put back ("all"); IDROID_MAC_TRIM=
  # (empty) turns that off. Upstream's behaviour is the empty default.
  [ "$PROFILE" = "a1" ] && IDROID_MAC_TRIM="${IDROID_MAC_TRIM-all}"
  MAC_TRIM=" $(echo "${IDROID_MAC_TRIM:-}" | tr ',' ' ') "
  MAC_PREFS=()
  # The screen saver is off unless IDROID_MAC_SCREENSAVER=1: see docker/mac-prefs.py.
  [ "${IDROID_MAC_SCREENSAVER:-0}" = "1" ] || MAC_PREFS+=(screensaver-off)
  # One colour for the desktop in place of the picture: IDROID_MAC_WALLPAPER=#RRGGBB. The a1
  # profile sets a dark blue; empty keeps the picture.
  [ "$PROFILE" = "a1" ] && export IDROID_MAC_WALLPAPER="${IDROID_MAC_WALLPAPER-#1D2545}"
  [ -z "${IDROID_MAC_WALLPAPER:-}" ] || MAC_PREFS+=(wallpaper)
  # The account's shown name and password, and the Mac's name: docker/mac-prefs.py, "account".
  # IDROID_MAC_COMPUTER_NAME is also what ikernel answers for the host name (bsd_sysctl.cpp).
  if [ -n "${IDROID_MAC_FULL_NAME:-}${IDROID_MAC_PASSWORD:-}${IDROID_MAC_COMPUTER_NAME:-}" ]; then
    MAC_PREFS+=(account)
  fi
  if [ -n "${IDROID_MAC_COMPUTER_NAME:-}" ]; then
    IDROID_MAC_HOSTNAME="$(printf '%s' "$IDROID_MAC_COMPUTER_NAME" | tr -cs 'A-Za-z0-9-' '-' | sed 's/^-*//; s/-*$//' | cut -c1-63)"
    export IDROID_MAC_HOSTNAME="${IDROID_MAC_HOSTNAME:-Mac}"
  fi
  MAC_TRIM_JOBS=""
  for t in $MAC_TRIM; do
    case "$t" in
      services|widgets|motion|storage|all) ;;
      *) echo "[idroid] unknown IDROID_MAC_TRIM word: $t (known: services widgets motion storage all)" >&2 ;;
    esac
  done
  case "$MAC_TRIM" in *" services "*|*" all "*)
    MAC_TRIM_JOBS="$MAC_TRIM_JOBS com.apple.contextstored com.apple.ContextStoreAgent com.apple.siriactionsd com.apple.intelligentroutingd com.apple.milod com.apple.inputanalyticsd com.apple.contactsd com.apple.calaccessd com.apple.mobiletimerd com.apple.replicatord com.apple.nearbyd com.apple.wifip2pd com.apple.mediaremoted com.apple.mediaremoteagent com.apple.geod com.apple.rtcreportingd com.apple.PerfPowerTelemetryClientRegistrationService com.apple.wallpaper.export" ;;
  esac
  case "$MAC_TRIM" in *" widgets "*|*" all "*) MAC_TRIM_JOBS="$MAC_TRIM_JOBS com.apple.chronod" ;; esac
  case "$MAC_TRIM" in *" motion "*|*" all "*) MAC_PREFS+=(motion) ;; esac
  case "$MAC_TRIM" in *" storage "*) MAC_PREFS+=(storage) ;; esac
  if [ -n "$MAC_TRIM_JOBS" ]; then
    export IDROID_MAC_DISABLE_JOBS="${IDROID_MAC_DISABLE_JOBS:-}$MAC_TRIM_JOBS"
  fi
else
  # IDROID_IOS_TRIM: more to leave out of iOS, each off unless named (spaces or commas; "all"
  # for every one):
  #   services  27 jobs behind things a test phone may do without: location and Maps lookups,
  #             Home, Wallet, iMessage and FaceTime, iCloud, Health, Spotlight search, push
  #             notifications, the App Store account, Apple ID sign-in, the camera,
  #             universal links, background activity scheduling and asset downloads.
  #             duetexpertd (app and wallpaper suggestions) goes with mobileassetd, which
  #             makes its data vault: alone it ends on a breakpoint at every start.
  #   motion    Reduce Motion and Reduce Transparency (Settings > Accessibility): no zoom and
  #             parallax animations, flat colour where iOS blurs what is behind.
  #             Maps' own daemons (navd and four more) go with locationd and geod: left in,
  #             they ask launchd for the two without end from the second boot on, and an
  #             idle iPhone took 1.5 cores (launchd 0.9) for the 20 minutes it was watched,
  #             13 ms a second without them (docs/oci-a1.md).
  # As for macOS: the a1 profile's default is "all"; IDROID_IOS_TRIM= (empty) for none.
  [ "$PROFILE" = "a1" ] && IDROID_IOS_TRIM="${IDROID_IOS_TRIM-all}"
  IOS_TRIM=" $(echo "${IDROID_IOS_TRIM:-}" | tr ',' ' ') "
  for t in $IOS_TRIM; do
    case "$t" in
      services|motion|all) ;;
      *) echo "[idroid] unknown IDROID_IOS_TRIM word: $t (known: services motion all)" >&2 ;;
    esac
  done
  case "$IOS_TRIM" in *" services "*|*" all "*)
    export IDROID_IOS_DISABLE_JOBS="${IDROID_IOS_DISABLE_JOBS:-} com.apple.locationd com.apple.geod com.apple.homed com.apple.passd com.apple.financed com.apple.imagent com.apple.imcore.imtransferagent com.apple.identityservicesd com.apple.cloudd com.apple.healthd com.apple.searchd com.apple.biomed com.apple.dasd com.apple.apsd com.apple.amsaccountsd com.apple.followupd com.apple.mobileassetd com.apple.duetexpertd com.apple.cameracaptured com.apple.swcd com.apple.ctkd com.apple.akd com.apple.navd com.apple.Maps.mapssyncd com.apple.maps.destinationd com.apple.Maps.geocorrectiond com.apple.geoanalyticsd" ;;
  esac
fi

mkdir -p "$FW_DIR"

if [ ! -f "$ROOT_DIR/.system-volume" ] || [ ! -f "$ROOT_DIR/private/var/.data-volume" ]; then
  # A macOS root the a1 profile installs gets the storage trim once, before its first start
  # (about 5.7 GB of a 30 GB root): nothing of the user's is in it yet. IDROID_MAC_STORAGE=0
  # declines. A root that is already there is only trimmed when IDROID_MAC_TRIM names storage.
  if [ "$DEVICE" = "$MAC_DEVICE" ] && [ "$PROFILE" = "a1" ] && [ "${IDROID_MAC_STORAGE:-1}" != "0" ]; then
    case " ${MAC_PREFS[*]} " in *" storage "*) ;; *) MAC_PREFS+=(storage) ;; esac
  fi
  echo "[idroid] rootfs not initialized in $ROOT_DIR (device=$DEVICE)"
  LOCAL_IPSW="$(find "$FW_DIR" -maxdepth 1 -name '*.ipsw' | head -n 1 || true)"
  KEEP_FLAG=()
  if [ "${IDROID_KEEP_FIRMWARE:-0}" = "1" ]; then
    KEEP_FLAG=(-keep)
  fi
  if [ -n "$LOCAL_IPSW" ]; then
    echo "[idroid] installing from local IPSW: $LOCAL_IPSW"
    fwprep install -local-ipsw -firmware "$FW_DIR" -root "$ROOT_DIR" -ikernel /usr/local/bin/ikernel -device "$DEVICE" "${KEEP_FLAG[@]}" < "$LOCAL_IPSW"
  else
    python3 /opt/idroid/docker/fetch-firmware.py --device "$DEVICE" --out "$FW_DIR"
    echo "[idroid] preparing rootfs with fwprep install (device=$DEVICE)..."
    fwprep install -firmware "$FW_DIR" -root "$ROOT_DIR" -ikernel /usr/local/bin/ikernel -device "$DEVICE" "${KEEP_FLAG[@]}"
  fi
fi

# Install optional guest components if mounted under /opt/idroid/guest
REFRESH_JOBS=0
if [ "$DEVICE" = "$MAC_DEVICE" ]; then
  # The macOS builds of the guest components (scripts/build-dns.sh and scripts/build-audio.sh
  # make them next to the iOS ones, with a macOS SDK). The iOS ones are not installed here.
  # Without idroid-dns macOS has no network service and says it is offline (Safari: "You Are
  # Not Connected to the Internet"): the daemon publishes en0 and its DNS server to configd,
  # and the sockets themselves go through the host's. The image carries it in
  # docker/guest-mac/ (the Docker workflow puts it there).
  for d in /opt/idroid/guest/idroid-dns-mac /opt/idroid/docker/guest-mac/idroid-dns-mac; do
    if [ -f "$d" ]; then
      mkdir -p "$ROOT_DIR/usr/libexec"
      cp -f "$d" "$ROOT_DIR/usr/libexec/idroid-dns"
      chmod 755 "$ROOT_DIR/usr/libexec/idroid-dns"
      break
    fi
  done
  # The input-source agent the app installs beside it (guest/installer; fwprep job registers
  # it where the file is there).
  for d in /opt/idroid/guest/idroid-mac-input /opt/idroid/docker/guest-mac/idroid-mac-input; do
    if [ -f "$d" ]; then
      cp -f "$d" "$ROOT_DIR/usr/libexec/idroid-mac-input"
      chmod 755 "$ROOT_DIR/usr/libexec/idroid-mac-input"
      break
    fi
  done
  # The location daemon, as the app installs it (fwprep job registers it where the file is there).
  for d in /opt/idroid/guest/idroid-location-mac /opt/idroid/docker/guest-mac/idroid-location; do
    if [ -f "$d" ]; then
      cp -f "$d" "$ROOT_DIR/usr/libexec/idroid-location"
      chmod 755 "$ROOT_DIR/usr/libexec/idroid-location"
      break
    fi
  done
  # The audio device (guest/audio): without one audiomxd does not settle (seen on an Oracle A1
  # with v0.15.1: audiomxd at 70% of a core and configd at 40% at the login window, for good).
  for d in /opt/idroid/guest/iDroidAudio-mac.driver /opt/idroid/docker/guest-mac/iDroidAudio.driver; do
    if [ -f "$d/Contents/MacOS/iDroidAudio" ] && [ -f "$d/Contents/Info.plist" ]; then
      HAL_DIR="$ROOT_DIR/Library/Audio/Plug-Ins/HAL/iDroidAudio.driver"
      rm -rf "$HAL_DIR"
      mkdir -p "$(dirname "$HAL_DIR")"
      cp -a "$d" "$HAL_DIR"
      chmod -R a+rX "$HAL_DIR"
      chmod 755 "$HAL_DIR/Contents/MacOS/iDroidAudio"
      break
    fi
  done
  # fwprep job refreshes macOS's launchd pruning, shared-cache patches and DNS job. The app
  # runs it at every boot, so a root an older image prepared is brought up to date.
  REFRESH_JOBS=1
else
  # iOS's guest parts from the image (the Docker workflow takes them from the release APK into
  # docker/guest-ios/), put into the root as the app's GuestFiles does at every boot.
  # idroid-daemon is the one iOS needs: it answers Network.framework's and mDNSResponder's
  # name lookups and publishes en0's network service; without it iOS is offline (Safari:
  # "not connected to the internet") however well the container's own network works. It also
  # installs .ipa files. fwprep job registers it and drops the four daemons it replaced.
  # IDROID_IOS_GUEST_EXTRAS=1 adds what the app also installs and a headless host has no use
  # for: the helper dylibs and hooks (status bar, sensors, AirDrop, map snapshots, tweak
  # loading) and the speaker's driver.
  IOS_GUEST=/opt/idroid/docker/guest-ios
  [ -f /opt/idroid/guest/idroid-daemon ] && IOS_DAEMON=/opt/idroid/guest/idroid-daemon || IOS_DAEMON="$IOS_GUEST/daemons/idroid-daemon"
  if [ -f "$IOS_DAEMON" ]; then
    mkdir -p "$ROOT_DIR/usr/libexec"
    cp -f "$IOS_DAEMON" "$ROOT_DIR/usr/libexec/idroid-daemon"
    chmod 755 "$ROOT_DIR/usr/libexec/idroid-daemon"
    rm -f "$ROOT_DIR/usr/libexec/idroid-installd" "$ROOT_DIR/usr/libexec/idroid-dns" \
      "$ROOT_DIR/usr/libexec/idroid-location" "$ROOT_DIR/usr/libexec/idroid-cellular"
    if [ "${IDROID_IOS_GUEST_EXTRAS:-0}" = "1" ] && [ -d "$IOS_GUEST/hooks" ]; then
      cp -f "$IOS_GUEST"/daemons/*.dylib "$ROOT_DIR/usr/libexec/" 2>/dev/null || true
      mkdir -p "$ROOT_DIR/usr/lib"
      cp -f "$IOS_GUEST"/hooks/*.dylib "$ROOT_DIR/usr/lib/"
      if [ -f "$IOS_GUEST/iDroidAudio.driver/iDroidAudio" ]; then
        HAL_DIR="$ROOT_DIR/Library/Audio/Plug-Ins/HAL/iDroidAudio.driver"
        mkdir -p "$HAL_DIR"
        cp -f "$IOS_GUEST/iDroidAudio.driver/iDroidAudio" "$IOS_GUEST/iDroidAudio.driver/Info.plist" "$HAL_DIR/"
        chmod 755 "$HAL_DIR/iDroidAudio"
      fi
    fi
    REFRESH_JOBS=1
  fi
  if [ -f /opt/idroid/guest/idroid-dns ]; then
    mkdir -p "$ROOT_DIR/usr/libexec"
    cp -f /opt/idroid/guest/idroid-dns "$ROOT_DIR/usr/libexec/idroid-dns"
    chmod 755 "$ROOT_DIR/usr/libexec/idroid-dns"
    REFRESH_JOBS=1
  fi

  if [ -f /opt/idroid/guest/idroid-installd ]; then
    mkdir -p "$ROOT_DIR/usr/libexec"
    cp -f /opt/idroid/guest/idroid-installd "$ROOT_DIR/usr/libexec/idroid-installd"
    chmod 755 "$ROOT_DIR/usr/libexec/idroid-installd"
    REFRESH_JOBS=1
  fi

  if [ -f /opt/idroid/guest/iDroidAudio.driver/iDroidAudio ] && [ -f /opt/idroid/guest/iDroidAudio.driver/Info.plist ]; then
    HAL_DIR="$ROOT_DIR/Library/Audio/Plug-Ins/HAL/iDroidAudio.driver"
    mkdir -p "$HAL_DIR"
    cp -f /opt/idroid/guest/iDroidAudio.driver/iDroidAudio "$HAL_DIR/iDroidAudio"
    cp -f /opt/idroid/guest/iDroidAudio.driver/Info.plist "$HAL_DIR/Info.plist"
    chmod 755 "$HAL_DIR/iDroidAudio"
    chmod 644 "$HAL_DIR/Info.plist"
  fi
fi

# A root an older image prepared: the IOKit registry of this image's fwprep, as the app makes
# it again at every boot (GuestFiles.registry). ikernel's mount table names devices the
# registry must publish; macOS's boot fails at "Preboot volume mount failed" with an older one.
TREE="$(find "$FW_DIR" -maxdepth 1 -name 'DeviceTree.*' 2>/dev/null | head -n 1 || true)"
# shellcheck disable=SC2086
fwprep registry -root "$ROOT_DIR" $TREE > "$STATE/fwprep-registry.log" 2>&1 \
  || echo "[idroid] WARNING: fwprep registry failed; see $STATE/fwprep-registry.log" >&2

if [ "$DEVICE" != "$MAC_DEVICE" ]; then
  case "${IOS_TRIM:-}" in *" motion "*|*" all "*)
    fwprep locale -root "$ROOT_DIR" -reducemotion yes -reducetransparency yes >/dev/null \
      || echo "[idroid] WARNING: fwprep locale (IDROID_IOS_TRIM=motion) failed" >&2 ;;
  esac
fi

if [ "$REFRESH_JOBS" = "1" ]; then
  fwprep job -root "$ROOT_DIR" >/dev/null || true
fi

if [ "$DEVICE" = "$MAC_DEVICE" ] && [ "${#MAC_PREFS[@]}" -gt 0 ]; then
  python3 /opt/idroid/docker/mac-prefs.py "$ROOT_DIR" "$STATE" "${MAC_PREFS[@]}" \
    || echo "[idroid] WARNING: macOS preference steps failed" >&2
fi

# macOS is a landscape desktop, not a phone: give it a panel (as the app does through
# Device.macPanelGeometry) and a desktop pointer (--touch-rotate 0). Set IDROID_MAC_PANEL
# to WxH[@PPI] for another size; IDROID_ARGS and the command line come later and win.
DEVICE_ARGS=()
WEB_MODE=ios
if [ "$DEVICE" = "$MAC_DEVICE" ]; then
  # Without a GPU (no /dev/dri render node) Vulkan is Mesa's llvmpipe, which draws every pixel on
  # the CPU: a smaller desktop there is 2.25x fewer pixels. IDROID_MAC_PANEL overrides either.
  if ls /dev/dri/renderD* >/dev/null 2>&1; then
    MAC_PANEL="${IDROID_MAC_PANEL:-1920x1080@166}"
  else
    MAC_PANEL="${IDROID_MAC_PANEL:-1280x720@166}"
    echo "[idroid] no GPU device (/dev/dri): Vulkan runs on the CPU (llvmpipe), desktop ${MAC_PANEL%@*}" >&2
  fi
  DEVICE_ARGS=(--panel "$MAC_PANEL" --touch-rotate 0)
  WEB_MODE=mac

  # macOS's WindowServer (SkyLight) aborts after 30 s without a Metal device, and unlike iOS it
  # has no CPU fallback. Its device is reims-graphics.bundle (the guest's Metal driver, built
  # with Xcode by the Docker workflow's macOS job, or mounted at
  # /opt/idroid/guest/reims-graphics.bundle) and gpu-host, which carries its commands out on
  # Vulkan: a GPU's driver (docker run --device /dev/dri), or Mesa's llvmpipe on the CPU.
  GPU_ARGS=()
  BUNDLE=""
  for b in /opt/idroid/guest/reims-graphics.bundle /opt/idroid/docker/gpu-bundle-mac/reims-graphics.bundle; do
    if [ -f "$b/Contents/MacOS/reims-graphics" ]; then BUNDLE="$b"; break; fi
  done
  GPU_HOST=/opt/idroid/gpu/bin/gpu-host
  if [ "${IDROID_GPU:-1}" = "0" ]; then
    echo "[idroid] IDROID_GPU=0: no GPU host; macOS will not reach its desktop (no Metal device)" >&2
  elif [ -z "$BUNDLE" ]; then
    echo "[idroid] WARNING: no Metal driver (reims-graphics.bundle) in this image and none mounted at" >&2
    echo "[idroid] /opt/idroid/guest/reims-graphics.bundle: expect 'No suitable Metal devices present'." >&2
    echo "[idroid] The image's macOS bundle comes from the Docker workflow's macOS job." >&2
  elif [ ! -x "$GPU_HOST" ]; then
    echo "[idroid] WARNING: no gpu-host in this image: expect 'No suitable Metal devices present'." >&2
  else
    EXT="$ROOT_DIR/System/Library/Extensions"
    mkdir -p "$EXT" "$STATE/gpu/tmp"
    rm -rf "$EXT/reims-graphics.bundle"
    cp -a "$BUNDLE" "$EXT/reims-graphics.bundle"
    chmod -R a+rX "$EXT/reims-graphics.bundle"
    # IDROID_GPU_ARGS: extra gpu-host flags, such as --trace-draws (docs/development.md).
    GPU_SOCKET="@idroid.gpu"
    GPU_LOG="$STATE/gpu-host.log"
    : > "$GPU_LOG"
    HOME="$STATE/gpu" TMPDIR="$STATE/gpu/tmp" env ${IDROID_GPU_MALLOC_ARENAS:+MALLOC_ARENA_MAX="$IDROID_GPU_MALLOC_ARENAS"} "$GPU_HOST" -v ${IDROID_GPU_ARGS:-} --mode "${MAC_PANEL%@*}" "$GPU_SOCKET" >> "$GPU_LOG" 2>&1 &
    GPU_PID=$!
    for _ in $(seq 1 150); do
      if grep -q "gpu-host: listening on $GPU_SOCKET" "$GPU_LOG" 2>/dev/null; then break; fi
      if ! kill -0 "$GPU_PID" 2>/dev/null; then break; fi
      sleep 0.2
    done
    if grep -q "gpu-host: listening on $GPU_SOCKET" "$GPU_LOG" 2>/dev/null && kill -0 "$GPU_PID" 2>/dev/null; then
      echo "[idroid] GPU host is up ($(grep -m1 -o 'deviceName[^,]*' "$GPU_LOG" || echo 'Vulkan device')); log: $GPU_LOG"
      # What the app gives ikernel with a GPU (Gpu.options): the guest draws through it.
      # (Gpu.serviceOptions and Gpu.addRenderingEnvironment, for a Mac and a driver RenderBox
      # is not let onto.)
      GPU_ARGS=(--gpu "$GPU_SOCKET" --gpu-not cameracaptured
                --system-env RB_DISABLE_GPU=1
                --system-env CA_DISABLE_COMPUTE_BLUR=1
                --system-env CA_DISABLE_BACKDROP_COMPUTE=1
                --system-env CA_DISABLE_COMPUTE_COPY_BASE_MIP=1
                --system-env CA_DISABLE_COMPUTE_DOWNSAMPLE_BLUR=1)
    else
      echo "[idroid] WARNING: the GPU host did not start (no usable Vulkan device?); last lines of $GPU_LOG:" >&2
      tail -n 8 "$GPU_LOG" >&2 || true
      echo "[idroid] macOS will not reach its desktop without a Metal device." >&2
    fi
  fi
  DEVICE_ARGS+=("${GPU_ARGS[@]}")
elif [ -n "${IDROID_IOS_DISPLAY:-}" ]; then
  # Every iOS pixel is drawn on the CPU without a GPU: IDROID_IOS_DISPLAY=780x1688@2 is the
  # iPhone 14's 390-point screen at 2x, 2.25 times fewer of them than at its own 3x (ikernel
  # --phone-display). Swiping between Home Screen pages went from 4.8 to 10.9 frames a second
  # on an A1 with it. Not a default: the status bar lost its clock and a Safari toolbar glyph
  # came out garbled at 2x.
  echo "[idroid] iOS display $IDROID_IOS_DISPLAY (IDROID_IOS_DISPLAY)" >&2
  DEVICE_ARGS=(--phone-display "$IDROID_IOS_DISPLAY")
fi

if [ "$WEB_PORT" != "0" ]; then
  python3 /opt/idroid/docker/web-panel.py \
    --panel-host 127.0.0.1 \
    --panel-port "$PANEL_PORT" \
    --listen-host 0.0.0.0 \
    --listen-port "$WEB_PORT" \
    --mode "$WEB_MODE" &
fi

if [ "$#" -gt 0 ]; then
  exec ikernel --root "$ROOT_DIR" --panel-port "$PANEL_PORT" --refresh "$REFRESH" "${DEVICE_ARGS[@]}" "$@"
fi

# shellcheck disable=SC2086
exec ikernel --root "$ROOT_DIR" --panel-port "$PANEL_PORT" --refresh "$REFRESH" "${DEVICE_ARGS[@]}" ${IDROID_ARGS:-} /sbin/launchd
