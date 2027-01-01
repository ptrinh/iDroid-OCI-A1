#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# scripts/test-entrypoint-ksm.sh IMAGE
# The entrypoint's IDROID_KSM step starts itself again through python (docker/entrypoint.sh).
# This runs the entrypoint's head, up to the end of that step, in the image and checks that
# the arguments come through unchanged and that the process then allows merging
# (PR_GET_MEMORY_MERGE), or says that the kernel is too old for it.
set -euo pipefail
image="${1:?usage: $0 IMAGE}"
out="$(docker run --rm -i -e IDROID_PROFILE=a1 --entrypoint bash "$image" -s <<'INNER' 2>&1
set -eu
awk '{print} seen && /^fi$/ {exit} /IDROID_KSM_DONE=1/ {seen=1}' /opt/idroid/docker/entrypoint.sh > /tmp/head.sh
cat >> /tmp/head.sh <<'TAIL'
python3 -c 'import ctypes; print("merge=%d" % ctypes.CDLL(None).prctl(68, 0, 0, 0, 0))'
echo "ksm=${IDROID_KSM:-} args=$# [$1] [$2]"
TAIL
chmod +x /tmp/head.sh
/tmp/head.sh one "two words"
IDROID_KSM=0 /tmp/head.sh one "two words"
INNER
)"
echo "$out"
[ "$(echo "$out" | grep -c '^ksm=1 args=2 \[one\] \[two words\]$')" = 1 ] || { echo "FAIL: arguments lost with IDROID_KSM=1" >&2; exit 1; }
[ "$(echo "$out" | grep -c '^ksm=0 args=2 \[one\] \[two words\]$')" = 1 ] || { echo "FAIL: IDROID_KSM=0 run" >&2; exit 1; }
if echo "$out" | grep -q 'does not take PR_SET_MEMORY_MERGE'; then
  echo "note: this kernel ($(uname -r)) has no PR_SET_MEMORY_MERGE; the fallback ran"
else
  [ "$(echo "$out" | grep -c '^merge=1$')" = 1 ] || { echo "FAIL: merging not allowed after IDROID_KSM=1" >&2; exit 1; }
  [ "$(echo "$out" | grep -c '^merge=0$')" = 1 ] || { echo "FAIL: merging allowed with IDROID_KSM=0" >&2; exit 1; }
fi
echo "ok"
