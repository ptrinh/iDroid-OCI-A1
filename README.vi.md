<h1 align="center">iDroid-OCI-A1</h1>

<p align="center">
  <b>Một máy Macbook và iPhone free trọn đời cho bạn hoặc agent sử dụng trên OCI A1.</b><br>
  iOS và macOS chạy trong Docker trên VM Ampere A1 Always Free của Oracle Cloud, dùng qua trình duyệt.<br>
  Không KVM. Không GPU. Không giả lập CPU.
</p>

<p align="center">
  <a href="README.md">English</a> · <b>Tiếng Việt</b> · <a href="README.zh-CN.md">简体中文</a>
</p>

<p align="center">
  <img src="assets/oci-a1-macos.jpg" alt="macOS 27.2.1 trên VM Oracle Cloud A1, xem qua Apache Guacamole" width="77%">&nbsp;<img src="assets/oci-a1-ios.jpg" alt="iOS 27.2.1 trên VM Oracle Cloud A1, xem qua Apache Guacamole" width="20.7%"><br>
  <sub>macOS và iOS trên A1, điều khiển từ trình duyệt qua Apache Guacamole.</sub>
</p>

---

Đây là [tiann/iDroid](https://github.com/tiann/iDroid) được chỉnh để chạy trên đúng một loại
máy: VM Always Free `VM.Standard.A1.Flex` của Oracle Cloud với 4 OCPU (Ampere Neoverse-N1) và
24 GB RAM. Một Docker image, `ghcr.io/ptrinh/idroid-oci-a1`, khởi động iOS 27.2.1 (iPhone 14)
hoặc macOS 27.2.1 (MacBook Air M1) nguyên bản trên máy đó, và bạn dùng nó qua trình duyệt
hoặc phần mềm remote desktop.

Không có trình giả lập hay hypervisor nào. CPU của VM là arm64, giống chip của Apple, nên mã
của Apple chạy thẳng trên đó; một chương trình nhỏ tên `ikernel` đóng vai nhân của Apple và
trả lời từng lời gọi hệ thống trên nền Linux.

Có thể coi đây là một **Hackintosh trên đám mây**, theo kiểu khác thường: không OpenCore, không
kext vá, không x86 và không máy ảo. Mã arm64 nguyên bản của Apple chạy trong container, và
[nhiều máy chạy song song được](#nhiều-máy-trên-một-vm) trên cùng một VM miễn phí.

| Hệ điều hành | Tình trạng trên A1 | RAM | Đĩa |
| --- | --- | --- | --- |
| **iOS 27.2.1** (iPhone 14) | lên tới Home Screen và có mạng; vẽ hình không cần GPU | 6 GB | khoảng 40 GB |
| **macOS 27.2.1** (MacBook Air M1) | thử nghiệm: đăng nhập được vào desktop, Terminal mở và gõ được; mọi điểm ảnh do CPU vẽ nên hiển thị chậm | 9 GB | khoảng 65 GB |

> **Đang phát triển.** Sẽ có chỗ chưa mượt, có dịch vụ và ứng dụng chưa chạy. Image không
> chứa phần mềm nào của Apple: nó tải firmware từ máy chủ của Apple về VM của bạn.
>
> "Free trọn đời" dựa trên gói Always Free của Oracle Cloud; điều kiện của gói do Oracle quyết
> định và có thể thay đổi.

**Phần cứng khác.** Điện thoại, máy tính bảng, bo mạch arm64 khác và các hệ điều hành khác mà
bản gốc hỗ trợ không thuộc phạm vi của fork này: xem
[tiann/iDroid](https://github.com/tiann/iDroid). Image chạy được trên mọi máy Linux arm64 có
nhân 5.13 trở lên, nhưng chỉ được tinh chỉnh và thử trên máy A1 nói trên. Số đo đứng sau các
giá trị mặc định nằm ở [docs/oci-a1.md](docs/oci-a1.md) (tiếng Anh).

## 0. Lấy máy A1 miễn phí

Hướng dẫn từng bước nằm ở
[ptrinh/oracle-free-public: Getting the free A1 with 4 OCPUs and 24 GB](https://github.com/ptrinh/oracle-free-public/blob/main/docs/get-a1.md)
(tiếng Anh). Tóm tắt:

1. **Đăng ký** tại [oracle.com/cloud/free](https://www.oracle.com/cloud/free/). **Home region**
   về sau không đổi được, và thực tế Singapore khó lấy máy hơn nhiều so với region lớn như
   Ashburn.
2. **Nâng lên Pay As You Go.** Trang Always Free của Oracle ghi mọi tài khoản được 2 OCPU và
   12 GB A1; bảng giá của Oracle lại ghi 3.000 OCPU-giờ và 18.000 GB-giờ đầu mỗi tháng là miễn
   phí, tức 4 OCPU và 24 GB. Các máy của fork này chạy 4/24 trên tài khoản Pay As You Go. Hãy
   tự đọc cả hai trang: chúng có thay đổi.
3. **Đặt giới hạn và cảnh báo trước khi tạo bất cứ thứ gì**: `oci/quota.sh` (chỉ tạo được tài
   nguyên miễn phí) và `oci/budget.sh` (gửi mail ngay khi phát sinh chi phí thật).
4. **Để script chờ máy**: `oci/create-a1.sh` hỏi lại mỗi hai phút tới khi Oracle có máy, mất
   vài giờ tới vài ngày. Image Ubuntu 24.04 (aarch64), shape `VM.Standard.A1.Flex`, 4 OCPU,
   24 GB, boot volume 150 đến 200 GB.

## 1. Chuẩn bị VM

| | iOS | macOS |
| --- | --- | --- |
| RAM cho container | 6 GB | 9 GB |
| Đĩa trống | khoảng 40 GB | khoảng 65 GB |
| Tải từ Apple ở lần chạy đầu | khoảng 11 GB | khoảng 14 GB |
| Lần chạy đầu, với 2 nhân | khoảng 20 phút tới Home Screen | tải về, khoảng 10 phút chuẩn bị, rồi lần khởi động và đăng nhập đầu khá chậm |

- Shape `VM.Standard.A1.Flex` với 4 OCPU và 24 GB (toàn bộ hạn mức Always Free), image Linux
  arm64 có nhân 5.13 trở lên (Ubuntu 22.04 và 24.04 đều được). Đặt boot volume đủ lớn cho
  thứ bạn định chạy: 150 GB trong 200 GB miễn phí chứa được cả hai hệ và còn dư.
- Cả hai hệ chạy song song được trên VM đó: 15 trong 24 GB, mỗi hệ 2 trong 4 nhân.
- Cài Docker kèm plugin Compose (Ubuntu: `sudo apt install docker.io docker-compose-v2`, rồi
  `sudo usermod -aG docker $USER` và đăng nhập lại).
- Không mở cổng nào trong security list của VM. Trang xem và VNC đều không mã hoá, trang xem
  không có xác thực: các cổng bên dưới chỉ mở trên loopback của VM, bạn truy cập qua SSH hoặc
  mạng riêng như Tailscale.

## 2. Khởi chạy iOS, macOS hoặc cả hai

```sh
curl -fsSLO https://raw.githubusercontent.com/ptrinh/iDroid-OCI-A1/main/docker-compose.oci-a1.yml
export IDROID_VNC_PASSWORD=change-me     # optional; up to 8 characters count
docker compose -f docker-compose.oci-a1.yml up -d ios    # iPhone
docker compose -f docker-compose.oci-a1.yml up -d mac    # macOS
docker compose -f docker-compose.oci-a1.yml logs -f mac  # watch the download and the boot
```

| | trang xem web | VNC | volume |
| --- | --- | --- | --- |
| `ios` | 127.0.0.1:8080 | 127.0.0.1:5900 | `idroid-data` |
| `mac` | 127.0.0.1:8081 | 127.0.0.1:5901 | `idroid-mac-data` |

`IDROID_VNC_PASSWORD` là tuỳ chọn; VNC chỉ tính 8 ký tự đầu. Lệnh tương đương bằng tay, cho
iOS:

```sh
docker run -dt --name idroid-ios --platform linux/arm64 --security-opt seccomp=unconfined \
  --cpus 2 --cpu-shares 16 -m 6g --restart no \
  -p 127.0.0.1:8080:8080 -p 127.0.0.1:5900:5900 -v idroid-data:/data \
  -e IDROID_PROFILE=a1 ghcr.io/ptrinh/idroid-oci-a1:latest
```

Với macOS: `-m 9g`, `-e IDROID_DEVICE=MacBookAir10,1`, volume và cổng riêng. Giữ `-t`
(Compose: `tty: true`): thiếu terminal thì macOS dừng sớm lúc khởi động. Mỗi container bị giới
hạn ở 2 trong 4 nhân với độ ưu tiên thấp, để việc khởi động hay cài đặt không làm đói các dịch
vụ khác trên VM. Nếu chỉ chạy một hệ và không chạy gì khác, hãy cho nó cả 4 nhân (`cpus: 4`).

Image không chứa phần mềm Apple. Lần chạy đầu tải firmware từ Apple vào volume và chuẩn bị;
các lần sau dùng lại volume và mất một đến hai phút.

## 3. Xem và điều khiển

Từ máy của bạn:

```sh
ssh -L 8080:127.0.0.1:8080 -L 8081:127.0.0.1:8081 user@your-vm
```

rồi mở http://127.0.0.1:8080 (iOS) hoặc http://127.0.0.1:8081 (macOS). Bấm vào hình trước để
nó nhận bàn phím. Trên iOS, chuột là ngón tay; các nút dưới hình là Home Swipe, Wake / Power,
hai phím âm lượng và Control Center. Trên macOS, chuột, con lăn và bàn phím đều được chuyển
vào, phím ⌘ là phím Meta của trình duyệt.

**macOS, lần đầu.** Đăng nhập tài khoản `darwin`, mật khẩu `darwin`. Lần đăng nhập đầu mất vài
phút để tạo cache và shader. Khi desktop đã lên, khởi động lại container một lần
(`docker compose -f docker-compose.oci-a1.yml restart mac`): lần sau nó đọc cache shader và
dùng ít RAM hơn hẳn. Làm tương tự sau khi kéo image mới hoặc đổi danh sách dịch vụ bên dưới.
Đừng để màn hình đăng nhập treo: chừng nào chưa ai đăng nhập, hai dịch vụ của macOS chiếm hơn
một nhân CPU. Hãy đăng nhập, rồi khoá màn hình (Control-Command-Q) nếu muốn khoá.

**Cả hai** ra Internet qua VM, không cần cấu hình gì.

## 4. Tinh chỉnh

Đặt biến trong mục `environment:` của file Compose, hoặc bằng `-e`. Thay đổi có hiệu lực ở
lần khởi động kế tiếp của container; biến ghi *một lần* được viết vào file của hệ điều hành ở
lần đầu và không tự hoàn lại khi bạn bỏ biến.

`IDROID_PROFILE=a1` (file Compose đã đặt sẵn) chọn các giá trị mặc định dưới đây.

Chung cho cả hai hệ:

| Biến | Mặc định với `a1` | Tác dụng |
| --- | --- | --- |
| `IDROID_DEVICE` | `iPhone14,7` | `MacBookAir10,1` để chạy macOS |
| `IDROID_REFRESH` | `30` | tần số quét của màn hình: giảm một nửa số khung phải vẽ và gửi |
| `IDROID_WEB_FPS` | `15` | số khung hình mỗi giây gửi tới trang xem web |
| `IDROID_WEB_WIDTH`, `IDROID_WEB_QUALITY` | | hình của trang xem: chiều rộng (pixel) và chất lượng JPEG |
| `IDROID_WEB_IDLE` | `15` | số giây không có người xem thì ngừng đọc hình (`0`: không bao giờ ngừng) |
| `IDROID_VNC_PORT` | `5900` | `0` để tắt máy chủ VNC |
| `IDROID_VNC_PASSWORD` | không có | mật khẩu VNC; không đặt thì ai tới được cổng là vào được |
| `IDROID_VNC_WIDTH` | chiều rộng của trang xem (720 với điện thoại) | màn hình rộng hơn sẽ được thu nhỏ về mức này khi qua VNC |
| `IDROID_VNC_CTRL_CMD` | `0` | `1` đổi Control thành Command, cho bàn phím PC điều khiển macOS |
| `IDROID_KEEP_FIRMWARE` | `0` | `1` giữ lại firmware đã tải sau khi cài |
| `IDROID_KSM` | `1` | cho phép kernel của máy chủ gộp các trang bộ nhớ của container này với trang giống hệt của container khác. Chỉ là cho phép: không có gì được gộp cho tới khi máy chủ bật KSM (`scripts/a1-host-memory.sh on ksm`, xem [Nhiều máy trên một VM](#nhiều-máy-trên-một-vm)). `0` để container này đứng ngoài |

Riêng iOS:

| Biến | Mặc định | Tác dụng |
| --- | --- | --- |
| `IDROID_IOS_GUEST_EXTRAS` | `0` | `1` cài thêm các phần bản gốc dành cho điện thoại mà máy chủ không cần: hook thanh trạng thái và cảm biến, AirDrop, driver loa |

Riêng macOS:

| Biến | Mặc định với `a1` | Tác dụng |
| --- | --- | --- |
| `IDROID_MAC_COMPUTER_NAME` | `Mac` | tên máy (computer name trong Sharing; các chữ, số và dấu gạch của nó thành host name) |
| `IDROID_MAC_FULL_NAME` | `Darwin` | tên tài khoản hiển thị ở màn hình đăng nhập và menu. Tên ngắn và thư mục home vẫn là `darwin` |
| `IDROID_MAC_PASSWORD` | `darwin` | mật khẩu đăng nhập và `sudo`; gợi ý lộ mật khẩu mặc định cũng bị bỏ. Nên đặt trước lần đăng nhập đầu: đổi sau thì mật khẩu mới không mở được login keychain mà macOS đã tạo bằng mật khẩu cũ. Đọc được qua `docker inspect` |
| `IDROID_MAC_PANEL` | `1280x720@166` | kích thước desktop, `WxH[@PPI]`. Giảm số điểm ảnh là cách duy nhất làm việc vẽ bằng CPU nhanh lên rõ rệt |
| `IDROID_MAC_WALLPAPER` | `#1D2545` | desktop một màu (`#RRGGBB`); để trống thì giữ ảnh nền của Apple. *Một lần* |
| `IDROID_MAC_SCREENSAVER` | `0` | `1` giữ screen saver. Phim của nó được giải mã và vẽ bằng CPU: khoảng 1,6 nhân suốt thời gian desktop để yên |
| `IDROID_MAC_WIDGETS` | `0` | `1` giữ widget trên desktop và Notification Centre (chín tiến trình, khoảng 0,3 GB) |
| `IDROID_MAC_STORAGE` | `1` | bản cài mới được dọn khoảng 5 GB ứng dụng, font và dữ liệu ngôn ngữ trước lần khởi động đầu (từ `storage` bên dưới); `0` cài đầy đủ |
| `IDROID_MAC_TRIM` | `all` | những thứ tắt thêm, xem bên dưới. iOS có biến tương tự `IDROID_IOS_TRIM` (`services`, `motion`, `all`), mặc định cũng là `all`; `services` của iOS tắt 26 dịch vụ, gồm cả các daemon của Maps: nếu tắt định vị mà để chúng lại thì iPhone rảnh vẫn chiếm 1,5 nhân từ lần khởi động thứ hai |
| `IDROID_MAC_DISABLE_JOBS` | 28 nhãn launchd | các dịch vụ không bao giờ khởi động: iCloud, Photos, Software Update, định vị, lập lịch chạy nền, Wi-Fi, thiết bị gần, media remote, các dịch vụ của Siri, đo lường từ xa, widget. Đặt danh sách riêng của bạn, hoặc để trống nếu không muốn tắt gì |
| `IDROID_MAC_LAZY_JOBS` | `com.apple.chronod com.apple.systemsettingsagent` | các dịch vụ chỉ khởi động khi được gọi lần đầu, không phải lúc đăng nhập |
| `LP_NUM_THREADS` | số CPU được cấp, tối đa 2 | số luồng của bộ dựng hình phần mềm |
| `IDROID_LINK_PACE` | `1` | bộ tổng hợp hình chỉ vẽ những khung người xem đọc được; `0` để nó chạy tự do (nhìn chậm hơn) |
| `IDROID_GPU` | `1` | `0` không chạy GPU host (khi đó macOS không hiện gì) |

`IDROID_MAC_TRIM` nhận một hoặc nhiều từ sau, cách nhau bằng dấu cách hoặc dấu phẩy. Cấu hình
`a1` của fork này khởi đầu ở mức gọn nhất có thể nên mặc định là `all`; mỗi từ lấy đi một thứ
bạn nhìn thấy được, và `IDROID_MAC_TRIM: ""` (để trống) giữ lại tất cả. `storage` không nằm
trong `all`: macOS do `a1` cài mới được dọn một lần trước lần khởi động đầu
(`IDROID_MAC_STORAGE: "0"` để từ chối), còn macOS đã cài sẵn thì chỉ khi bạn ghi rõ từ này:

| Từ | Tắt | Bạn mất |
| --- | --- | --- |
| `services` | 18 dịch vụ khởi động khi cần rồi chạy luôn | truy cập dữ liệu của Contacts, Calendar và Clock, tra vị trí của Maps và Weather, gợi ý của Siri |
| `motion` | hoạt ảnh cửa sổ, Dock và Finder; bật Reduce Motion. *Một lần* | các hoạt ảnh |
| `widgets` | trình chủ widget | không mất thêm gì với `a1`, vì đã tắt sẵn |
| `all` | cả ba mục trên | |
| `storage` | xoá khoảng 45 ứng dụng, font tiếng Nhật và Hàn, dữ liệu các ngôn ngữ khác, ảnh nền không dùng và log. *Một lần, và vĩnh viễn*: chỉ cài lại mới có lại, nên `all` không bao gồm nó | các ứng dụng và ngôn ngữ đó. Tiếng Anh, tiếng Việt và tiếng Trung được giữ |

```yaml
    environment:
      IDROID_DEVICE: "MacBookAir10,1"
      IDROID_PROFILE: "a1"
      IDROID_MAC_TRIM: "motion"            # giữ Contacts, Calendar, tra vị trí của Maps
      IDROID_MAC_PANEL: "1152x648@166"
```

## 5. Remote desktop bằng Apache Guacamole

Image có sẵn máy chủ VNC cho cả hai hệ (`docker/vnc_server.py`): cùng hình ảnh, cùng chuột và
bàn phím như trang xem web, dùng được từ màn hình đăng nhập, và không tốn gì khi không ai kết
nối. iOS và macOS ở đây không có máy chủ RDP, nên trong Guacamole giao thức của kết nối là
**VNC**, không phải RDP.

Nếu Guacamole chạy trên cùng VM, hãy để `guacd` tới được các cổng. Cách đơn giản nhất là thêm
một file Compose bên cạnh file đầu:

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

(`guacd` khi đó nghe ở cổng 4822 của máy chủ: giữ cổng này đóng với bên ngoài, như security
list vẫn làm theo mặc định.) Kèm file `guac-home/user-mapping.xml`:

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

Chạy bằng `docker compose -f guacamole.yml up -d` rồi mở http://127.0.0.1:8088/guacamole qua
đường hầm SSH, hoặc đặt sau proxy HTTPS của bạn. Nếu Guacamole của bạn lưu kết nối trong cơ sở
dữ liệu, hãy tạo hai kết nối tương tự trong trang cài đặt của nó.

- **Encodings** phải là `tight zlib raw`. Danh sách mặc định của Guacamole không có Tight,
  thiếu nó thì mọi thay đổi được gửi không nén. Có nó thì chỉ phần màn hình thay đổi được
  gửi, dưới dạng JPEG.
- **Cursor** đặt `remote` để chỉ hiện con trỏ của hệ điều hành. Đặt `local` sẽ thấy hai con
  trỏ.
- **Password** là `IDROID_VNC_PASSWORD`. VNC chỉ so 8 ký tự đầu, nên hãy coi nó là cái chốt
  cửa chứ không phải ổ khoá: cổng vẫn phải nằm trên loopback hoặc mạng riêng.
- **Guacamole ở máy khác**: chuyển tiếp cổng sang đó bằng SSH
  (`ssh -N -L 5901:127.0.0.1:5901 user@your-vm`) rồi trỏ kết nối vào cổng đã chuyển tiếp.
- VNC không mang theo: clipboard, âm thanh, phím nguồn và âm lượng của iOS (trang xem web có
  nút cho các phím này; về Home thì vuốt từ mép dưới lên).

Phần mềm VNC nào khác cũng dùng được theo cách đó (`vnc://127.0.0.1:5901` qua đường hầm).

## 6. Bảo trì

```sh
docker compose -f docker-compose.oci-a1.yml pull && docker compose -f docker-compose.oci-a1.yml up -d
docker compose -f docker-compose.oci-a1.yml stop mac          # stop; the volume stays
docker compose -f docker-compose.oci-a1.yml down -v           # remove both systems and their data
```

Dòng đầu cập nhật image, dòng hai dừng macOS (volume vẫn còn), dòng ba xoá cả hai hệ cùng dữ
liệu. Hệ được cài bởi image cũ sẽ tự được cập nhật ở mỗi lần khởi động. Sau khi cập nhật, khởi
động lại macOS thêm một lần (xem trên).

## 7. Khi có trục trặc

| Hiện tượng | Nguyên nhân và cách xử lý |
| --- | --- |
| macOS dừng sớm lúc khởi động | thiếu terminal: chạy với `-t` hoặc `tty: true` |
| macOS mất thanh menu sau khi cập nhật hoặc đổi danh sách dịch vụ | khởi động lại container một lần |
| Một nhân CPU trở lên bận dù không ai dùng macOS | màn hình đăng nhập đang treo: hãy đăng nhập. Hoặc screen saver đã bị bật lại |
| iOS vuốt và cuộn chậm | mọi điểm ảnh do CPU vẽ. Đặt `IDROID_IOS_DISPLAY: "780x1688@2"` rồi khởi động lại: ít điểm ảnh hơn 2,25 lần, số khung hình tăng khoảng gấp đôi (đo được 4,8 lên 10,9 khung/giây). Cái giá: thanh trạng thái mất đồng hồ và một biểu tượng trên thanh công cụ Safari vẽ sai. Bỏ biến đi là trở lại như cũ |
| Mọi thứ vẽ chậm | không có GPU, CPU phải vẽ. Dùng `IDROID_MAC_PANEL` nhỏ hơn, thêm `motion` vào `IDROID_MAC_TRIM`, giữ desktop một màu |
| Hai con trỏ trong Guacamole | đặt cursor của kết nối thành `remote` |
| Guacamole chậm và mạng bận | encodings của kết nối không phải `tight zlib raw` |
| Safari trên iOS báo không có kết nối | image cũ từ trước 2027: kéo image hiện tại |
| Hết RAM ở lần khởi động macOS đầu tiên | lần đầu phải biên dịch mọi shader: cấp 9 GB cho container, và khởi động lại một lần sau khi đăng nhập |

Log: `docker compose -f docker-compose.oci-a1.yml logs mac`, và trong volume là
`/data/mac/gpu-host.log`.

## Nhiều máy trên một VM

Fork này được tinh chỉnh để một máy A1 miễn phí chứa được nhiều hơn một máy, cho một nhóm nhỏ
hoặc cho nhiều agent:

- **Mỗi bản cài là một máy riêng.** `fwprep` cấp cho mỗi volume số serial, serial bo mạch,
  UUID phần cứng, ECID và địa chỉ MAC riêng, sinh ngẫu nhiên và giữ nguyên qua các lần khởi
  động lại và cập nhật. Hãy cài mới từng máy: volume sao chép là cùng một máy xuất hiện hai
  lần (`scripts/a1-clone.sh`, bên dưới, xoá danh tính của bản sao để nó nhận danh tính mới). `IDROID_MAC_COMPUTER_NAME`, `IDROID_MAC_FULL_NAME` và `IDROID_MAC_PASSWORD` đặt tên và
  khoá từng máy.
- **Mỗi máy một service**: chép service `mac` (hoặc `ios`) trong file Compose với tên, volume
  và cặp cổng riêng (8082 và 5902, v.v.), rồi tạo cho mỗi máy một kết nối Guacamole.
- **Chứa được bao nhiêu.** Một macOS ở desktop giữ khoảng 3,2 GB (tới 8 GB trong lần khởi động
  đầu tiên), một iPhone khoảng 2 GB, nên 24 GB chứa được hai Mac và một iPhone mà vẫn dư. Cho
  các máy mới qua lần khởi động đầu từng cái một.
- **Những gì đã làm để mỗi máy nhỏ lại**: danh sách dịch vụ và mức trim `all` của cấu hình `a1`
  (macOS từ 230 tiến trình và 4,5 GB xuống khoảng 140 và 3,2 GB), một malloc arena cho bộ
  dựng hình, không widget, không screen saver, desktop một màu, trang xem không tốn gì khi
  không ai nhìn, và bộ tổng hợp hình chỉ vẽ những khung có người đọc. Số đo nằm ở
  [docs/oci-a1.md](docs/oci-a1.md).

**Chia sẻ bộ nhớ giữa các máy.** Thêm ba cách để các máy dùng chung bộ nhớ thay vì chỉ thu nhỏ
từng máy. Hai cách thuộc về kernel của máy chủ, container không bật được, nên là một script
chạy trên VM (`sudo scripts/a1-host-memory.sh on|off|status`, và `install` để tự bật mỗi lần
khởi động); không cần đổi gì ở các container. Số đo dưới đây là với hai Mac chạy song song;
còn với hai iPhone: một iPhone được cất đi từ 3,5 GB trong bộ nhớ còn 0,25 GB cộng 0,26 GB đã nén,
KSM đưa bộ nhớ anonymous của cả hai từ 3,0 GB xuống 1,0 GB (phần lớn là gộp ngay trong từng
iPhone, nên một máy chạy riêng cũng được lợi) với giá 9% một nhân, và bản clone chỉ thêm 3,2 GB
đĩa vào 22 GB của máy đầu và có số serial riêng. Chi tiết ở
[docs/oci-a1.md](docs/oci-a1.md#several-machines-memory-that-is-shared-or-put-away).

| Cách | Bật thế nào | Mặc định | Đo với hai Mac |
| --- | --- | --- | --- |
| **Swap nén trong RAM (zram)**: máy không ai dùng được ép ra khỏi bộ nhớ | máy chủ: `sudo scripts/a1-host-memory.sh on zram`; `park TÊN` để cất một máy ngay | tắt | một Mac rảnh từ 5,4 GB trong bộ nhớ còn 0,4 GB cộng 0,8 GB đã nén; cú bấm đầu tiên sau đó mất 2,6 giây thay vì 2,05 giây, cú kế tiếp như cũ |
| **Gộp trang giống nhau (KSM)** | container: `IDROID_KSM=1`; máy chủ: `sudo scripts/a1-host-memory.sh on ksm` | container: bật (chỉ là cho phép). Máy chủ: tắt | 5,5 GB bộ nhớ anonymous của hai máy còn 3,6 GB; tiến trình quét của kernel tốn 6% một nhân suốt thời gian bật. Không dùng cho các máy mà người dùng không được biết gì về nhau: việc gộp trang có thể bị đo thời gian để dò |
| **Một bản hệ thống dùng chung**: máy mới có file hệ thống là hard link tới file của một máy đã cài | `scripts/a1-clone.sh VOLUME FROM TO mac` (thử nghiệm; đọc phần đầu script trước) | tắt | bản sao thêm 7,7 GB vào 31 GB của máy đầu và chỉ bị tính 0,9 GB trang file so với 2,4 GB của máy đầu. Các máy dùng chung file phải chạy cùng một image |

Nên bật zram trước: nó không tốn gì cho tới khi thiếu bộ nhớ.

Giới hạn tới trước là CPU chứ không phải RAM: bốn nhân phải vẽ mọi điểm ảnh của mọi máy, nên
các máy được dùng cùng lúc sẽ làm chậm lẫn nhau.

## Cách hoạt động

- **`ikernel` đóng vai XNU.** Mọi lời gọi hệ thống của hệ điều hành khách được bắt bằng
  `seccomp` và do `ikernel` trả lời (lời gọi BSD, Mach IPC, IOKit…). Mỗi tiến trình khách là
  một tiến trình Linux bình thường trong container.
- **Mạng là mạng của VM.** Socket của khách chính là socket của máy chủ, và một dịch vụ nhỏ
  trong khách trả lời việc phân giải tên miền, nên iOS và macOS có mạng mà không cần thiết lập.
- **Đồ hoạ không cần GPU.** WindowServer của macOS cần thiết bị Metal. Metal được
  [reims-vgpu](https://github.com/steelbrain/reims-vgpu) chuyển thành Vulkan, và vì VM không
  có GPU nên Vulkan là llvmpipe của Mesa, tức là CPU. Vì vậy macOS hiển thị chậm và giảm số
  điểm ảnh là cách giúp nhiều nhất. iOS tự vẽ bằng phần mềm.
- **Hình ảnh đi ra qua trang xem.** `docker/web-panel.py` gửi hình cho trình duyệt,
  `docker/vnc_server.py` gửi cho phần mềm VNC; cả hai chỉ gửi khi có người xem.
- **Lệnh mà CPU không có.** Neoverse-N1 cũ hơn đời chip mà macOS 27 nhắm tới; `ikernel` giả
  lập vài lệnh Armv8.5 mà nó gặp.
- **Hệ điều hành được chuẩn bị một lần.** `fwprep` giải nén firmware vào volume và quyết định
  dịch vụ nào của hệ được chạy; các biến ở trên là đầu vào của nó.

## Phần còn lại

Cách tự build image, cách cập nhật fork theo bản gốc, danh mục tài liệu, ghi chú pháp lý và
giấy phép (GPL-3.0-or-later) nằm trong [README tiếng Anh](README.md#building-the-image-yourself).
Bản tiếng Anh là bản chuẩn khi các bản dịch khác nhau.

iDroid là dự án độc lập, không liên kết với và không được Apple hay Google bảo trợ. iOS,
iPhone, Mac, macOS và MacBook là nhãn hiệu của Apple Inc.
