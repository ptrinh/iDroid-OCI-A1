# Oracle Cloud A1: measurements

The measurements behind the `a1` profile's defaults. The guide to installing and running is in
[README.md](../README.md).

**Measured on an A1** (4 cores, with a Windows VM under emulation taking 2 of them and other
containers running; every iDroid container at `--cpus 2 --cpu-shares 16`):

*The viewer.* It used to turn every frame into a JPEG whether or not a browser was connected,
and was the busiest process of an idle iOS container: 3.7% of a core (74 s of CPU in 33
minutes, SpringBoard 25 s). Now a frame is encoded only for a viewer, and with none the panel
link is closed, so `ikernel` stops reading the picture out. CPU time of `web-panel.py` in ms a
second, with a stand-in for the panel link sending 4 pictures in turn:

| panel, frames/s sent | before, no viewer | after, no viewer | before, 1 viewer | after, 1 viewer |
| --- | --- | --- | --- | --- |
| 1170x2532 (iPhone), 1 | 42 | 1 | 43 | 36 |
| 1170x2532 (iPhone), 30 | 893 | 0 once the link is closed | 947 (21 f/s reach the browser) | 979 (26 f/s) |
| 1170x2532, `IDROID_WEB_FPS=15` | | | | 550 |
| 1280x720 (macOS), 30 | 228 | 0 once the link is closed | 229 | 165 |
| 1280x720, `IDROID_WEB_FPS=15` | | | | 91 |

Its resident memory fell from 78 to 61 MB (iPhone) and from 60 to 37 MB (macOS).

*iOS.* A fresh install with this branch (v0.15.1) reaches the Home Screen: about 20 minutes
from `docker run` on 2 CPUs (download, `fwprep`, then the first boot's caches). A few minutes
later, with no viewer, the container took 35 ms of CPU a second (147 processes, 3.2 GB of
anonymous memory, still falling) and `web-panel.py` none; an iOS container of the upstream
image beside it, up for hours with 83 processes, took 60 ms a second, of which the viewer was
the largest part. The two are different installs at different ages, so read the pair as a
rough guide, not as a like-for-like test.

*iOS, what the `a1` profile leaves out.* One root (v0.15.1, online through `idroid-daemon`,
Reduce Motion and Reduce Transparency on), restarted under each setting at `--cpus 2
--cpu-shares 16 -m 6g`; the other containers of the host were not quiet throughout (the macOS
one was at two cores for some runs), so read small differences as noise.

| | no jobs left out | `a1` default (`IDROID_IOS_DISABLE_JOBS`, 8 labels) | with `IDROID_IOS_TRIM=services` (21 more) |
| --- | --- | --- | --- |
| 2.5 minutes after the first frames: processes | 164 | 130 | 102 |
| anonymous memory then | 3.2 GB | 2.3 GB | 1.8 GB |
| idle CPU then | 25 ms a second | 16 ms a second | 12 ms a second |
| 5 minutes after: processes, memory, idle CPU | 117, 2.6 GB (another boot) | 84 to 86, 1.8 GB, 15 to 24 ms a second | 96, 1.8 GB (idle CPU not measured cleanly) |

The default has been 6 labels since: `com.apple.sharingd` and `com.apple.nanoregistryd` are kept.
Two copies of one root side by side (2027-01-02, `IDROID_IOS_TRIM=motion`): with the 8 labels
Safari's share sheet came up empty, with the 6 it listed its apps and actions. The two cost about
470 MB (3057 against 2590 MB of anonymous memory, 159 against 143 processes, one sample each).
`fwprep`'s notes say a first boot without `nanoregistryd` can stop at the Apple logo; that was not
tried here. With `deviceaccessd` and `intelligentroutingd` left out, Settings and Control Center
open took 14 to 61 ms of CPU a second, so neither spun.

Each of the eight labels was also left out alone: none changed the idle CPU. The Face
ID daemon (`com.apple.biometrickitd.pearl`) must stay: without it launchd, SpringBoard and
backboardd spin (1.7 cores with nobody touching the phone).

*iOS, Maps' daemons.* With `IDROID_IOS_TRIM=services` as it was (`locationd` and `geod` left
out, Maps' own daemons left in) a freshly installed iPhone was idle after its first boot
(40 ms of CPU a second) and never after its second: 1.5 cores for the 20 minutes it was
watched, `launchd` alone 0.9 of one, with `navd`, a MapKit service and `logd` behind it.
Started again with five more labels left out (`com.apple.navd`, `com.apple.Maps.mapssyncd`,
`com.apple.maps.destinationd`, `com.apple.Maps.geocorrectiond`, `com.apple.geoanalyticsd`) the
same root took 13 ms a second two minutes after its Home Screen. The five are now part of
`services` (26 labels). Which of the five would be enough alone has not been separated, and
it was one root on one day (2027-01-01). They are not the whole of it: a second iPhone
started beside that one with the same five left out (a hard-link clone of it with a new
identity, see "Several machines" below) kept about one core busy for the hour it ran,
`launchd` 0.7 of it and a MapKit service (`com.apple.MapKi...`, an XPC service and not a
launchd job, so no label leaves it out) most of the rest, while the first stayed at 10 ms a
second. Whether the clone, its new identity or chance made the difference is not known.

*iOS, drawing.* Scripted swipes between Home Screen pages, two pulls of Notification Centre
and opening Settings (27 s), counted as the frames the panel link read (`--log frames`). In
every run the link read all but a few of the frames iOS drew, so iOS's picture is limited by
drawing on the CPU, not by the link.

| | frames a second |
| --- | --- |
| as installed | 4.2 |
| `IDROID_LINK_PACE=1` | 5.1 (no clear gain; not set for iOS) |
| Reduce Motion and Reduce Transparency (`IDROID_IOS_TRIM=motion`) | 6.2 to 6.9 |
| `a1` default jobs, the phone's own 1170x2532 at 3x | 4.8 |
| the same with `IDROID_IOS_DISPLAY=780x1688@2` | 10.9 |

At 2x the status bar showed no clock and one Safari toolbar glyph was garbled, so it is a
setting and not a default. With Reduce Transparency the Today view's edges showed stripes
where the blur would be.

*macOS.* It installs and runs there, on both bases this branch has had. A fresh install with
this branch (v0.15.1): 14 GB downloaded at 70 to 90 MB/s, about 10 minutes of `fwprep` on 2
CPUs, a slow first boot and first sign-in (several minutes at 2 cores while the icon and
Spotlight caches are made, 6.8 GB of anonymous memory, of which `gpu-host` 4.2 GB), then the
desktop; Terminal opens and takes typing. The password is `darwin`. (Those figures are from
before the changes described below.)

The three columns below are one macOS root (installed by v0.15.1, signed in before, desktop
widgets hidden, its shader cache warm) started under each image in turn at
`--cpus 2 --cpu-shares 16` with `LP_NUM_THREADS=2` and no viewer attached. They were taken
after the Windows VM was removed from the host, so they do not compare with the tables above,
which were taken with it; an idle iOS container and two small services were the only other
load (load average 0.3 to 1.5). The earlier base's memory and idle rows are from its boots at
4 llvmpipe threads: its boot at 2 threads came after the newer build had replaced the shader
cache, and was a cold one.

| | image of 2026-12-17 (the earlier base) | v0.15.1 before the changes below (`28793b2d`) | this branch, `IDROID_PROFILE=a1` |
| --- | --- | --- | --- |
| processes at the desktop, a Terminal window open | 141 | 232 to 233 | 158 to 160 |
| CPU, idle there | 5 to 8 ms a second | 11 ms a second | 10 to 11 ms a second |
| anonymous memory of the container | 2.4 GB | 4.5 GB | 3.4 to 3.5 GB |
| of which `gpu-host` | 0.85 GB | 1.15 GB | 1.03 GB |
| dragging the Terminal window (10 s round a closed loop, 3 runs) | 3.6 to 4.3 frames a second, 1.56 to 1.59 cores | 3.2 to 3.9 frames a second (two boots), 1.56 to 1.59 cores | 16.8 to 18.2 frames a second (two boots), 1.50 to 1.54 cores |

*Where the frames went.* This image's GPU host has no display to show a surface on, so every
picture leaves by the panel link: the link's thread makes the front surface current for the
CPU, which waits in `gpu-host` for the frame to finish and be written to the surface's pages,
and sends the pixels to the viewer. A swap shown that way was done the moment it was given, so
nothing held WindowServer: during the drag it drew 20 to 30 frames a second into llvmpipe,
and the link read 2 to 4 of them, each read standing some 400 ms behind the frames queued
after its own. `--log frames` (`IDROID_ARGS`) now says so once a second:

```
frames: panel: 3 reads of 26 changes in 1227 ms, 3 sent, 0 the same; locking 1222 ms (longest 521), converting 1 ms, writing 3 ms
```

Both bases have this, and at `LP_NUM_THREADS=2` they are close; with llvmpipe's default 4
threads on the 2 CPUs the earlier base read 3.0 to 6.7 frames a second and v0.15.1 2.0 to 2.8
(its WindowServer hands over 20 to 24 command buffers a second against 17 to 19, so each read
waits behind more). The fix is in `ikernel` and is on for macOS in this image
(`IDROID_LINK_PACE`, 0 to turn it off): a swap shown by the link is done once a client of the
link has read it (or after 250 ms, or at once when the link has no client), and the compositor
is held while the swap before is still being read, so it draws one frame ahead of the reader
and no more. The drag takes the CPU it took: the frames that were drawn and never seen are
the ones now shown.

*Where the memory went.* Not to the GPU stack: `gpu-host` differs by 0.3 GB between the bases.
It went to processes. Each guest process costs about 30 MB of anonymous memory before it does
anything, and upstream's `fwprep` lists grew between the two bases: widgets (`chronod`), App
Intents (`linkd`), Photos, iCloud (`cloudd`), Software Update, location, background activity
scheduling (`dasd`) and asset downloads are no longer left out, and System Settings' agent
starts at login and loads each pane's extension. That is right for the Android app and costs
this host 232 processes where the earlier base ran 141. Under `IDROID_PROFILE=a1`
`fwprep` is told to leave those jobs out again (`IDROID_MAC_DISABLE_JOBS`; all but `linkd`,
without which the Dock's Apps launcher opens its window and lists no app; `duetexpertd`,
which the profile left out as well for a while, does the same) and to start the
others on demand (`IDROID_MAC_LAZY_JOBS`); set either variable, empty for none, to choose
otherwise. The root is pruned again at the next start whenever the lists change.

*The first boot.* With no shader cache yet (a new root, or a new image: the cache is keyed to
the build) llvmpipe compiles every shader in `gpu-host`: the first frame comes after 200 s
instead of 15, and what LLVM allocated stays in the process. At the desktop after such a boot
`gpu-host` held 4.9 GB of anonymous memory (8.2 GB for the container, which is why 9 GB is
the least to give macOS); with one malloc arena (`MALLOC_ARENA_MAX=1`, the profile's
`IDROID_GPU_MALLOC_ARENAS`) it held 3.5 GB at the same frame rate. Restart the container once
after the first sign-in: the next boot reads the cache and `gpu-host` stays near 1 GB.

Looked at and ruled out as causes: the root and its preferences (one root for all columns);
Mesa and LLVM (25.0.7 and 19 in both images); the two `CA_DISABLE_COMPUTE_*` variables v0.15.1
adds to WindowServer's environment (2.8, 2.0, 2.1 frames a second with them, 3.6, 2.1, 2.2
without); the guest's Metal bundle (wire version 3 in both; the earlier one put into the newer
image gave 3.3 to 4.9 frames a second on one boot and is not a supported pairing); glibc
holding freed memory (`malloc_trim` returned 8 MB of the 3.2 GB in use). Which upstream commit
moved the unpaced frame rate from 5 to 2.5 was not bisected, since the pacing removes the
mechanism in either. `reduceTransparency` does take effect (the menu bar is opaque). Desktop
widgets, which the earlier base never drew (it left `chronod` out), cost the unpaced drag half
its frames (1.1 to 1.5 a second with them, 2.2 to 2.5 hidden, at 4 threads); paced it is 17.4
to 18.1 with them shown. Leaving `chronod` out as well (a start with it added to
`IDROID_MAC_DISABLE_JOBS`) ran 152 processes and about 0.2 GB less in the guest; the profile
keeps it, started on demand, so that widgets still work.

Not explained: the first start after `fwprep` prunes the jobs again (a newer image, or changed
lists) comes up without its menu bar and with 0.4 to 0.8 GB more shared memory in surfaces.
The start after that is as in the table, so restart once after changing image or lists.

At the login window `audiomxd` and `configd` keep about 1.2 cores busy for as long as nobody
is signed in (`audiomxd` asks `configd` for its changed keys about 1200 times a second). It
stops at sign-in, and it is macOS's own doing on hardware that is not Apple's:
[Pectin](https://github.com/Cosmo/pectin), which boots the same build on a Raspberry Pi 5
under Apple's kernel, documents the same. So sign in after a start and lock the screen
(Control-Command-Q) rather than leave the login window up. Installing the app's audio driver
did not change it.

`LP_NUM_THREADS` with 2 CPUs allowed (earlier base, the same drag, three runs each):

| `LP_NUM_THREADS` | frames a second | CPU of the container, cores | of which `gpu-host` |
| --- | --- | --- | --- |
| 0 | 2.7 to 3.6 | 1.14 to 1.21 | 1.1 |
| 1 | 2.0 to 2.7 | 1.10 to 1.17 | 1.1 |
| 2 | 3.4 to 4.4 | 1.48 to 1.49 | 1.5 |
| 3 | 3.1 to 3.9 | 1.46 to 1.50 | 1.5 to 1.6 |
| unset (4 threads) | 3.6 to 4.0 | 1.47 to 1.50 | 1.5 to 1.6 |

With 2 CPUs allowed nothing above 2 threads buys a frame, and fewer cost a quarter of them:
the setting matters where more cores are allowed than 2 (the 8-core numbers above). No guest
process died of an instruction the Neoverse-N1 lacks in any of these runs.

A root an older image prepared is brought up to date at each start (`fwprep registry` and
`fwprep job`); the earlier base's root booted under this one only after that.

## Several machines: memory that is shared or put away

Measured on an A1 (kernel 7.0.0-1020-oracle, Docker 29.10) on 2027-01-01 with two macOS
containers side by side, each at `--cpus 2 --cpu-shares 16 -m 9g`, signed in, at the desktop
with 125 processes, on one image. The second machine was a hard-link clone of the first (see
below), so the two had one identity. The host also ran an iPhone container in use and a third
macOS container that another test restarted several times, so host-wide figures moved by
themselves: the figures here are each container's own (its cgroup's `memory.current`,
`memory.stat` and `cpu.stat`) unless it says otherwise. One run of each; no repeats.

*Where one machine's memory is.* At the desktop, four minutes after signing in:

| | one Mac | the second Mac beside it (a clone) |
| --- | --- | --- |
| anonymous memory | 2.75 GB | 2.78 GB |
| file pages charged to the container | 2.43 GB | 0.90 GB |
| of which mapped | 1.06 GB | 0.49 GB |
| kernel memory (page tables, stacks) | 0.36 GB | 0.36 GB |
| idle CPU | 5 ms a second | 4 to 5 ms a second |

*Compressed swap on the host (zram).* `scripts/a1-host-memory.sh on zram` makes a swap device
in RAM, half the host's memory in size, compressed with zstd. Nothing about the containers
has to change: `docker run -m 9g` with no `--memory-swap` already lets a container swap as
much again (`memory.swap.max` was 9 GB). With memory to spare nothing is swapped. `park NAME`
asks the kernel to take a container's memory back now (`memory.reclaim` of its cgroup), as it
would do by itself for the least recently used pages when memory ran short. Parking the
second Mac while it sat idle (KSM off; the container held 4.4 GB of anonymous memory at that
point, more than the 2.8 GB above, for the reason given under KSM):

| | in memory | in swap | zram's own memory | took |
| --- | --- | --- | --- | --- |
| before | 5.43 GB | 0 | | |
| `park` 2 GB | 3.45 GB | 1.89 GB | 0.25 GB | 11 s |
| `park` all | 0.42 GB (kernel memory only) | 4.85 GB | 0.79 GB | 21 s more |
| 60 s later, untouched | 0.57 GB | 4.77 GB | 0.79 GB | |
| after three actions at the desktop | 0.86 GB | 4.65 GB | 0.78 GB | |

So an idle Mac that is put away costs about 1.2 GB (0.4 GB that cannot be swapped and 0.8 GB
of compressed pages) and stays put away: idle, it took 0.15 GB back in a minute. Coming back
to it, the action timed was a click on the desktop and Command-N (a Finder window), until the
picture stopped changing:

| | until the picture settled | CPU for the action | major page faults |
| --- | --- | --- | --- |
| not parked (warm) | 2.05 to 2.07 s | 2.9 to 3.4 s | 1 to 200 |
| first action after `park` 2 GB | 2.81 s | 3.4 s | 15,716 |
| first action after `park` all | 2.56 s | 3.4 s | 30,970 |
| the action after that | 2.05 s | 2.9 s | 774 |

Half a second to three quarters on the first action, and half a second of CPU to decompress;
after that it is as before. Parking with no swap device at all (the first try, when zram had
failed to start) only drops file pages: 4.55 GB to 2.73 GB in 3 s, and the next action took
2.30 s.

*KSM (same-page merging).* Linux merges identical anonymous pages of processes that allow it.
`IDROID_KSM=1` (the `a1` profile's default) makes every process of the container allow it:
the entrypoint calls `prctl(PR_SET_MEMORY_MERGE)` once before it starts anything, and the
setting is inherited. No privilege is needed (the call returned 0 in an unprivileged
container). It only allows: nothing is merged, and nothing else changes, until the host runs
KSM (`scripts/a1-host-memory.sh on ksm`). Both Macs ran with it from their first boot, with
KSM off on the host, and the figures of the table above are from that state.

| | anonymous memory, first + second Mac | ksmd |
| --- | --- | --- |
| KSM off | 2.75 + 2.78 = 5.5 GB | 0 |
| KSM on, after 4 minutes at 2000 pages every 20 ms (5 full scans) | 1.71 + 1.85 = 3.6 GB | not measured at this pace |
| then at the script's pace, 500 pages every 50 ms | 1.70 + 1.85 GB | 58 to 67 ms of CPU a second |

About 2 GB less for the pair, a third, at 6% of a core for as long as KSM runs; the Macs'
own idle CPU (5 ms a second each) and the timed action (2.05 s, 2.9 to 3.0 s of CPU) did not
change. How much of the 2 GB is merged inside one container and how much between the two was
not separated. `/sys/kernel/mm/ksm` itself said far more: 1.36 million mappings (5.3 GB)
merged into 72,000 pages, `general_profit` 5.1 GB. It counts a page once for every process
that maps it, and guest processes here already share pages with the `ikernel` they were
forked from, so that figure is not memory saved.

The same reason makes un-merging expensive: writing 2 to `/sys/kernel/mm/ksm/run` gave every
process a copy of its own of each merged page, and the two Macs went to 4.34 and 4.40 GB of
anonymous memory, 1.6 GB each above where they were before KSM. (That the fork-shared pages
are the cause is an inference from these numbers.) The script's `off ksm` therefore only
stops ksmd and leaves merged pages merged; restart a container to have it as it was.

KSM lets one container learn, by timing writes, whether another holds a page with given
contents. Between machines of one team that may not matter; do not run it between tenants who
must not learn about each other.

*One copy of the system (hard links).* Every machine's volume holds the whole system: for
this Mac 26 GB, of which `System` 23 GB (the dyld shared cache in it 6.8 GB) and `usr` 2 GB,
none of which the guest can write (by `ikernel`'s code, which refuses writes outside the
Data volume's folders; not put to a test here). `scripts/a1-clone.sh` makes a second machine in the same Docker volume whose system
files are hard links to the first one's and whose Data-volume folders are copies; each
container mounts its own folder of the volume (`volume-subpath`). Neither overlayfs nor a
mount inside the container is possible without more privileges than the containers have, and
hard links need none.

| | first machine | the clone |
| --- | --- | --- |
| disk | 31 GB | 7.7 GB more (4.7 GB of it a trash folder the source happened to hold) |
| boots, signs in, runs beside the first | | yes (the 25 minutes of the tests above) |
| file pages charged to the container | 2.43 GB | 0.90 GB |

The kernel keeps one copy of a file's pages however many containers read it through hard
links, which is where the second container's 1.5 GB went. Two separate installs side by side
were not measured (the disk had no room for a second full copy), so "a second install would
charge about what the first does" is an inference. The clone in this test kept the source's
identity; the script removes the identity record so that `fwprep` draws a new one (seen with
the iPhones below: two serial numbers). `fwprep` rewrites some system files in place at every
start (job lists, the shared cache's patches), so machines that share files must run one
image and be stopped together to change it. That is why it is a script to run on purpose and
not a default.

*iOS.* The same on 2027-01-01 with two iPhones (`-m 6g`, the image of that day with
`IDROID_KSM` at its default, navd and Maps' daemons left out as described above): one
installed afresh (14 minutes from `docker run` to SpringBoard), the second made from it by
`scripts/a1-clone.sh ... ios`. The host was busier than for the Macs (four Windows containers
of another test, load 2 to 10). The first iPhone was idle (10 to 13 ms of CPU a second);
the clone never was (about one core, see "iOS, Maps' daemons"), so its CPU figures are left
out and its memory figures are of a machine that is not at rest.

| | first iPhone | the clone beside it |
| --- | --- | --- |
| disk | 22 GB | 3.2 GB more |
| serial number | JFTRQH1QUELH | HGFJGU0TF3K4 (drawn by `fwprep` at the clone's first start) |
| processes | 79 | 81 |
| anonymous memory | 1.45 GB | 1.48 GB |
| kernel memory | 0.23 GB | 0.25 GB |
| file pages charged, of which mapped | 1.08 GB, 0.24 GB | 0.28 GB, 0.18 GB |

(Alone and two minutes after its boot the first held 1.71 GB in 108 processes.) The file
pages are not a steady figure here: six minutes later the clone was charged 1.76 GB and the
first 0.42 GB, so for iOS the disk is what the clone is shown to save, not page cache.

| iOS, the clone's memory | in memory | in swap | zram's own memory |
| --- | --- | --- | --- |
| zram on, before | 3.53 GB | 0 | |
| `park` 1 GB (file pages went first: nothing swapped) | 2.53 GB | 0 | |
| `park` all (25 s, and 13 s for a second pass) | 0.25 GB (kernel memory) | 1.65 GB | 0.26 GB |
| 60 s later | 0.31 GB | 1.60 GB | 0.26 GB |
| after three swipes | 0.55 GB | 1.47 GB | 0.24 GB |
| `off zram` (4 s): all back | 2.02 GB | 0 | |

An iPhone that is put away costs about 0.5 GB. The swipe back to the first Home Screen page
took 1.5 to 1.6 s after `park` all and 1.5 to 2.7 s before it (32,478 major faults on the
first); the first picture of a viewer came after 0.15 s in place of 0.03 to 0.10 s. (The
swipe forward is not given: the page it lands on kept changing for the whole 90 s allowed.)

| iOS, anonymous memory | first + clone | ksmd |
| --- | --- | --- |
| KSM off | 1.45 + 1.54 = 3.0 GB | 0 |
| KSM on, after 4 minutes at 2000 pages every 20 ms | 0.47 + 0.56 = 1.0 GB | 426 ms of CPU a second while it scanned at that pace |
| at the script's pace, 500 pages every 50 ms | 0.47 + 0.56 GB | 92 ms a second |
| the first alone, the clone stopped 4 minutes before | 0.55 GB | 29 ms a second |

Two thirds of an iPhone's anonymous memory merges, and nearly all of that inside the one
container: alone with KSM on, the first held 0.55 GB where it held 1.45 GB. The containers'
`memory.current` fell by as much (2.02 to 1.12 GB for the clone, 4.05 to 3.07 GB for the
first), and the first iPhone's idle CPU stayed at 10 to 11 ms a second. The swipe back took
1.7 to 1.9 s. KSM with one Mac was not measured.

With both on, the clone parked from 1.17 GB to 0.25 GB in memory with 0.71 GB in swap (zram
0.24 GB in all), so a parked iPhone costs the same 0.5 GB with KSM or without: KSM is what
makes the machines in use smaller, zram the ones that are not. Taking merged pages back was
slow: the first gigabyte went in 8 s, and `park` all then took 327 s for the last 0.3 GB, on
a host at load 9. After it the swipe back took 1.6 s (27,432 major faults).

*Not measured:* zram and KSM together on macOS (that step ran with zram not started; the
script now waits for the new device), KSM with one Mac, the drag benchmark under KSM, two
full installs side by side on either system, and an iPhone clone that is at rest.

*What is on by default.* `IDROID_KSM=1` under the `a1` profile, because alone it changes
nothing. The host's side is never switched from a container: zram and KSM are
`scripts/a1-host-memory.sh on` (and `install` to have them at every boot), and the clone is
`scripts/a1-clone.sh`. For several machines on one A1, zram is the one to turn on first: it
costs nothing until memory is short, and an idle Mac then shrinks to about 1.2 GB and an
iPhone to about 0.5 GB.

*macOS, what the `a1` profile leaves out.* One root on 2 CPUs (`--cpus 2 -m 9g`), signed in,
left for three minutes and then watched for 60 seconds with no viewer. `gpu-host`'s memory
differs by 0.2 GB from one boot to the next, so smaller differences mean nothing.

| | processes | anonymous memory, GB | idle CPU, ms a second |
| --- | --- | --- | --- |
| before: screen saver running, widgets, every on-demand service | 171 | 5.9 | about 2000 |
| screen saver off, no Wi-Fi, nearby-device or media daemons | 159 | 3.6 | 6 |
| the same, widgets on (`IDROID_MAC_WIDGETS=1`) and `IDROID_MAC_TRIM` empty | 152 | 3.3 | 7 |
| `IDROID_MAC_TRIM=all` (the default) | 130 to 139 | 2.9 to 3.3 | 5 to 6 |
| a new install with the storage trim | 125 | 2.7 | 33 (`UserEventAgent`, right after the trim) |

The idle CPU was the screen saver: after some minutes idle macOS played the aerial film, a
core of video decoding and most of another in `gpu-host`, for nobody. With Wi-Fi's daemons off
Safari still loads pages (the network is `idroid-dns`'s `en0`). The Spotlight agent stays:
the Dock's Apps launcher opens nothing without it. Seventeen more on-demand jobs were tried
off on top of `all` (117 processes): no memory that could be told from the noise, so they are
not in it.

The storage trim took a new 30.4 GB root to 25.1 GB, and after it macOS signs in, and
Terminal, System Settings and Safari (a Chinese page) open. Each group was taken out on its
own and sign-in tried: apps, other languages' data, fonts, wallpapers, Siri and Spotlight
assets and eleven frameworks' resources passed; `AvatarKitContent.framework` did not
(`SecurityAgent` dies at the login window with a nil file URL, and nobody can sign in), so it
stays.

Dragging a Terminal window for 10 seconds gave 8 to 16 frames a second at 0.9 to 1.8 cores
whatever was set: `IDROID_REFRESH=60`, `IDROID_WEB_QUALITY=60` with `IDROID_WEB_WIDTH=960`,
and a 1024x640 panel all landed inside the spread of the default's own runs, so none of them
became a default.
