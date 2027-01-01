<h1 align="center">iDroid-OCI-A1</h1>

<p align="center">
  <b>在 OCI A1 上，一台终身免费的 MacBook 和 iPhone，供你或你的 agent 使用。</b><br>
  iOS 和 macOS 运行在 Oracle Cloud Always Free Ampere A1 虚拟机的 Docker 里，用浏览器操作。<br>
  无需 KVM，无需 GPU，没有 CPU 模拟。
</p>

<p align="center">
  <a href="README.md">English</a> · <a href="README.vi.md">Tiếng Việt</a> · <b>简体中文</b>
</p>

<p align="center">
  <img src="assets/oci-a1-macos.jpg" alt="Oracle Cloud A1 虚拟机上的 macOS 27.2.1，通过 Apache Guacamole 查看" width="77%">&nbsp;<img src="assets/oci-a1-ios.jpg" alt="Oracle Cloud A1 虚拟机上的 iOS 27.2.1，通过 Apache Guacamole 查看" width="20.7%"><br>
  <sub>A1 上的 macOS 和 iOS，通过 Apache Guacamole 在浏览器中操作。</sub>
</p>

---

本项目是 [tiann/iDroid](https://github.com/tiann/iDroid) 针对单一机型的调整版：Oracle Cloud
Always Free 的 `VM.Standard.A1.Flex`，4 个 OCPU（Ampere Neoverse-N1）、24 GB 内存。一个
Docker 镜像 `ghcr.io/ptrinh/idroid-oci-a1` 就能在这台机器上启动未经修改的 iOS 27.2.1
（iPhone 14）或 macOS 27.2.1（MacBook Air M1），你通过浏览器或远程桌面客户端使用它。

这里没有模拟器，也没有虚拟机监控程序。虚拟机的 CPU 是 arm64，与 Apple 的芯片同架构，所以
Apple 的代码原样运行；一个名为 `ikernel` 的小程序充当 Apple 的内核，在 Linux 之上应答每一个
系统调用。

可以把它看作一台**云上的黑苹果（Hackintosh）**，只是做法很不一样：没有 OpenCore，没有打补丁的
kext，没有 x86，也没有虚拟机。Apple 原生的 arm64 代码直接跑在容器里，而且在同一台免费虚拟机上
[可以并行运行多台](#一台虚拟机上的多台机器)。

| 系统 | 在 A1 上的状态 | 内存 | 磁盘 |
| --- | --- | --- | --- |
| **iOS 27.2.1**（iPhone 14） | 可进入主屏幕并能联网；无 GPU 绘制 | 6 GB | 约 40 GB |
| **macOS 27.2.1**（MacBook Air M1） | 实验性：可登录到桌面，终端可打开并输入；所有像素由 CPU 绘制，因此画面较慢 | 9 GB | 约 65 GB |

> **开发中。** 会有不完善之处，部分系统服务和应用无法运行。镜像不包含任何 Apple 软件：
> 它会从 Apple 的服务器把固件下载到你的虚拟机上。
>
> “终身免费”基于 Oracle Cloud 的 Always Free 套餐；套餐条款由 Oracle 决定，可能变更。

**其他硬件。** 手机、平板、其他 arm64 开发板以及上游支持的其他系统不在本 fork 的范围内：
请看 [tiann/iDroid](https://github.com/tiann/iDroid)。镜像可以在任何内核 5.13 及以上的 arm64
Linux 主机上运行，但只针对上述 A1 调优和测试。默认值背后的测量数据见
[docs/oci-a1.md](docs/oci-a1.md)（英文）。

## 0. 获取免费的 A1

分步指南见
[ptrinh/oracle-free-public: Getting the free A1 with 4 OCPUs and 24 GB](https://github.com/ptrinh/oracle-free-public/blob/main/docs/get-a1.md)
（英文）。概要：

1. **注册**：[oracle.com/cloud/free](https://www.oracle.com/cloud/free/)。**home region**
   之后无法更改；实际经验是，新加坡比 Ashburn 这样的大区域难拿到机器得多。
2. **升级到 Pay As You Go。** Oracle 的 Always Free 页面写的是每个账户 2 OCPU、12 GB 的 A1；
   而它的价目表写的是每月前 3,000 OCPU 小时和 18,000 GB 小时免费，即 4 OCPU、24 GB。本 fork
   的机器就是在 Pay As You Go 账户上以 4/24 运行的。请自行阅读这两个页面：它们会变。
3. **在创建任何资源之前先设上限和告警**：`oci/quota.sh`（只允许创建免费资源）和
   `oci/budget.sh`（一旦产生实际费用就发邮件）。
4. **让脚本等机器**：`oci/create-a1.sh` 每两分钟请求一次，直到 Oracle 有容量，可能需要几小时
   到几天。镜像 Ubuntu 24.04（aarch64），机型 `VM.Standard.A1.Flex`，4 OCPU、24 GB，引导卷
   150 到 200 GB。

## 1. 准备虚拟机

| | iOS | macOS |
| --- | --- | --- |
| 容器内存 | 6 GB | 9 GB |
| 可用磁盘 | 约 40 GB | 约 65 GB |
| 首次启动时从 Apple 下载 | 约 11 GB | 约 14 GB |
| 首次启动（2 核） | 约 20 分钟到主屏幕 | 下载、约 10 分钟准备，然后是较慢的首次启动和登录 |

- 机型 `VM.Standard.A1.Flex`，4 OCPU、24 GB（即 Always Free 的全部额度），arm64 Linux 镜像，
  内核 5.13 及以上（Ubuntu 22.04 和 24.04 均可）。引导卷要足够大：免费的 200 GB 中分配
  150 GB 就能放下两个系统并有余量。
- 两个系统可以在这台虚拟机上同时运行：占 24 GB 中的 15 GB，各用 4 核中的 2 核。
- 安装 Docker 和 Compose 插件（Ubuntu：`sudo apt install docker.io docker-compose-v2`，然后
  `sudo usermod -aG docker $USER` 并重新登录）。
- 不要在虚拟机的安全列表里开放任何端口。网页查看器和 VNC 都没有加密，查看器也没有认证：
  下面的端口只发布在虚拟机的回环地址上，请通过 SSH 或 Tailscale 之类的私有网络访问。

## 2. 启动 iOS、macOS 或两者

```sh
curl -fsSLO https://raw.githubusercontent.com/ptrinh/iDroid-OCI-A1/main/docker-compose.oci-a1.yml
export IDROID_VNC_PASSWORD=change-me     # optional; up to 8 characters count
docker compose -f docker-compose.oci-a1.yml up -d ios    # iPhone
docker compose -f docker-compose.oci-a1.yml up -d mac    # macOS
docker compose -f docker-compose.oci-a1.yml logs -f mac  # watch the download and the boot
```

| | 网页查看器 | VNC | 卷 |
| --- | --- | --- | --- |
| `ios` | 127.0.0.1:8080 | 127.0.0.1:5900 | `idroid-data` |
| `mac` | 127.0.0.1:8081 | 127.0.0.1:5901 | `idroid-mac-data` |

`IDROID_VNC_PASSWORD` 可选；VNC 只比较前 8 个字符。手动启动 iOS 的等价命令：

```sh
docker run -dt --name idroid-ios --platform linux/arm64 --security-opt seccomp=unconfined \
  --cpus 2 --cpu-shares 16 -m 6g --restart no \
  -p 127.0.0.1:8080:8080 -p 127.0.0.1:5900:5900 -v idroid-data:/data \
  -e IDROID_PROFILE=a1 ghcr.io/ptrinh/idroid-oci-a1:latest
```

macOS 则用 `-m 9g`、`-e IDROID_DEVICE=MacBookAir10,1`，以及独立的卷和端口。保留 `-t`
（Compose 中为 `tty: true`）：没有终端时 macOS 会在启动早期停住。每个容器被限制为 4 核中的
2 核且权重较低，这样启动或安装不会饿死虚拟机上的其他服务。如果只运行一个系统且没有别的
负载，可以把 4 核都给它（`cpus: 4`）。

镜像不含 Apple 软件。首次启动会从 Apple 下载固件到卷中并进行准备；之后的启动复用该卷，
需要一两分钟。

## 3. 查看与操作

在你自己的电脑上：

```sh
ssh -L 8080:127.0.0.1:8080 -L 8081:127.0.0.1:8081 user@your-vm
```

然后打开 http://127.0.0.1:8080（iOS）或 http://127.0.0.1:8081（macOS）。先点击画面，让它
获得键盘焦点。在 iOS 上，鼠标就是手指；画面下方的按钮是 Home Swipe、Wake / Power、音量键和
Control Center。在 macOS 上，鼠标、滚轮和键盘都会传入，⌘ 是浏览器的 Meta 键。

**macOS 首次使用。** 用账号 `darwin`、密码 `darwin` 登录。首次登录需要几分钟来生成缓存和
着色器。桌面出现后，把容器重启一次
（`docker compose -f docker-compose.oci-a1.yml restart mac`）：下次启动会读取着色器缓存，
内存占用少得多。拉取新镜像或修改下面的服务列表后也要这样做。不要让登录窗口一直挂着：在
有人登录之前，macOS 的两个守护进程会占用一个多核心。请登录；需要锁定时再锁屏
（Control-Command-Q）。

**两个系统**都通过虚拟机上网，无需任何配置。

## 4. 设置

在 Compose 文件的 `environment:` 下设置，或用 `-e`。修改在容器下次启动时生效；标有 *一次*
的项目会在首次写入系统文件，取消变量并不会撤销。

`IDROID_PROFILE=a1`（Compose 文件已设置）决定了下面的默认值。

两个系统通用：

| 变量 | `a1` 下的默认值 | 作用 |
| --- | --- | --- |
| `IDROID_DEVICE` | `iPhone14,7` | 设为 `MacBookAir10,1` 运行 macOS |
| `IDROID_REFRESH` | `30` | 显示刷新率：需要绘制和发送的帧数减半 |
| `IDROID_WEB_FPS` | `15` | 每秒发送给网页查看器的帧数 |
| `IDROID_WEB_WIDTH`、`IDROID_WEB_QUALITY` | | 查看器画面的宽度（像素）和 JPEG 质量 |
| `IDROID_WEB_IDLE` | `15` | 无人查看多少秒后停止读取画面（`0`：从不停止） |
| `IDROID_VNC_PORT` | `5900` | `0` 表示不启动 VNC 服务器 |
| `IDROID_VNC_PASSWORD` | 无 | VNC 密码；不设置时，能访问端口的人都能进入 |
| `IDROID_VNC_WIDTH` | 查看器的宽度（手机为 720） | 更宽的屏幕在 VNC 中会缩小到此宽度 |
| `IDROID_VNC_CTRL_CMD` | `0` | `1` 把 Control 变成 Command，便于用 PC 键盘操作 macOS |
| `IDROID_KEEP_FIRMWARE` | `0` | `1` 在安装后保留下载的固件 |
| `IDROID_KSM` | `1` | 允许主机内核把本容器的内存页与其他容器中内容相同的页合并。仅仅是允许：在主机开启 KSM（`scripts/a1-host-memory.sh on ksm`，见[一台虚拟机上的多台机器](#一台虚拟机上的多台机器)）之前不会合并任何页。设为 `0` 则本容器不参与 |

仅 iOS：

| 变量 | 默认值 | 作用 |
| --- | --- | --- |
| `IDROID_IOS_GUEST_EXTRAS` | `0` | `1` 额外安装上游为手机准备、服务器用不到的部分：状态栏和传感器钩子、AirDrop、扬声器驱动 |

仅 macOS：

| 变量 | `a1` 下的默认值 | 作用 |
| --- | --- | --- |
| `IDROID_MAC_COMPUTER_NAME` | `Mac` | 电脑名称（“共享”里的电脑名称；其中的字母、数字和连字符构成主机名） |
| `IDROID_MAC_FULL_NAME` | `Darwin` | 登录窗口和菜单显示的账户名称。短名称和个人文件夹仍为 `darwin` |
| `IDROID_MAC_PASSWORD` | `darwin` | 账户的登录和 `sudo` 密码；泄露默认密码的提示也会去掉。最好在首次登录前设置：之后再改，新密码打不开 macOS 用旧密码创建的登录钥匙串。可通过 `docker inspect` 读到 |
| `IDROID_MAC_PANEL` | `1280x720@166` | 桌面尺寸，`WxH[@PPI]`。减少像素是让 CPU 绘制明显变快的唯一办法 |
| `IDROID_MAC_WALLPAPER` | `#1D2545` | 纯色桌面（`#RRGGBB`）；留空则保留 Apple 的壁纸。*一次* |
| `IDROID_MAC_SCREENSAVER` | `0` | `1` 保留屏幕保护程序。它的影片由 CPU 解码和绘制：桌面闲置期间约占 1.6 个核心 |
| `IDROID_MAC_WIDGETS` | `0` | `1` 保留桌面和通知中心的小组件（九个进程，约 0.3 GB） |
| `IDROID_MAC_STORAGE` | `1` | 新安装在首次启动前删去约 5 GB 的应用、字体和语言数据（即下文的 `storage`）；`0` 则完整安装 |
| `IDROID_MAC_TRIM` | `all` | 进一步关闭的内容，见下文。iOS 有对应的 `IDROID_IOS_TRIM`（`services`、`motion`、`all`），默认同样是 `all`；iOS 的 `services` 关闭 26 个服务，其中包括地图自己的守护进程：关闭定位而保留它们时，空闲的 iPhone 从第二次启动起一直占用 1.5 个核心 |
| `IDROID_MAC_DISABLE_JOBS` | 28 个 launchd 标签 | 永不启动的服务：iCloud、照片、软件更新、定位、后台调度、Wi-Fi、附近设备、媒体遥控、Siri 的守护进程、遥测、小组件。可设为你自己的列表，或留空表示不禁用 |
| `IDROID_MAC_LAZY_JOBS` | `com.apple.chronod com.apple.systemsettingsagent` | 首次被请求时才启动、而不是登录时启动的服务 |
| `LP_NUM_THREADS` | 可用 CPU 数，最多 2 | 软件渲染器的线程数 |
| `IDROID_LINK_PACE` | `1` | 合成器只绘制查看器读取的帧；`0` 让它自由运行（看起来更慢） |
| `IDROID_GPU` | `1` | `0` 不启动 GPU host（此时 macOS 不显示任何画面） |

`IDROID_MAC_TRIM` 接受下列一个或多个词，用空格或逗号分隔。本 fork 的 `a1` 配置力求最精简，
所以默认是 `all`；每一项都会去掉一些你看得见的东西，`IDROID_MAC_TRIM: ""`（留空）则全部
保留。`storage` 不包含在 `all` 里：`a1` 新安装的 macOS 会在首次启动前执行一次
（`IDROID_MAC_STORAGE: "0"` 可以拒绝），已安装的 macOS 只有在你明确写出这个词时才会执行：

| 词 | 关闭 | 你会失去 |
| --- | --- | --- |
| `services` | 18 个按需启动后常驻的服务 | 通讯录、日历和时钟的数据访问，地图和天气的位置查询，Siri 建议 |
| `motion` | 窗口、Dock 和 Finder 动画；开启“减弱动态效果”。*一次* | 动画 |
| `widgets` | 小组件宿主 | 在 `a1` 下已默认关闭，没有额外损失 |
| `all` | 以上三项 | |
| `storage` | 删除约 45 个应用、日文和韩文字体、其他语言的数据、未使用的壁纸和日志。*一次，且不可恢复*：只有重装才能找回，所以 `all` 不包含它 | 这些应用和语言。英文、越南文和中文会保留 |

```yaml
    environment:
      IDROID_DEVICE: "MacBookAir10,1"
      IDROID_PROFILE: "a1"
      IDROID_MAC_TRIM: "motion"            # 保留通讯录、日历和地图的位置查询
      IDROID_MAC_PANEL: "1152x648@166"
```

## 5. 用 Apache Guacamole 远程桌面

镜像为两个系统都内置了 VNC 服务器（`docker/vnc_server.py`）：与网页查看器相同的画面、鼠标
和键盘，从登录窗口起即可使用，无人连接时没有开销。这里的 iOS 和 macOS 没有 RDP 服务器，
所以在 Guacamole 中连接协议要选 **VNC**，而不是 RDP。

如果 Guacamole 运行在同一台虚拟机上，需要让 `guacd` 能访问这些端口。最简单的办法是在旁边
再放一个 Compose 文件：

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

（此时 `guacd` 监听主机的 4822 端口：保持该端口不对外开放，安全列表默认如此。）再配上
`guac-home/user-mapping.xml`：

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

用 `docker compose -f guacamole.yml up -d` 启动，然后通过 SSH 隧道打开
http://127.0.0.1:8088/guacamole，或者放在你自己的 HTTPS 代理后面。如果你的 Guacamole 把连接
保存在数据库里，请在它的设置页面里创建同样的两个连接。

- **Encodings** 必须是 `tight zlib raw`。Guacamole 的默认列表里没有 Tight，缺少它时每次变化
  都不压缩发送。有了它，只发送屏幕上变化的部分，并以 JPEG 编码。
- **Cursor** 设为 `remote`，只显示系统自己的指针。设为 `local` 会看到两个指针。
- **Password** 即 `IDROID_VNC_PASSWORD`。VNC 只比较前 8 个字符，所以把它当作门闩而不是锁：
  端口仍应只在回环地址或私有网络上。
- **Guacamole 在另一台机器上**：用 SSH 把端口转发过去
  （`ssh -N -L 5901:127.0.0.1:5901 user@your-vm`），再让连接指向转发后的端口。
- VNC 不传递：剪贴板、声音，以及 iOS 的电源键和音量键（网页查看器有对应按钮；回到主屏幕
  请从底部边缘向上滑）。

其他 VNC 客户端用法相同（通过隧道连接 `vnc://127.0.0.1:5901`）。

## 6. 维护

```sh
docker compose -f docker-compose.oci-a1.yml pull && docker compose -f docker-compose.oci-a1.yml up -d
docker compose -f docker-compose.oci-a1.yml stop mac          # stop; the volume stays
docker compose -f docker-compose.oci-a1.yml down -v           # remove both systems and their data
```

第一行更新镜像，第二行停止 macOS（卷仍保留），第三行删除两个系统及其数据。旧镜像安装的
系统会在每次启动时自动更新。更新后请把 macOS 再重启一次（见上文）。

## 7. 出问题时

| 现象 | 原因与处理 |
| --- | --- |
| macOS 在启动早期停住 | 没有终端：用 `-t` 或 `tty: true` 运行 |
| 更新或修改服务列表后 macOS 没有菜单栏 | 把容器重启一次 |
| 没人使用 macOS 却有一个以上核心繁忙 | 登录窗口挂着：请登录。或者屏幕保护程序被重新打开了 |
| iOS 滑动和滚动很慢 | 所有像素都由 CPU 绘制。设置 `IDROID_IOS_DISPLAY: "780x1688@2"` 并重启：像素减少到 1/2.25，帧数约翻倍（实测 4.8 到 10.9 帧/秒）。代价：状态栏的时钟消失，Safari 工具栏有一个图标显示不正确。去掉该变量即可恢复 |
| 所有绘制都很慢 | 没有 GPU，由 CPU 绘制。使用更小的 `IDROID_MAC_PANEL`，在 `IDROID_MAC_TRIM` 中加入 `motion`，保留纯色桌面 |
| Guacamole 中有两个指针 | 把连接的 cursor 设为 `remote` |
| Guacamole 很慢且网络繁忙 | 连接的 encodings 不是 `tight zlib raw` |
| iOS 上的 Safari 提示未连接 | 是 2027 年之前的旧镜像：拉取当前镜像 |
| macOS 首次启动时内存不足 | 首次启动要编译所有着色器：给容器 9 GB，登录后重启一次 |

日志：`docker compose -f docker-compose.oci-a1.yml logs mac`，以及卷内的
`/data/mac/gpu-host.log`。

## 一台虚拟机上的多台机器

本 fork 经过调优，让一台免费的 A1 能容纳不止一台机器，供小团队或多个 agent 使用：

- **每次安装都是一台独立的机器。** `fwprep` 为每个卷随机生成自己的序列号、主板序列号、硬件
  UUID、ECID 和 MAC 地址，并在重启和更新后保持不变。请逐台全新安装：复制出来的卷等于同一台
  机器出现两次（下文的 `scripts/a1-clone.sh` 会删除副本的身份记录，让它获得新的身份）。用 `IDROID_MAC_COMPUTER_NAME`、`IDROID_MAC_FULL_NAME` 和
  `IDROID_MAC_PASSWORD` 为每台机器命名并设置密码。
- **每台机器一个 service**：把 Compose 文件里的 `mac`（或 `ios`）service 复制一份，换上自己的
  名称、卷和一对端口（8082 和 5902，依此类推），并在 Guacamole 里为每台建一个连接。
- **能放下多少。** 一台停在桌面的 macOS 约占 3.2 GB（首次启动时最多 8 GB），一台 iPhone 约
  2 GB，所以 24 GB 可以放下两台 Mac 和一台 iPhone 且仍有余量。新机器的首次启动请逐台进行。
- **为缩小每台机器做了什么**：`a1` 配置的服务列表和 `all` 精简（macOS 从 230 个进程、4.5 GB
  降到约 140 个、3.2 GB），渲染器只用一个 malloc arena，没有小组件，没有屏幕保护，纯色桌面，
  无人观看时查看器零开销，合成器只绘制有人读取的帧。测量数据见
  [docs/oci-a1.md](docs/oci-a1.md)。

**在机器之间共享内存。** 另有三种办法让机器共享内存，而不只是把每一台缩小。其中两种属于主机
内核，容器无法开关，所以是一个在虚拟机上运行的脚本（`sudo scripts/a1-host-memory.sh
on|off|status`，用 `install` 让它每次开机自动开启）；容器本身无需任何改动。下面的数据是两台
Mac 并行运行时测得的；两台 iPhone 的结果：一台被收起的 iPhone 从占用 3.5 GB 内存降到 0.25 GB 加
0.26 GB 压缩数据，KSM 把两台合计的匿名内存从 3.0 GB 降到 1.0 GB（大部分是在每台 iPhone 内部合并的，
所以单独一台也受益），代价是一个核心的 9%，克隆只在第一台的 22 GB 之外多占 3.2 GB 磁盘并拥有自己的
序列号。详见
[docs/oci-a1.md](docs/oci-a1.md#several-machines-memory-that-is-shared-or-put-away)。

| 办法 | 如何开启 | 默认 | 两台 Mac 的实测 |
| --- | --- | --- | --- |
| **内存中的压缩 swap（zram）**：无人使用的机器被挤出内存 | 主机：`sudo scripts/a1-host-memory.sh on zram`；`park 名称` 立即收起一台 | 关 | 一台空闲的 Mac 从占用 5.4 GB 内存降到 0.4 GB 加 0.8 GB 压缩数据；之后第一次点击耗时 2.6 秒（原为 2.05 秒），再下一次恢复如常 |
| **合并相同的内存页（KSM）** | 容器：`IDROID_KSM=1`；主机：`sudo scripts/a1-host-memory.sh on ksm` | 容器：开（仅是允许）。主机：关 | 两台合计 5.5 GB 的匿名内存降到 3.6 GB；内核的扫描线程在开启期间一直占用一个核心的 6%。使用者之间不应互相获知信息的机器不要开启：页合并可以通过计时被探测 |
| **共用一份系统**：新机器的系统文件是指向已安装机器文件的硬链接 | `scripts/a1-clone.sh VOLUME FROM TO mac`（实验性；请先阅读脚本开头的说明） | 关 | 克隆只在第一台的 31 GB 之外多占 7.7 GB，计入其容器的文件页为 0.9 GB，而第一台为 2.4 GB。共用文件的机器必须运行同一个镜像 |

建议先开启 zram：在内存不足之前它没有任何开销。

先到的瓶颈是 CPU 而不是内存：四个核心要绘制所有机器的每一个像素，同时使用的机器会互相拖慢。

## 工作原理

- **`ikernel` 扮演 XNU。** 客户系统的每个系统调用都被 `seccomp` 捕获并由 `ikernel` 应答
  （BSD 调用、Mach IPC、IOKit 等）。每个客户进程都是容器里的普通 Linux 进程。
- **网络就是虚拟机的网络。** 客户系统的套接字就是主机的套接字，客户系统内的一个小守护进程
  负责应答域名解析，所以 iOS 和 macOS 无需设置即可联网。
- **没有 GPU 的图形。** macOS 的 WindowServer 需要 Metal 设备。Metal 由
  [reims-vgpu](https://github.com/steelbrain/reims-vgpu) 转成 Vulkan，而虚拟机没有 GPU，
  Vulkan 就是 Mesa 的 llvmpipe，也就是 CPU。因此 macOS 画面较慢，减少像素最有效。iOS 自己
  用软件绘制。
- **画面经由查看器输出。** `docker/web-panel.py` 把画面发给浏览器，`docker/vnc_server.py`
  发给 VNC 客户端；两者都只在有人观看时发送。
- **CPU 缺少的指令。** Neoverse-N1 比 macOS 27 面向的芯片更老；`ikernel` 会模拟遇到的少数
  Armv8.5 指令。
- **系统只准备一次。** `fwprep` 把固件解包到卷中，并决定系统的哪些服务会启动；上面的设置
  就是它的输入。

## 其余内容

自行构建镜像、让 fork 跟进上游、文档索引、法律声明和许可证（GPL-3.0-or-later）见
[英文 README](README.md#building-the-image-yourself)。各译本有出入时以英文版为准。

iDroid 是独立项目，与 Apple 或 Google 没有关联，也未获其认可。iOS、iPhone、Mac、macOS 和
MacBook 是 Apple Inc. 的商标。
