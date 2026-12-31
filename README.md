<div align="center">
    <img width="200" height="200" src="assets/images/logo/logo.png">
</div>



<div align="center">
    <h1>BiliFox</h1>
<div align="center">

中文 | [English](README.en.md)

![GitHub repo size](https://img.shields.io/github/repo-size/Linming-XHL/BiliFox)
![GitHub Repo stars](https://img.shields.io/github/stars/Linming-XHL/BiliFox)
![GitHub all releases](https://img.shields.io/github/downloads/Linming-XHL/BiliFox/total)
</div>
    <p>使用 Flutter 开发的哔哩哔哩第三方客户端</p>

<br/>
<br/>
</div>


<br/>

## 适配平台

- [x] Android
- [x] iOS
- [x] Pad
- [x] Windows
- [x] macOS
- [x] Linux


## BiliFox 特色功能

在继承 PiliPlus 的视频、直播、动态、评论及多账号功能基础上，BiliFox 提供以下扩展和优化（包含当前 main 分支已合并、尚未发布的功能）。

### 播放与投屏

- **双 CC 字幕**：可同时选择主、副两条字幕，副字幕缩小并居中显示在主字幕下方。
- **局域网投屏双模式**：普通 DLNA 支持最高 720p；哔哩必连（NVA）兼容设备标有「官」，画质列表及弹幕由接收端能力决定。无需在手机上下载或合成视频，不使用跨局域网云投屏。部分官方电视端仍可能起播失败，详见 [#21](https://github.com/Linming-XHL/BiliFox/issues/21) 和 [投屏说明](docs/nva-cast.md)。
- **播放性能优化**：优化高帧率视频输出、硬件解码相关渲染开销、进度预览查找和图像缓存；精简 Android libmpv，保留原有播放能力。详见 [播放性能](docs/video-output-performance.md) 和 [mpv 精简](docs/mpv-slim.md)。
- **弹幕交互**：支持双指双击切换弹幕；设置 → 弹幕设置 → 显示弹幕发送者（默认关闭，开启前需阅读至少 5 秒免责声明）。仅在能够可靠识别公开身份的场景（如直播）显示昵称并支持进入个人空间；普通视频匿名弹幕不反查身份。

### 外观与交互

- **全局液态玻璃**：设置 → 外观设置 → 液态玻璃，默认关闭，需先开启上方的「悬浮底栏」。支持带折射效果的底栏动画，以及卡片、弹窗、菜单、按钮等共享组件的玻璃样式；不兼容设备或持续掉帧时回退至原材质。
- **评论发图水印**：设置 → 评论设置 → 发图水印，默认关闭，支持中心水印、右下角水印和全局盲水印；使用实际发布账号的用户名，不修改原图。盲水印不保证经过平台转码、裁剪或缩放后仍可识别，详见 [水印说明](docs/comment-watermark.md)。
- **评论翻译**：支持主评论和楼中楼的译文显示及原文切换。

### 插件

- **空降助手（SponsorBlock）**：设置 → 插件 → 空降助手；支持识别并按配置跳过视频片段，采用毫秒级播放位置处理。默认服务器为 `https://bsb.zakofox.cn`；旧版本用户若仍使用失效的旧地址，可在插件设置中重置。
- **大肥鱼消除计划**：设置 → 插件 → 大肥鱼消除计划，默认关闭。支持疑似机器人评论的规则识别、折叠、隐藏、白名单、本地名单、空间鉴定及可选 DeepSeek 精判。识别结果可能出错；清场仅影响本地显示，不会自动举报或拉黑。AI 精判默认关闭，发送前需确认。详见 [插件说明](docs/dafeiyu.md)。

### 内置浏览器与 Toy

- **B 站站内链接原生跳转**：在内置浏览器（包括普通第三方网页）识别视频、个人空间、直播、动态等受支持的 B 站链接，预览目标类型、标题等信息，确认后打开原生页面；取消时保留当前网页。
- **网页登录联动**：支持 B 站官方网页登录态同步；设置 → 隐私设置 → 允许第三方网页登录联动，默认关闭，仅支持用户确认的官方 OAuth 授权流程，不向第三方网站直接共享账号凭据。
- **网页深浅色适配**：向支持深色模式的网页提供当前应用主题偏好，保留 Toy 本地存档。详见 [WebView 登录态与主题](docs/webview-auth.md)。
- **Toy 原生交互**：将已识别的网页右侧操作栏整合至原生底栏，支持点赞、收藏、评论、分享、详情及更多菜单（作者空间、关注、广场、收藏、最近玩过、创作等）。点赞、收藏、关注即时反馈，操作失败时回滚；保留网页游戏和未知控件的回退机制。登录、添加到桌面等能力仍受实际 WebView 和服务端支持限制。

### 性能与体积

- 优化下载流式写盘、离线缓存分组、搜索及名单查询、列表布局和播放器预览缓存，减少不必要的内存占用与计算。
- 优化重复资源和 Windows/Linux 安装包压缩；Android 使用精简 libmpv，保留三个 ABI 和原有播放功能。
- 持续同步 PiliPlus 上游修复；具体变更及构建验证可查看 [Releases](https://github.com/Linming-XHL/BiliFox/releases)、[Pull Requests](https://github.com/Linming-XHL/BiliFox/pulls?q=is%3Apr+is%3Amerged) 和 [性能审计](docs/performance-audit.md)。
- 实际播放流畅度、硬件加速及网页交互表现取决于设备、系统驱动、WebView 和网络环境，编译通过不代表所有机型均已实测。

<br/>

## refactor

- [ ] gRPC [wip]
- [x] 用户界面
- [x] 其他

## feat

- [x] 编辑动态
- [x] DLNA 投屏
- [x] 离线缓存/播放
- [x] 移动端支持点击弹幕悬停、点赞、复制和举报 by [@My-Responsitories](https://github.com/My-Responsitories)
- [x] 播放音频
- [x] 跳过番剧片头/片尾
- [x] 安卓端 `loudnorm` 适配 by [@My-Responsitories](https://github.com/My-Responsitories)
- [x] Win/Mac 支持极验、短信登录 by [@My-Responsitories](https://github.com/My-Responsitories)
- [x] 视频截取动图 by [@My-Responsitories](https://github.com/My-Responsitories)
- [x] AI 原声翻译
- [x] SuperChat
- [x] 播放课堂视频
- [x] 发起投票
- [x] 发布动态/评论支持`富文本编辑`/`表情显示`/`@用户`
- [x] 修改消息设置
- [x] 修改聊天设置
- [x] 展示折叠消息
- [x] 查看用户图文
- [x] 动态话题
- [x] 直播分区
- [x] 分享`视频`/`番剧`/`动态`/`专栏`/`直播`至消息
- [x] 创建/修改/删除关注分组
- [x] 移除粉丝
- [x] 直播弹幕发送表情
- [x] 收藏夹排序
- [x] 稍后再看 ~~`未看`~~ / `未看完` / ~~`已看完`~~ 分类
- [x] WebDAV 备份/恢复设置
- [x] 保存评论/动态
- [x] 高级弹幕 by [@My-Responsitories](https://github.com/My-Responsitories)
- [x] 取消/置顶评论
- [x] 记笔记
- [x] 多账号支持 by [@My-Responsitories](https://github.com/My-Responsitories)
- [x] 屏蔽带货动态/评论
- [x] 互动视频
- [x] 应用内评论和动态可见性检查
- [x] 高能进度条
- [x] 滑动跳转预览视频缩略图
- [x] Live Photo
- [x] 复制/移动/排序收藏夹/稍后再看视频
- [x] 超分辨率
- [x] 合并弹幕
- [x] 会员彩色弹幕
- [x] 播放全部/继续播放/倒序播放
- [x] Cookie登录
- [x] 显示视频分段信息
- [x] 调节字幕大小
- [x] 调节全屏弹幕大小
- [x] 收藏夹/稍后再看多选删除
- [x] 搜索用户动态
- [x] 直播弹幕
- [x] 修改头像/用户名/签名/性别/生日
- [x] 创建/编辑/删除收藏夹
- [x] 评论楼中楼查看对话
- [x] 评论楼中楼定位点击查看的评论
- [x] 评论楼中楼按热度/时间排序
- [x] 评论点踩
- [x] 私信发图
- [x] 投币动画
- [x] 取消/追番，更新追番状态
- [x] 取消/订阅合集
- [x] SponsorBlock
- [x] 显示视频完整合集
- [x] 三连动画
- [x] 番剧三连
- [x] 带图评论
- [x] 视频TAG
- [x] 筛选搜索
- [x] 转发动态
- [x] 合集图片
- [x] 删除/置顶/撤回私信
- [x] 举报用户/评论/视频/动态
- [x] 删除/发布/置顶文本/图片动态
- [x] 其他

## opt

- [x] 专栏界面
- [x] 私信界面
- [x] 收藏面板
- [x] PIP
- [x] 视频封面
- [x] 回复界面
- [x] 系统通知
- [x] 评论显示
- [x] 亮度调节
- [x] 视频播放
- [x] 视频staff
- [x] 防止bottomsheet遮挡全屏视频
- [x] 其他

## fix

- [x] 番剧分集点赞/投币/收藏
- [x] bugs

<br/>

## 功能

- [x] 推荐视频列表(app端)
- [x] 最热视频列表
- [x] 热门直播
- [x] 番剧列表
- [x] 屏蔽黑名单内用户视频
- [x] 无痕模式（播放视为未登录）
- [x] 游客模式（推荐视为未登录）

- [x] 用户相关
  - [x] 粉丝、关注用户、拉黑用户查看
  - [x] 用户主页查看
  - [x] 关注/取关用户
  - [x] 离线缓存
  - [x] 稍后再看
  - [x] 观看记录
  - [x] 我的收藏
  - [x] 站内私信

- [x] 动态相关
  - [x] 全部、投稿、番剧分类查看
  - [x] 动态评论查看
  - [x] 动态评论回复功能

- [x] 视频播放相关
  - [x] 双击快进/快退
  - [x] 双击播放/暂停
  - [x] 垂直方向调节亮度/音量
  - [x] 垂直方向上滑全屏、下滑退出全屏
  - [x] 水平方向手势快进/快退
  - [x] 全屏方向设置
  - [x] 倍速选择/长按2倍速
  - [x] 硬件加速（视机型而定）
  - [x] 画质选择（受视频、账号权限及设备能力限制）
  - [x] 音质选择（视视频而定）
  - [x] 解码格式选择（视视频而定）
  - [x] 弹幕
  - [x] 双 CC 字幕（主字幕 / 副字幕）
  - [x] 记忆播放
  - [x] 视频比例：高度/宽度适应、填充、包含等

- [x] 搜索相关
  - [x] 热搜
  - [x] 搜索历史
  - [x] 默认搜索词
  - [x] 投稿、番剧、直播间、用户搜索
  - [x] 视频搜索排序、按时长筛选

- [x] 视频详情页相关
  - [x] 视频选集(分p)切换
  - [x] 点赞、投币、收藏/取消收藏
  - [x] 相关视频查看
  - [x] 评论用户身份标识
  - [x] 评论(排序)查看、二楼评论查看
  - [x] 主楼、二楼评论回复功能
  - [x] 评论点赞
  - [x] 评论笔记图片查看、保存

- [x] 设置相关
  - [x] 画质、音质、解码方式预设
  - [x] 图片质量设定
  - [x] 主题模式：亮色/暗色/跟随系统
  - [x] 震动反馈(可选)
  - [x] 高帧率
  - [x] 自动全屏
  - [x] 横屏适配
- [ ] 等等

<br/>

## 下载

正式版本请从 [Releases](https://github.com/Linming-XHL/BiliFox/releases) 下载；开发版本可从 [Actions](https://github.com/Linming-XHL/BiliFox/actions) 获取构建产物，或按 [.fvmrc](.fvmrc) 和 [.github/workflows](.github/workflows) 中的配置从源码构建。

| 平台 | 安装包 / 说明 |
| --- | --- |
| Android | arm64-v8a、armeabi-v7a、x86_64 APK，发布版使用固定签名；同签名版本可覆盖安装 |
| Windows x64 | EXE 安装包、ZIP 便携版 |
| Linux x64 | AppImage、DEB、RPM、tar.gz |
| iOS | IPA，需自行签名侧载，不是 App Store 安装包 |
| macOS | DMG，不保证 Apple 公证 |

iOS / macOS 是否提供安装包取决于对应版本的 GitHub Actions macOS 运行器可用性；缺失时以该版本的 Release 说明为准。源码仍保留对应平台支持。

<br/>

## 声明

BiliFox 是第三方客户端。项目按 [GNU GPL v3](LICENSE) 分发。

<br/>

## 致谢

- [bilibili-API-collect](https://github.com/SocialSisterYi/bilibili-API-collect)
- [flutter_meedu_videoplayer](https://github.com/zezo357/flutter_meedu_videoplayer)
- [media-kit](https://github.com/media-kit/media-kit)
- [dafeiyu-cleaner](https://github.com/liyupi/dafeiyu-cleaner)
- [browser-watermark](https://github.com/drvillo/browser-watermark)
- [kodi-bilibili-cast](https://github.com/autulin/kodi-bilibili-cast)
- [dio](https://pub.dev/packages/dio)
- 等等

<br/>
<br/>
<br/>

## Star History

<a href="https://star-history.dera.page/#Linming-XHL/BiliFox&Date">
 <picture>
   <source media="(prefers-color-scheme: dark)" srcset="https://star-history.dera.page/svg?repos=Linming-XHL/BiliFox&type=Date&theme=dark" />
   <source media="(prefers-color-scheme: light)" srcset="https://star-history.dera.page/svg?repos=Linming-XHL/BiliFox&type=Date" />
   <img alt="Star History Chart" src="https://star-history.dera.page/svg?repos=Linming-XHL/BiliFox&type=Date" />
 </picture>
</a>

## 上游

BiliFox 基于 [PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus) 开发，感谢 [PiliPalaX](https://github.com/orz12/PiliPalaX)、[PiliPala](https://github.com/guozhigq/pilipala) 及上游贡献者。
