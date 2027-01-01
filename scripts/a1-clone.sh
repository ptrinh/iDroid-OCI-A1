#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Experimental. Makes one more machine out of an installed one without a second copy of the
# system: the new machine's read-only system files are hard links to the first one's, and
# only what a machine writes (its Data volume) is copied. Both machines live in ONE Docker
# volume, each in a folder of its own, and a container is given its folder with
# --mount ...,volume-subpath=. Hard links cannot cross volumes, which is why it is one volume.
#
#   scripts/a1-clone.sh VOLUME FROM TO [mac|ios]
#
#   # the first machine, installed into the folder "m1" of the volume "idroid-macs":
#   docker volume create idroid-macs
#   docker run --rm -v idroid-macs:/v alpine mkdir /v/m1
#   docker run -dt --name mac1 ... --mount type=volume,src=idroid-macs,dst=/data,volume-subpath=m1 \
#     -e IDROID_PROFILE=a1 -e IDROID_DEVICE=MacBookAir10,1 ghcr.io/ptrinh/idroid-oci-a1:latest
#   # ... let it install, sign in once, restart it once, then stop it:
#   docker stop mac1
#   scripts/a1-clone.sh idroid-macs m1 m2 mac
#   docker run -dt --name mac2 ... --mount type=volume,src=idroid-macs,dst=/data,volume-subpath=m2 ...
#
# Measured on an A1 with macOS (docs/oci-a1.md): the first machine's folder was 31 GB, the
# clone added 7.7 GB (4.7 GB of it a trash folder that machine happened to hold); the clone
# booted, signed in and ran beside the first, and charged 0.9 GB of file pages to its
# container where the first charged 2.4 GB, because the kernel keeps one copy of a file that
# two containers read through hard links.
#
# Rules that follow from the files being shared:
#   - Stop the machine you clone FROM first.
#   - All machines that share files must run the SAME image. fwprep rewrites some system
#     files in place at every start (job lists, the shared cache's patches): with one image
#     every container writes the same bytes, with two images one would change the files
#     under the other. To update: stop them all, pull, start them one after another.
#   - A machine that must stand alone again: copy its folder out (cp -a breaks no link, so
#     use "cp -a --no-preserve=links" into another volume).
#
# The clone is given a new hardware identity: its record is removed, and fwprep draws a new
# serial number, UUID, ECID and MAC addresses at the clone's first start. (That step is from
# reading fwprep, tools/fwprep/device_identity.go; the measured clone kept the source's.)
# Pass IDROID_CLONE_KEEP_IDENTITY=1 to keep the source's identity.
#
# Needs Docker 26 or later (volume-subpath).
set -euo pipefail

[ "$#" -ge 3 ] || { sed -n '3,12p' "$0" >&2; exit 2; }
VOL="$1"; FROM="$2"; TO="$3"; KIND="${4:-mac}"
IMAGE="${IDROID_IMAGE:-ghcr.io/ptrinh/idroid-oci-a1:latest}"
case "$FROM$TO" in */*|*..*) echo "FROM and TO are folder names in the volume, without slashes" >&2; exit 2 ;; esac

# What a machine writes, by system. macOS: the Data volume's folders (kernel/path.cpp,
# firmlink_root) and what the entrypoint and fwprep rewrite at every start. iOS: /private/var
# is the Data volume; the rest of "/" is the read-only system.
case "$KIND" in
  mac)
    ROOT=mac/root
    PRIVATE="Users private Applications Library opt AppleInternal cores pkg
      System/Library/Caches System/Library/Assets System/Library/PreinstalledAssets
      System/Library/AssetsV2 System/Library/PreinstalledAssetsV2
      System/Library/CoreServices/CoreTypes.bundle/Contents/Library System/Library/Speech
      usr/local usr/libexec usr/share/snmp Volumes
      System/Library/LaunchDaemons System/Library/LaunchAgents System/Library/Extensions
      System/Volumes/VM System/Volumes/Update System/Volumes/xarts System/Volumes/iSCPreboot
      System/Volumes/Hardware System/Volumes/Data" ;;
  ios)
    ROOT=root
    PRIVATE="private/var usr/libexec usr/local Library System/Library/Caches
      System/Library/LaunchDaemons Developer" ;;
  *) echo "the fourth argument is mac or ios" >&2; exit 2 ;;
esac

if [ -n "$(docker ps -q --filter "volume=$VOL")" ]; then
  echo "a1-clone: note: containers are using $VOL; the one on '$FROM' must be stopped" >&2
fi

# shellcheck disable=SC2086
docker run --rm -i --entrypoint bash -v "$VOL:/v" \
  -e CS="/v/$FROM" -e CT="/v/$TO" -e CR="$ROOT" -e KEEP="${IDROID_CLONE_KEEP_IDENTITY:-0}" \
  "$IMAGE" -s -- $PRIVATE <<'EOF'
set -u
: "${CS:?}" "${CT:?}" "${CR:?}"
case "$CT" in /v/?*) ;; *) echo "bad target $CT" >&2; exit 1 ;; esac
[ -d "$CS/$CR" ] || { echo "no installed system at $CS/$CR" >&2; exit 1; }
[ -e "$CT" ] && { echo "target $CT exists" >&2; exit 1; }
top="${CR%%/*}"
if [ "$top" != "$CR" ]; then side="$CS/$top"; tside="$CT/$top"; else side="$CS"; tside="$CT"; fi
mkdir -p "$tside"
# Everything beside the root (state, logs, the shader cache) is the machine's own: copied.
for e in "$side"/* "$side"/.[!.]*; do
  [ -e "$e" ] || continue
  [ "$e" = "$CS/$CR" ] && continue
  [ "$(basename "$e")" = firmware ] && continue
  cp -a "$e" "$tside/"
done
# The root: hard links, then real copies of what a machine writes.
cp -al "$CS/$CR" "$CT/$CR"
for p in "$@"; do
  [ -n "$p" ] || continue
  if [ -e "$CS/$CR/$p" ] && [ ! -L "$CS/$CR/$p" ]; then
    rm -rf "${CT:?}/${CR:?}/${p:?}"
    cp -a "$CS/$CR/$p" "$CT/$CR/$p"
  fi
done
for e in "$CS/$CR"/* "$CS/$CR"/.[!.]*; do
  if [ -f "$e" ] && [ ! -L "$e" ]; then
    b="$(basename "$e")"
    rm -f "${CT:?}/${CR:?}/${b:?}"
    cp -a "$e" "$CT/$CR/"
  fi
done
if [ "$KEEP" != "1" ]; then
  rm -f "${CT:?}/${CR:?}/private/var/db/idroid/device-identity"
fi
echo "cloned $CS -> $CT (hard links are counted once, in the source):"
du -sh "$CS" "$CT"
EOF
