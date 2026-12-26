# 视频输出链路优化

播放器依赖 `media_kit_video` 固定到 [上游 42ad16c](https://github.com/bggRGjQaUbCoE/media-kit/commit/42ad16c34cd16ddc65f99cf2135aa6b5698dfb20)。沿用其 MIT 许可和现有 GPU、字幕、缩放、手势与画面组合方式。构建时 `lib/scripts/patch.ps1` 在 `flutter pub get` 后读取 `.dart_tool/package_config.json` 找到该 Git checkout，检查精确提交并应用 `media_kit_video_render.patch`；缓存中已应用的补丁会通过反向检查识别。无额外依赖或画质预设变更。

- Android：不再覆盖 `SurfaceTexture` 的 Flutter 原生帧通知。使用 Flutter 3.50.4 `SurfaceTextureEntry.setOnFrameConsumedListener`，只向 Dart 发送一次首帧事件，避免每帧通过反射获取 FlutterJNI 和可能阻塞 UI 的循环；释放后不会发送延迟通知。
- Linux/Windows：利用 media-kit 已监听的 `video-out-params` 事件传递完整的源视频显示尺寸。初始、切换媒体时允许自动尺寸查询；稳定播放不需要在渲染线程每帧同步两次调用 `mpv_get_property`。新轨道、旋转、分辨率变化会更新尺寸，暂停时也能重绘。软件输出仍采用已有 1920×1080 的缓冲区边界，只修正等比适配；硬件输出不限制分辨率。
- Linux：没有新帧且纹理尺寸未变化时重用已有出口纹理；新帧、首次分配、尺寸变化仍执行完整的 EGL/FBO 渲染与 `glFinish` 同步，以保留上游兼容 Mesa 的独立出口纹理方案。
- Windows：合并同一轮重复渲染通知，不丢失渲染进行中到来的后续通知；同一 GPU 输出只复制一次至共享 D3D 纹理。在现有互斥锁下保留完整 GPU 同步，按尺寸事件顺序检查过期更新。

依据：[libmpv Render API 线程要求](https://github.com/mpv-player/mpv/blob/master/include/mpv/render.h)、[Flutter 3.50.4 TextureRegistry](https://github.com/flutter/flutter/blob/3.50.4/engine/src/flutter/shell/platform/android/io/flutter/view/TextureRegistry.java)、[Flutter 3.50.4 FlutterRenderer](https://github.com/flutter/flutter/blob/3.50.4/engine/src/flutter/shell/platform/android/io/flutter/embedding/engine/renderer/FlutterRenderer.java)。

## 验证

`flutter test test/plugin/pl_player/video_output_size_test.dart --no-pub` 检查完整 4K、宽/竖屏、分辨率与旋转变更及缺失尺寸。CI 编译 Android、Windows、Linux 后仍需真实设备回归：同一 1080p60、4K60/120 视频，同样播放器设置与显示器刷新率，检查首次播放、切换分 P/清晰度、暂停旋转/全屏、退出释放、弹幕及双字幕。比较连续播放一段相同时间的输出丢帧（`frame-drop-count`）、解码丢帧、`avsync`、CPU/GPU 占用。不要把无真机数据的编译结果当作播放性能实测。
