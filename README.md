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


## refactor

- [ ] gRPC [wip]
- [x] 用户界面
- [x] 其他

## feat

以下包含 main 分支已合并、尚未发布的功能；实际可用性取决于设备、账号权限及服务端能力。

- [x] 编辑动态
- [x] 局域网投屏：普通 DLNA（最高 720p）及哔哩必连（NVA，画质/弹幕取决于接收端；部分电视端仍有[起播问题](https://github.com/Linming-XHL/BiliFox/issues/21)）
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
- [x] 双指双击切换弹幕
- [x] 弹幕举报菜单显示可可靠识别的公开发送者并支持进入主页（默认关闭，需阅读 5 秒免责声明；不反查匿名视频弹幕）
- [x] 会员彩色弹幕
- [x] 播放全部/继续播放/倒序播放
- [x] Cookie登录
- [x] 显示视频分段信息
- [x] 调节字幕大小
- [x] 双 CC 字幕（主、副字幕同时显示，副字幕缩小居中）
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
- [x] 空降助手（SponsorBlock，设置 → 插件，默认开启；默认服务器 `https://bsb.zakofox.cn`，旧地址失效时可重置）
- [x] [线程撕裂者](docs/thread-ripper.md)（默认关闭，DASH 多连接 CDN 并发加速、自动线程数与剧集加速，不改变播放权限）
- [x] [大肥鱼消除计划](docs/dafeiyu.md)（默认关闭，疑似机器人评论检测、本地隐藏、白名单、空间鉴定及可选 DeepSeek 精判；识别可能有误）
- [x] 显示视频完整合集
- [x] 三连动画
- [x] 番剧三连
- [x] 带图评论
- [x] [评论发图水印](docs/comment-watermark.md)（默认关闭，中心、右下角、全局盲水印，使用发布账号用户名，盲水印含 UID；评论及动态图片详情可检查兼容水印，不保证转码后可识别）
- [x] 主评论及楼中楼译文显示、原文切换
- [x] 视频TAG
- [x] 筛选搜索
- [x] 转发动态
- [x] 合集图片
- [x] 删除/置顶/撤回私信
- [x] 举报用户/评论/视频/动态
- [x] 删除/发布/置顶文本/图片动态
- [x] 全局液态玻璃（默认关闭，需先开启悬浮底栏，支持折射动画及共享组件样式）
- [x] 内置浏览器 B 站站内链接预览、确认后原生跳转
- [x] [内置浏览器登录联动与网页深浅色适配](docs/webview-auth.md)（第三方登录联动默认关闭，仅支持用户确认的官方 OAuth 授权）
- [x] Toy 原生底栏（点赞、收藏、评论、分享、详情、关注及更多入口；保留网页游戏与兼容回退）
- [x] 极验 v4 登录验证
- [x] 直播长按点赞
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
- [x] [高帧率视频输出与硬件解码相关渲染优化](docs/video-output-performance.md)
- [x] [Android libmpv 精简](docs/mpv-slim.md)（保留播放能力及三个 ABI）
- [x] [下载流式写盘、离线缓存分组、搜索/名单查询、列表布局及视频进度预览优化](docs/performance-audit.md)
- [x] 重复资源及 Windows/Linux 安装包无损压缩优化
- [x] 空降助手毫秒级跳过定位与防重复跳过
- [x] 防止bottomsheet遮挡全屏视频
- [x] 其他

## fix

- [x] 番剧分集点赞/投币/收藏
- [x] 播放源 CDN 地址改写导致连接超时
- [x] 主评论及楼中楼翻译结果未显示
- [x] Toy 点赞、收藏、关注状态需要重进才能刷新（即时反馈，失败时回滚）
- [x] Toy 网页右侧栏操作整合至原生底栏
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
  - [x] 局域网投屏（DLNA / 哔哩必连）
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
  - [x] 悬浮底栏、全局液态玻璃
  - [x] 评论发图水印
  - [x] 第三方网页登录联动（默认关闭）
  - [x] 插件设置（空降助手、线程撕裂者、大肥鱼消除计划）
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

<a href="https://www.star-history.com/?repos=linming-xhl%2Fbilifox&type=date&legend=top-left">
 <picture>
   <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=linming-xhl/bilifox&type=date&theme=dark&legend=top-left" />
   <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/chart?repos=linming-xhl/bilifox&type=date&legend=top-left" />
   <img alt="Star History Chart" src="https://api.star-history.com/chart?repos=linming-xhl/bilifox&type=date&legend=top-left" />
 </picture>
</a>

## 上游

BiliFox 基于 [PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus) 开发，感谢 [PiliPalaX](https://github.com/orz12/PiliPalaX)、[PiliPala](https://github.com/guozhigq/pilipala) 及上游贡献者。
