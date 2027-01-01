#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# The host's side of running several iDroid containers in less memory: compressed swap in
# RAM (zram) and same-page merging (KSM). Both are the Linux kernel's and are switched by
# root on the HOST; a container cannot switch them. docs/oci-a1.md has the measurements.
#
#   sudo scripts/a1-host-memory.sh on        [zram] [ksm]   switch on (both when none is named)
#   sudo scripts/a1-host-memory.sh off       [zram] [ksm]   switch off again
#        scripts/a1-host-memory.sh status                   what is on, and what it saves
#   sudo scripts/a1-host-memory.sh park NAME [SIZE]         push an idle container out to swap
#   sudo scripts/a1-host-memory.sh install   [zram] [ksm]   "on" at every boot (a systemd unit)
#   sudo scripts/a1-host-memory.sh uninstall                remove that unit (does not switch off)
#
# Settings (environment):
#   IDROID_ZRAM_SIZE   size of the swap device, e.g. 12G. Default: half of the host's memory.
#                      It is the most that can be swapped out, not memory taken: an empty
#                      device costs nothing.
#   IDROID_ZRAM_ALGO   zstd (default) or lz4, lzo-rle...
#   IDROID_KSM_PAGES   pages ksmd looks at each time it wakes (default 500)
#   IDROID_KSM_SLEEP   milliseconds it sleeps between (default 50)
#
# Nothing here survives a reboot unless "install" is used. "off" undoes "on": the swap
# device is emptied back into memory (which must have room for it) and removed, and ksmd
# stops (pages already merged stay merged until they change or their processes end).
set -euo pipefail

LABEL=idroid-zram
UNIT=/etc/systemd/system/idroid-host-memory.service
KSM=/sys/kernel/mm/ksm

die() { echo "a1-host-memory: $*" >&2; exit 1; }
need_root() { [ "$(id -u)" = 0 ] || die "run as root (sudo) for '$1'"; }

zram_dev() {
  # Our device is the swap area labelled $LABEL; none printed when there is none.
  local d
  for d in /dev/zram[0-9]*; do
    [ -b "$d" ] || continue
    # lsblk reads udev's record, which needs no root; blkid reads the device.
    if [ "$(lsblk -ndo LABEL "$d" 2>/dev/null || true)" = "$LABEL" ] \
      || [ "$(blkid -o value -s LABEL "$d" 2>/dev/null || true)" = "$LABEL" ]; then echo "$d"; return 0; fi
  done
  return 0
}

zram_on() {
  local dev size
  dev="$(zram_dev)"
  if [ -n "$dev" ] && grep -q "^$dev " /proc/swaps; then echo "zram: already on ($dev)"; return 0; fi
  modprobe zram 2>/dev/null || [ -e /sys/class/zram-control ] \
    || die "no zram module for kernel $(uname -r) (Ubuntu: apt install linux-modules-extra-$(uname -r))"
  size="${IDROID_ZRAM_SIZE:-$(awk '/^MemTotal:/{printf "%dM", $2/2048}' /proc/meminfo)}"
  if [ -z "$dev" ]; then
    # A device the module has just made is busy for a moment (udev is looking at it), and
    # zramctl then fails with "failed to reset: Device or resource busy": wait, and try again.
    udevadm settle 2>/dev/null || true
    for _ in 1 2 3 4 5 6; do
      dev="$(zramctl --find --size "$size" --algorithm "${IDROID_ZRAM_ALGO:-zstd}" 2>/dev/null)" && [ -n "$dev" ] && break
      dev=""; sleep 1
    done
    [ -n "$dev" ] || die "zramctl could not set up a device"
    mkswap -L "$LABEL" "$dev" >/dev/null
  fi
  swapon --priority 100 "$dev"
  echo "zram: on, $dev, $size, ${IDROID_ZRAM_ALGO:-zstd}"
}

zram_off() {
  local dev
  dev="$(zram_dev)"
  [ -n "$dev" ] || { echo "zram: not on"; return 0; }
  if grep -q "^$dev " /proc/swaps; then swapoff "$dev"; fi
  zramctl --reset "$dev"
  echo "zram: off ($dev removed)"
}

ksm_on() {
  [ -w "$KSM/run" ] || die "this kernel has no KSM ($KSM/run)"
  echo "${IDROID_KSM_PAGES:-500}" > "$KSM/pages_to_scan"
  echo "${IDROID_KSM_SLEEP:-50}" > "$KSM/sleep_millisecs"
  echo 1 > "$KSM/run"
  echo "ksm: on, ${IDROID_KSM_PAGES:-500} pages every ${IDROID_KSM_SLEEP:-50} ms"
}

ksm_off() {
  [ -w "$KSM/run" ] || { echo "ksm: not in this kernel"; return 0; }
  # Stop ksmd and leave what is merged as it is: the pages part again as they are written to
  # or their processes end. Not "2" (unmerge): that gives every process its own copy of each
  # merged page, also of pages that processes shared since their fork before KSM ever ran.
  # Two macOS containers went from 1.8 GB of anonymous memory each to 4.4 GB that way, 1.6 GB
  # more than they held before KSM was switched on.
  echo 0 > "$KSM/run"
  echo "ksm: off (ksmd stopped; merged pages stay merged until they change or their processes end)"
}

mb() { awk -v v="$1" 'BEGIN{printf "%d MB", v/1048576}'; }

status() {
  local dev
  dev="$(zram_dev)"
  if [ -n "$dev" ] && grep -q "^$dev " /proc/swaps; then
    # mm_stat: orig_data_size compr_data_size mem_used_total ...
    read -r orig _ used _ < "/sys/block/${dev#/dev/}/mm_stat"
    echo "zram: on, $dev: $(mb "$orig") swapped out, held in $(mb "$used")"
  else
    echo "zram: off"
  fi
  if [ -r "$KSM/run" ]; then
    local run shared sharing
    run="$(cat "$KSM/run")"; shared="$(cat "$KSM/pages_shared")"; sharing="$(cat "$KSM/pages_sharing")"
    local page; page="$(getconf PAGESIZE)"
    if [ "$run" = 1 ] || [ "$shared" != 0 ]; then
      # "mappings" counts a page once for every process that maps it, so pages that forked
      # processes already shared are in it: the memory saved is less (see docs/oci-a1.md).
      echo "ksm: $([ "$run" = 1 ] && echo on || echo stopped), $(mb $((sharing * page))) of mappings merged into $(mb $((shared * page))), $(cat "$KSM/full_scans") full scans"
    else
      echo "ksm: off"
    fi
  else
    echo "ksm: not in this kernel"
  fi
  [ -e "$UNIT" ] && echo "at boot: $(grep -m1 '^ExecStart=' "$UNIT" | cut -d= -f2-)" || echo "at boot: nothing installed"
}

park() {
  # Ask the kernel to take SIZE (default: as much as it can) of an idle container's memory
  # back: file pages are dropped, the rest goes to swap. What the container touches next
  # comes back a page at a time.
  local name="$1" size="${2:-64G}" id cg
  id="$(docker inspect -f '{{.Id}}' "$name")" || die "no container $name"
  cg="/sys/fs/cgroup/system.slice/docker-$id.scope"
  [ -w "$cg/memory.reclaim" ] || cg="$(find /sys/fs/cgroup -type d -name "*$id*" | head -n 1)"
  [ -w "$cg/memory.reclaim" ] || die "no memory.reclaim for $name (cgroup v2 and Linux 5.19 or later)"
  local before after
  before="$(cat "$cg/memory.current")"
  # The write fails with EAGAIN when less than SIZE could be taken: that is the usual end.
  echo "$size" > "$cg/memory.reclaim" 2>/dev/null || true
  after="$(cat "$cg/memory.current")"
  echo "$name: $(mb "$before") -> $(mb "$after") in memory, $(mb "$(cat "$cg/memory.swap.current")") in swap"
}

parts() {
  # "zram ksm" when none is named.
  if [ "$#" -eq 0 ]; then echo "zram ksm"; else echo "$*"; fi
}

cmd="${1:-status}"
[ "$#" -gt 0 ] && shift
case "$cmd" in
  on)
    need_root on
    for p in $(parts "$@"); do
      case "$p" in zram) zram_on ;; ksm) ksm_on ;; *) die "unknown part: $p (zram, ksm)" ;; esac
    done ;;
  off)
    need_root off
    for p in $(parts "$@"); do
      case "$p" in zram) zram_off ;; ksm) ksm_off ;; *) die "unknown part: $p (zram, ksm)" ;; esac
    done ;;
  status) status ;;
  park)
    need_root park
    [ "$#" -ge 1 ] || die "park NAME [SIZE]"
    park "$@" ;;
  install)
    need_root install
    self="$(readlink -f "$0")"
    install -m 755 "$self" /usr/local/sbin/a1-host-memory.sh
    {
      echo "[Unit]"
      echo "Description=iDroid: compressed swap and same-page merging for the host"
      echo "After=local-fs.target"
      echo "[Service]"
      echo "Type=oneshot"
      echo "RemainAfterExit=yes"
      for v in IDROID_ZRAM_SIZE IDROID_ZRAM_ALGO IDROID_KSM_PAGES IDROID_KSM_SLEEP; do
        [ -n "${!v:-}" ] && echo "Environment=$v=${!v}"
      done
      echo "ExecStart=/usr/local/sbin/a1-host-memory.sh on $(parts "$@")"
      echo "[Install]"
      echo "WantedBy=multi-user.target"
    } > "$UNIT"
    systemctl daemon-reload
    systemctl enable idroid-host-memory.service >/dev/null
    echo "installed: $UNIT (runs 'on $(parts "$@")' at boot). Not switched on now: run 'on'." ;;
  uninstall)
    need_root uninstall
    systemctl disable idroid-host-memory.service >/dev/null 2>&1 || true
    rm -f "$UNIT" /usr/local/sbin/a1-host-memory.sh
    systemctl daemon-reload
    echo "uninstalled (what is on stays on until 'off' or a reboot)" ;;
  *) die "usage: $0 on|off|status|park|install|uninstall (see the head of this file)" ;;
esac
