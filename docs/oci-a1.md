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

Each of the eight default labels was also left out alone: none changed the idle CPU. The Face
ID daemon (`com.apple.biometrickitd.pearl`) must stay: without it launchd, SpringBoard and
backboardd spin (1.7 cores with nobody touching the phone).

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
`fwprep` is told to leave those jobs out again (`IDROID_MAC_DISABLE_JOBS`) and to start the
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
