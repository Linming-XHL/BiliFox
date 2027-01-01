# 线程撕裂者（BTR）

BiliFox 的可选原生下载加速插件，基于 [Bilibili-thread-ripper](https://github.com/MrTangLuyao/Bilibili-thread-ripper)（MIT）以及 [PiliPlus 原生移植](https://github.com/lemonteaau/PiliPlus/tree/f023233061b7e5a4b4a788b3c8b24a9424c1827f)（GPL-3.0；移植下载核心对照 BTR 2026.11.15.1）。原项目版权声明见 [MIT notice](licenses/bilibili-thread-ripper.txt)。

- 设置 → 插件 → 线程撕裂者：默认关闭。点击详情可配置自动并发、手动并发数（4–64）、剧集加速；下次加载生效。
- BiliFox 的 media_kit/mpv 继续负责 demux、解码、画质/音轨、弹幕、字幕、倍速和拖动。只在已有 DASH 播放地址上使用本地随机端口 Range 代理，通过多个连接并行请求、排序、校验字节，按原顺序交给播放器。音视频共享连接预算，空闲/关闭时不下载。
- 自适应调度按缓冲压力和实测有效吞吐调整连接数，含慢节点退避、重试与取消机制。只有视频/音频同一表示的 API 下发 HTTPS 地址进入调度；不改写签名、不合成跨 CDN URL、不跟随重定向、不传递 Cookie 或账号令牌，不绕过任何访问控制。只接受 Bilibili 可信媒体域和明确的官方 Akamai 媒体主机。用户设置的音频不跟随 CDN 时保持直连音频。
- 加速失败退回该视频原选地址，关闭/更换播放源释放代理；旧签名过期由正常播放器重载处理。代理仅监听 127.0.0.1，使用不可预测会话路径。
- 普通 DASH 视频和允许且非 DRM、非试看剧集可加速。直播、本地文件、非 DASH、需要 DRM 或试看内容及付费课程维持原播放器原有流程。浏览器全接管、MSE、网页悬浮球、国际站重定向与实验性直播加速不适用于此原生移植。
- 多连接并发可能增加网络及电池开销；本地自动化测试不能保证用户真实网络的带宽增益。

回归测试：`flutter test test/thread_ripper_test.dart test/thread_ripper_auto_test.dart test/pages/setting/thread_ripper_defaults_test.dart`。其中模拟真实 Range 206、分块顺序、错误范围、取消、代理监听恢复、吞吐调节以及签名/主机限制。
