<h1 align="center">iDroid-OCI-A1</h1>

<p align="center">
  <b>A MacBook and an iPhone, free for life, for you or your agent to use, on OCI A1.</b><br>
  iOS and macOS on Oracle Cloud's Always Free Ampere A1 VM, in Docker, in your browser.<br>
  No KVM. No GPU. No CPU emulation.
</p>

<p align="center">
  <b>English</b> · <a href="README.vi.md">Tiếng Việt</a> · <a href="README.zh-CN.md">简体中文</a>
</p>

<p align="center">
  <img src="assets/oci-a1-macos.jpg" alt="macOS 27.2.1 on an Oracle Cloud A1 VM, seen through Apache Guacamole" width="77%">&nbsp;<img src="assets/oci-a1-ios.jpg" alt="iOS 27.2.1 on an Oracle Cloud A1 VM, seen through Apache Guacamole" width="20.7%"><br>
  <sub>macOS and iOS on the A1, each driven from a browser through Apache Guacamole.</sub>
</p>

---

This is [tiann/iDroid](https://github.com/tiann/iDroid) made to run on one machine: Oracle
Cloud's Always Free `VM.Standard.A1.Flex` with 4 OCPUs (Ampere Neoverse-N1) and 24 GB of
memory. One Docker image, `ghcr.io/ptrinh/idroid-oci-a1`, boots an unmodified iOS 27.2.1
(iPhone 14) or macOS 27.2.1 (MacBook Air M1) there, and you use it from a browser or a remote
desktop client.

There is no emulator and no hypervisor in it. The VM's CPU is arm64, as Apple's are, so
Apple's code runs on it as it is; a small program, `ikernel`, stands in for Apple's kernel
and answers each system call on top of Linux.

Think of it as a **Hackintosh in the cloud**, of an unusual kind: no OpenCore, no patched
kexts, no x86 and no virtual machine. Apple's own arm64 code runs in a container, and
[several of them can run side by side](#several-machines-on-one-vm) on the one free VM.

| System | State on the A1 | Memory | Disk |
| --- | --- | --- | --- |
| **iOS 27.2.1** (iPhone 14) | reaches the Home Screen and is online; drawn without a GPU | 6 GB | about 40 GB |
| **macOS 27.2.1** (MacBook Air M1) | experimental: signs in to the desktop, Terminal opens and takes typing; every pixel is drawn on the CPU, so it is slow to watch | 9 GB | about 65 GB |

> **Work in progress.** Expect rough edges, and services and apps that do not run. The image
> contains no Apple software: it downloads the firmware from Apple's servers onto your VM.
>
> "Free for life" rests on Oracle Cloud's Always Free tier; its terms are Oracle's and can
> change.

**Other hardware.** Phones, tablets, other arm64 boards, and the other systems upstream runs
are not this fork's subject: see [tiann/iDroid](https://github.com/tiann/iDroid) and its
[known issues](https://github.com/tiann/iDroid/blob/main/KNOWN-ISSUES.md). The image itself
runs on any arm64 Linux host with kernel 5.13 or later, but only the A1 above is what it is
tuned for and tested on. The numbers behind the defaults are in
[docs/oci-a1.md](docs/oci-a1.md).

## 0. Get the free A1

The step-by-step guide is in
[ptrinh/oracle-free-public: Getting the free A1 with 4 OCPUs and 24 GB](https://github.com/ptrinh/oracle-free-public/blob/main/docs/get-a1.md).
In short:

1. **Sign up** at [oracle.com/cloud/free](https://www.oracle.com/cloud/free/). The **home
   region** cannot be changed later, and Singapore has proved much harder to get a machine in
   than a large region such as Ashburn.
2. **Upgrade to Pay As You Go.** Oracle's Always Free page gives every account 2 OCPUs and
   12 GB of A1; its price list makes the first 3,000 OCPU-hours and 18,000 GB-hours a month
   free, which is 4 OCPUs and 24 GB. This fork's machines run at 4/24 on Pay As You Go
   accounts. Read both pages yourself: they change.
3. **Cap and watch the account before creating anything**: `oci/quota.sh` (only free
   resources can be created) and `oci/budget.sh` (a mail at the first cent of real spend).
4. **Let a script wait for the machine**: `oci/create-a1.sh` asks every two minutes until
   Oracle has capacity, which takes hours or days. Image Ubuntu 24.04 (aarch64), shape
   `VM.Standard.A1.Flex`, 4 OCPUs, 24 GB, boot volume 150 to 200 GB.

## 1. The VM

| | iOS | macOS |
| --- | --- | --- |
| Memory for the container | 6 GB | 9 GB |
| Free disk | about 40 GB | about 65 GB |
| Downloaded from Apple at the first start | about 11 GB | about 14 GB |
| First start, on 2 cores | about 20 minutes to the Home Screen | download, about 10 minutes of preparation, then a slow first boot and sign-in |

- Shape `VM.Standard.A1.Flex` with 4 OCPUs and 24 GB, the whole of the Always Free allowance,
  and an arm64 Linux image with kernel 5.13 or later (Ubuntu 22.04 and 24.04 both do). Make
  the boot volume large enough for what you will run: 150 GB of the free 200 GB holds both
  systems with room to spare.
- Both systems run side by side on that VM: 15 of the 24 GB, and 2 of the 4 cores each.
- Install Docker with the Compose plugin (on Ubuntu: `sudo apt install docker.io
  docker-compose-v2`, then `sudo usermod -aG docker $USER` and sign in again).
- Open no port in the VM's security list. Neither the viewer nor VNC is encrypted and the
  viewer has no authentication: the ports below are published on the VM's loopback only, and
  you reach them through SSH or a private network such as Tailscale.

## 2. Start iOS, macOS or both

```sh
curl -fsSLO https://raw.githubusercontent.com/ptrinh/iDroid-OCI-A1/main/docker-compose.oci-a1.yml
export IDROID_VNC_PASSWORD=change-me     # optional; up to 8 characters count
docker compose -f docker-compose.oci-a1.yml up -d ios    # iPhone
docker compose -f docker-compose.oci-a1.yml up -d mac    # macOS
docker compose -f docker-compose.oci-a1.yml logs -f mac  # watch the download and the boot
```

| | web viewer | VNC | volume |
| --- | --- | --- | --- |
| `ios` | 127.0.0.1:8080 | 127.0.0.1:5900 | `idroid-data` |
| `mac` | 127.0.0.1:8081 | 127.0.0.1:5901 | `idroid-mac-data` |

The same by hand, for iOS:

```sh
docker run -dt --name idroid-ios --platform linux/arm64 --security-opt seccomp=unconfined \
  --cpus 2 --cpu-shares 16 -m 6g --restart no \
  -p 127.0.0.1:8080:8080 -p 127.0.0.1:5900:5900 -v idroid-data:/data \
  -e IDROID_PROFILE=a1 ghcr.io/ptrinh/idroid-oci-a1:latest
```

and for macOS: `-m 9g`, `-e IDROID_DEVICE=MacBookAir10,1`, a volume and ports of its own. Keep
`-t` (Compose: `tty: true`): macOS stops early in boot without a terminal. Each container is
held to 2 of the 4 cores at a low share, so a boot or an install does not starve what else
the VM runs. If you run one system only and nothing else, give it all 4 (`cpus: 4`).

The image holds no Apple software. The first start downloads the firmware from Apple into the
volume and prepares it; later starts reuse the volume and take a minute or two.

## 3. Look at it

From your own machine:

```sh
ssh -L 8080:127.0.0.1:8080 -L 8081:127.0.0.1:8081 user@your-vm
```

then open http://127.0.0.1:8080 (iOS) or http://127.0.0.1:8081 (macOS). Click the picture
first so it has the keyboard. On iOS the mouse is a finger; the buttons under the picture are
Home Swipe, Wake / Power, the volume keys and Control Center. On macOS the mouse, wheel and keyboard go through, and ⌘ is the
browser's Meta key.

**macOS, the first time.** Sign in as `darwin`, password `darwin`. The first sign-in takes
several minutes while caches and shaders are made. When the desktop is up, restart the
container once (`docker compose -f docker-compose.oci-a1.yml restart mac`): the next boot
reads the shader cache and uses far less memory. Do the same after pulling a newer image or
changing the job lists below. Do not leave the login window up: until somebody signs in, two
of macOS's daemons keep more than a core busy. Sign in, and lock the screen
(Control-Command-Q) if you want it locked.

**Both** reach the Internet through the VM: there is nothing to configure.

## 4. Settings

Set them under `environment:` in the Compose file, or with `-e`. A changed setting takes
effect at the next start of the container; the ones marked *once* are written into the
system's files the first time and are not undone by unsetting them.

`IDROID_PROFILE=a1` (which the Compose file sets) chooses the defaults shown here.

For both systems:

| Variable | Default with `a1` | What it does |
| --- | --- | --- |
| `IDROID_DEVICE` | `iPhone14,7` | `MacBookAir10,1` for macOS |
| `IDROID_REFRESH` | `30` | the display's refresh rate: half the frames to draw and send |
| `IDROID_WEB_FPS` | `15` | frames a second the web viewer is sent |
| `IDROID_WEB_WIDTH`, `IDROID_WEB_QUALITY` | | the viewer's picture: its width in pixels and its JPEG quality |
| `IDROID_WEB_IDLE` | `15` | seconds without a viewer after which the picture is no longer read out (`0`: never) |
| `IDROID_VNC_PORT` | `5900` | `0` for no VNC server |
| `IDROID_VNC_PASSWORD` | none | VNC password; without one anybody who reaches the port is in |
| `IDROID_VNC_WIDTH` | the viewer's width (720 for a phone) | a wider screen is scaled down to this for VNC |
| `IDROID_VNC_CTRL_CMD` | `0` | `1` turns Control into Command, for a PC keyboard driving macOS |
| `IDROID_KEEP_FIRMWARE` | `0` | `1` keeps the downloaded firmware after the install |
| `IDROID_KSM` | `1` | lets the host's kernel merge this container's memory pages with identical pages of other containers. It only permits: nothing is merged until KSM runs on the host (`scripts/a1-host-memory.sh on ksm`, see [Several machines on one VM](#several-machines-on-one-vm)). `0` keeps this container out of it |

For iOS:

| Variable | Default with `a1` | What it does |
| --- | --- | --- |
| `IDROID_IOS_GUEST_EXTRAS` | `0` | `1` also installs upstream's extras for a phone, which a server has no use for: status-bar and sensor hooks, AirDrop, the speaker's driver |
| `IDROID_IOS_DISPLAY` | empty: the phone's own | the screen iOS draws, `WxH@SCALE`. `780x1688@2` is the iPhone 14's layout at 2x: 2.25 times fewer pixels for the CPU to draw, and about twice the frames when swiping (4.8 to 10.9 a second). Not a default because the picture is less sharp, the status bar lost its clock and one Safari toolbar glyph came out garbled |
| `IDROID_IOS_DISABLE_JOBS` | 8 launchd labels | services that never start: AirDrop and nearby devices, Find My, the Apple Watch registry, audio-route prediction, the advertising identifier, accessory setup. Set it to your own list, or empty for none. Never put `com.apple.biometrickitd.pearl` in it: the Home Screen then spins at 1.7 cores |
| `IDROID_IOS_TRIM` | `all` | what more is turned off, see below |

`IDROID_IOS_TRIM` takes one or more of these words, separated by spaces or commas. This fork's
`a1` profile starts as small as it can, so the default is `all`; each word takes away
something you can see, and `IDROID_IOS_TRIM: ""` (empty) keeps everything:

| Word | Turns off | You lose |
| --- | --- | --- |
| `services` | 27 more services, Maps' own daemons among them: with location off and those left in, an idle iPhone kept 1.5 cores busy from its second boot on | location and Maps lookups, Maps navigation, Home, Wallet, iMessage and FaceTime, iCloud, Health, Spotlight search, push notifications, App Store and Apple ID sign-in, the camera, app and wallpaper suggestions |
| `motion` | turns Reduce Motion and Reduce Transparency on. *Once* (Settings > Accessibility turns them back) | zoom and parallax animations, the blur behind folders, the Dock and Notification Centre |
| `all` | the two above | |

For macOS:

| Variable | Default with `a1` | What it does |
| --- | --- | --- |
| `IDROID_MAC_COMPUTER_NAME` | `Mac` | the Mac's name (Sharing's computer name; its letters, digits and hyphens become the host name) |
| `IDROID_MAC_FULL_NAME` | `Darwin` | the account's name as the login window and menus show it. The short name and home folder stay `darwin` |
| `IDROID_MAC_PASSWORD` | `darwin` | the account's login and `sudo` password; the hint that gives the default away goes too. Best set before the first sign-in: a password changed later no longer opens the login keychain macOS made with the old one. It is readable in `docker inspect` |
| `IDROID_MAC_PANEL` | `1280x720@166` | the desktop's size, `WxH[@PPI]`. Fewer pixels are the one thing that makes drawing on the CPU much faster |
| `IDROID_MAC_WALLPAPER` | `#1D2545` | the desktop as one colour (`#RRGGBB`); empty keeps Apple's picture. *Once* |
| `IDROID_MAC_SCREENSAVER` | `0` | `1` keeps the screen saver. Its film is decoded and drawn on the CPU: about 1.6 cores for as long as the desktop is left alone |
| `IDROID_MAC_WIDGETS` | `0` | `1` keeps desktop and Notification Centre widgets (nine processes, about 0.3 GB) |
| `IDROID_MAC_STORAGE` | `1` | a new install is trimmed of about 5 GB of apps, fonts and language data before its first start (the `storage` word below); `0` installs everything |
| `IDROID_MAC_TRIM` | `all` | what more is turned off, see below |
| `IDROID_MAC_DISABLE_JOBS` | 28 launchd labels | services that never start: iCloud, Photos, Software Update, location, background scheduling, Wi-Fi, nearby devices, media remote, Siri's daemons, telemetry, widgets. Set it to your own list, or empty for none |
| `IDROID_MAC_LAZY_JOBS` | `com.apple.chronod com.apple.systemsettingsagent` | services started when first asked for, not at login |
| `LP_NUM_THREADS` | the CPUs allowed, at most 2 | threads of the software renderer |
| `IDROID_LINK_PACE` | `1` | the compositor draws only the frames a viewer reads; `0` lets it run free (slower to watch) |
| `IDROID_GPU` | `1` | `0` starts no GPU host (macOS then shows nothing) |

`IDROID_MAC_TRIM` takes one or more of these words, separated by spaces or commas. The default
is `all` here too, and `IDROID_MAC_TRIM: ""` (empty) keeps everything. `storage` is not part of
`all`: a macOS that `a1` installs gets it once before its first start (`IDROID_MAC_STORAGE: "0"`
declines), and one that is already installed only when you name it:

| Word | Turns off | You lose |
| --- | --- | --- |
| `services` | 18 services that start on demand and then stay | Contacts, Calendar and Clock data access, Maps' and Weather's location lookups, Siri suggestions |
| `motion` | window, Dock and Finder animations; turns Reduce Motion on. *Once* | the animations |
| `widgets` | the widget host | nothing more under `a1`, where it is already off |
| `all` | the three above | |
| `storage` | deletes about 45 apps, Japanese and Korean fonts, other languages' data, unused wallpapers and logs. *Once, and for good*: only a reinstall brings them back, so `all` leaves it out | those apps and languages. English, Vietnamese and Chinese stay |

```yaml
    environment:
      IDROID_DEVICE: "MacBookAir10,1"
      IDROID_PROFILE: "a1"
      IDROID_MAC_TRIM: "motion"            # keep Contacts, Calendar, Maps lookups
      IDROID_MAC_PANEL: "1152x648@166"
```

## 5. Remote desktop with Apache Guacamole

The image has a VNC server for both systems (`docker/vnc_server.py`): the same picture and
the same mouse and keyboard as the web viewer, from the login window on, at no cost while
nobody is connected. There is no RDP server in iOS or macOS here, so in Guacamole the
connection's protocol is **VNC**, not RDP.

If Guacamole runs on the same VM, let `guacd` reach the ports. The simplest way is one more
Compose file beside the first:

```yaml
# guacamole.yml
services:
  guacd:
    image: guacamole/guacd
    network_mode: host           # reaches 127.0.0.1:5900 and :5901
  guacamole:
    image: guacamole/guacamole
    environment:
      GUACD_HOSTNAME: host.docker.internal
      GUACAMOLE_HOME: /guac-home
    extra_hosts: ["host.docker.internal:host-gateway"]
    volumes: ["./guac-home:/guac-home:ro"]
    ports: ["127.0.0.1:8088:8080"]
```

(`guacd` then listens on the host's port 4822: keep that port closed to the outside, as the
security list does by default.) With `guac-home/user-mapping.xml`:

```xml
<user-mapping>
  <authorize username="me" password="a-long-password">
    <connection name="macOS">
      <protocol>vnc</protocol>
      <param name="hostname">127.0.0.1</param>
      <param name="port">5901</param>
      <param name="password">change-me</param>
      <param name="encodings">tight zlib raw</param>
      <param name="cursor">remote</param>
    </connection>
    <connection name="iOS">
      <protocol>vnc</protocol>
      <param name="hostname">127.0.0.1</param>
      <param name="port">5900</param>
      <param name="password">change-me</param>
      <param name="encodings">tight zlib raw</param>
      <param name="cursor">remote</param>
    </connection>
  </authorize>
</user-mapping>
```

Start it with `docker compose -f guacamole.yml up -d` and open
http://127.0.0.1:8088/guacamole through an SSH tunnel, or put it behind your own HTTPS proxy.
With a Guacamole that keeps its connections in a database, make the same two connections in
its settings page.

- **Encodings** must be `tight zlib raw`. Guacamole's own list has no Tight, and without it
  every change is sent uncompressed. With it only the part of the screen that changed is
  sent, as JPEG.
- **Cursor** `remote` shows the system's own pointer only. With `local` you see two.
- **Password** is `IDROID_VNC_PASSWORD`. VNC compares the first 8 characters only, so treat
  it as a latch, not a lock: the port stays on loopback or a private network.
- **Guacamole on another machine**: forward the port there with SSH
  (`ssh -N -L 5901:127.0.0.1:5901 user@your-vm`) and point the connection at the forwarded
  port.
- Not carried over VNC: the clipboard, sound, and iOS's power and volume keys (the web
  viewer has buttons for them; Home is a swipe up from the bottom edge).

Any other VNC client works the same way (`vnc://127.0.0.1:5901` through the tunnel).

## 6. Upkeep

```sh
docker compose -f docker-compose.oci-a1.yml pull && docker compose -f docker-compose.oci-a1.yml up -d
docker compose -f docker-compose.oci-a1.yml stop mac          # stop; the volume stays
docker compose -f docker-compose.oci-a1.yml down -v           # remove both systems and their data
```

A system an older image installed is brought up to date at each start. Restart macOS once
more after an update (see above).

## 7. When something is wrong

| What you see | Why, and what to do |
| --- | --- |
| macOS stops early in boot | no terminal: run with `-t` or `tty: true` |
| macOS has no menu bar after an update or a changed job list | restart the container once |
| A core or more busy with nobody using macOS | the login window is up: sign in. Or the screen saver was turned back on |
| iOS is slow to swipe and scroll | every pixel is drawn on the CPU. Set `IDROID_IOS_DISPLAY: "780x1688@2"` and restart: 2.25 times fewer pixels, and about twice the frames (4.8 to 10.9 a second, measured). The price: the status bar loses its clock and one Safari toolbar icon is drawn wrongly. Unset it to go back |
| Everything is slow to draw | there is no GPU: the CPU draws. iOS: set `IDROID_IOS_DISPLAY=780x1688@2`. macOS: Use a smaller `IDROID_MAC_PANEL`, add `motion` to `IDROID_MAC_TRIM`, keep the one-colour desktop |
| Two pointers in Guacamole | set the connection's cursor to `remote` |
| Guacamole is slow and the network is busy | the connection's encodings are not `tight zlib raw` |
| Safari on iOS says it is not connected | an image from before 2027: pull the current one |
| Out of memory on the first macOS boot | the first boot compiles every shader: give the container 9 GB, and restart once after signing in |

Logs: `docker compose -f docker-compose.oci-a1.yml logs mac`, and inside the volume
`/data/mac/gpu-host.log`.

## Several machines on one VM

The fork is tuned so that one free A1 can hold more than one machine, for a small team or for
several agents:

- **Each install is its own machine.** `fwprep` gives every volume a serial number, board
  serial, hardware UUID, ECID and MAC addresses of its own, drawn at random and kept across
  restarts and updates. Install each machine afresh: a copied volume is the same machine
  twice (`scripts/a1-clone.sh`, below, removes the copy's identity so that it gets a new one). `IDROID_MAC_COMPUTER_NAME`, `IDROID_MAC_FULL_NAME` and `IDROID_MAC_PASSWORD` name
  and lock each one.
- **One service per machine**: copy the `mac` (or `ios`) service in the Compose file with a
  name, a volume and a pair of ports of its own (8082 and 5902, and so on), and make one
  Guacamole connection for each.
- **What fits.** A macOS at the desktop holds about 3.2 GB (up to 8 GB during its very first
  boot), an iPhone about 2 GB, so 24 GB takes two Macs and an iPhone with room to spare.
  Bring new machines through their first boot one at a time.
- **What was done to make them small**: the `a1` profile's job lists and `all` trim (230
  processes and 4.5 GB down to about 140 and 3.2 GB for macOS), one malloc arena for the
  renderer, no widgets, no screen saver, a one-colour desktop, a viewer that costs nothing
  while nobody looks, and a compositor that draws only the frames somebody reads. The
  measurements are in [docs/oci-a1.md](docs/oci-a1.md).

**Sharing memory between machines.** Three more things let machines share memory instead of
each merely being small. Two are the host's kernel's, which no container can switch, so they
are a script to run on the VM (`sudo scripts/a1-host-memory.sh on|off|status`, and `install`
to have them at every boot); nothing in the containers needs changing for them. Measured with
two Macs side by side, and with two iPhones: a parked iPhone went from 3.5 GB in memory to
0.25 GB plus 0.26 GB compressed, KSM took the pair's anonymous memory from 3.0 GB to 1.0 GB
(most of it merges inside each iPhone, so it pays for one alone too) at 9% of a core, and a
clone added 3.2 GB of disk to the first one's 22 GB and got a serial number of its own. The
numbers are in
[docs/oci-a1.md](docs/oci-a1.md#several-machines-memory-that-is-shared-or-put-away).

| What | How to turn it on | Default | Measured with two Macs |
| --- | --- | --- | --- |
| **Compressed swap in RAM (zram)**: a machine nobody is using is squeezed out of memory | host: `sudo scripts/a1-host-memory.sh on zram`; `park NAME` puts one away at once | off | an idle Mac went from 5.4 GB in memory to 0.4 GB plus 0.8 GB compressed; the first click afterwards took 2.6 s in place of 2.05 s, the next was as before |
| **Merging identical pages (KSM)** | container: `IDROID_KSM=1`; host: `sudo scripts/a1-host-memory.sh on ksm` | container: on (it only permits). Host: off | 5.5 GB of anonymous memory for the pair became 3.6 GB; the kernel's scanner took 6% of a core for as long as it ran. Not for machines whose users must not learn about one another: merging can be timed |
| **One copy of the system**: a new machine whose system files are hard links to an installed one's | `scripts/a1-clone.sh VOLUME FROM TO mac` (experimental; read its head first) | off | the clone added 7.7 GB to the first machine's 31 GB and charged 0.9 GB of file pages where the first charged 2.4 GB. Machines that share files must run the same image |

Turn zram on first: it costs nothing until memory runs short.

The CPU is the limit before the memory is: four cores draw every pixel of every machine, so
machines in use at the same moment slow one another down.

## How it works

- **`ikernel` plays XNU.** Every system call the guest makes is caught with `seccomp` and
  answered by `ikernel` (BSD calls, Mach IPC, IOKit and more). Each guest process is an
  ordinary Linux process in the container.
- **The network is the VM's.** The guest's sockets are the host's, and a small daemon in the
  guest answers its name lookups, so iOS and macOS are online with nothing to set up.
- **Graphics without a GPU.** macOS's WindowServer needs a Metal device. Metal is turned into
  Vulkan by [reims-vgpu](https://github.com/steelbrain/reims-vgpu), and with no GPU in the VM
  Vulkan is Mesa's llvmpipe: the CPU. That is why macOS is slow to watch and why fewer pixels
  help most. iOS draws in software by itself.
- **The picture leaves by the viewer.** `docker/web-panel.py` serves it to a browser and
  `docker/vnc_server.py` to a VNC client; both send only while somebody is looking.
- **Instructions the CPU lacks.** The Neoverse-N1 is older than what macOS 27 is built for;
  `ikernel` emulates the few Armv8.5 instructions it meets (`kernel/isa_compat.cpp`).
- **A system prepared once.** `fwprep` unpacks the firmware into the volume and decides which
  of the system's services start; the settings above are its inputs.

More: [docs/architecture.md](docs/architecture.md), [gpu/README.md](gpu/README.md).

## Building the image yourself

`.github/workflows/docker.yml` builds and publishes the image on every push to `main`
(natively, on an arm64 runner). `docker compose up --build` with
[docker-compose.yml](docker-compose.yml) builds it locally, with two limits: the guest's Metal
driver and network daemons are built only by Xcode, so the workflow takes them from
upstream's release of the same version (and checks their SHA-256), and a local build has
none unless you mount them (see the [Dockerfile](Dockerfile)).

`scripts/linux-native.sh` runs the same thing without Docker (`extract IMAGE`, then `start`
and `stop`, as root); the viewer then listens on every address, so firewall it.

## Keeping the fork up to date

`main` is upstream (`tiann/iDroid`) with the fork's work on top. What is the fork's own:

- `docker/`, `Dockerfile`, `docker-compose*.yml`, `scripts/build-gpu-linux.sh`,
  `scripts/linux-native.sh`;
- `gpu/host/host_linux.hpp` and four small `__ANDROID__` splits in `gpu/host/gpu-host.cpp`;
- `kernel/`: the link pacing (`IDROID_LINK_PACE`);
- `tools/fwprep`: the macOS job lists taken from the environment, and Reduce Transparency
  once per macOS root;
- `.github/workflows/docker.yml` (the only workflow kept), this README and `docs/oci-a1.md`.

To move to a newer upstream:

```sh
git remote add upstream https://github.com/tiann/iDroid.git   # once
git fetch upstream && git checkout -b next main && git merge upstream/main
```

Expect conflicts in `README.md` (keep this one), `gpu/host/gpu-host.cpp` (take upstream's, put
the splits back: grep `__ANDROID__` in the old one), `docker/web-panel.py`, `Dockerfile` and
the deleted workflows (`git rm` them again). When upstream's host names a new `DisplayOut`
member, give `host_linux.hpp` a stub of it: `scripts/build-gpu-linux.sh` checks
`gpu-host.cpp`'s syntax first, so the image build says what is missing within a minute. Then
move the release pin in `docker.yml` (URL and SHA-256) to the release the merge is of: the
Metal driver taken from it must come from the same `gpu/sources.lock` as the `gpu-host` the
image builds. Push the branch, run the Docker workflow on it
(`gh workflow run Docker --ref next`), boot `ghcr.io/ptrinh/idroid-oci-a1:next` on an A1, and
only then fast-forward `main` to it.

## Documentation

| Document | Contents |
| --- | --- |
| [docs/oci-a1.md](docs/oci-a1.md) | What was measured on the A1, and why the defaults are what they are |
| [docs/architecture.md](docs/architecture.md) | System internals and repository layout |
| [docs/building.md](docs/building.md), [docs/development.md](docs/development.md) | Building from source, tests, `ikernel` options and debugging |
| [gpu/README.md](gpu/README.md), [docs/gpu/README.md](docs/gpu/README.md) | The Metal-to-Vulkan path and its engineering notes |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Licensing rules, DCO sign-off, and clean-room policy |

Problems with iDroid itself, on any hardware, belong [upstream](https://github.com/tiann/iDroid/issues).

## Legal

iDroid is an independent project, not affiliated with or endorsed by Apple or Google.
iOS, iPhone, iPad, iPadOS, Mac, macOS, Apple Watch, watchOS, Apple TV, tvOS,
Apple Vision Pro and visionOS are trademarks of Apple Inc. Android is a trademark of Google LLC.

This repository contains no firmware and no code of Apple's. `kernel/gen/` holds names of
system calls and MIG routines taken from the tables in Apple's open-source XNU;
`gpu/bundle/compat/` declares a few calls and records as those sources give them, and names
one class of the firmware's IOGPU framework, for the link.

The Android robot in the app's icon and boot picture is reproduced or modified from work
created and shared by Google and used according to terms described in the
[Creative Commons 3.0 Attribution License](https://creativecommons.org/licenses/by/3.0/).
The apple is the project's own drawing.

## License

Copyright (C) 2026 the iDroid authors (each commit's author, in the git history).

iDroid is free software: you can redistribute it and/or modify it under the terms of the
GNU General Public License as published by the Free Software Foundation, either version 3
of the License, or (at your option) any later version ([LICENSE](LICENSE)). It is
distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the
implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. Each source file
names its license on its first line (`SPDX-License-Identifier`).

As section 7(e) of the GPL allows, the license grants no rights under trademark law to the
name "iDroid" or to the project's picture: a changed version takes a name and an icon of its
own ([TRADEMARKS.md](TRADEMARKS.md)).

Other people's work in the repository and in the app stays under its own license:

- `gpu/patches/` holds changes to `reims-vgpu` and `metal2vulkan`, which are their authors'
  under the GNU GPL (version 2 or later) or LGPL (version 3 or later); the patches, and
  `gpu/bundle/compat/` that the bundle's build uses, carry those licenses
  (`GPL-2.0-or-later OR LGPL-3.0-or-later`). The app carries the two built from their
  sources at the commits `gpu/sources.lock` pins, with these patches.
- `tools/fwprep/aea/` is blacktop's, under the MIT license
  ([its LICENSE](tools/fwprep/aea/LICENSE)).
- `kernel/gen/unicode_names.inc` is data of the Unicode Character Database, under the
  Unicode License V3 ([its text](kernel/gen/UNICODE-LICENSE.txt)).

Contributions are under the license of the files they change, signed off under the
Developer Certificate of Origin: [CONTRIBUTING.md](CONTRIBUTING.md).
