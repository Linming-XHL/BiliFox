# 大肥鱼消除计划

在 BiliFox 里识别 B 站评论区里的「AI 机器人账号」（俗称大肥鱼），并提供本地隐藏、白名单与批量清场。

## 上游与许可

本功能的检测规则与必要逻辑移植自上游项目：

- 仓库：<https://github.com/liyupi/dafeiyu-cleaner>
- 引用提交：`32866038316f81d77557f20a213b8c3723bf9ce0`（v1.4.0）
- 许可：MIT License，全文见 [`licenses/dafeiyu-cleaner-MIT.txt`](licenses/dafeiyu-cleaner-MIT.txt)

BiliFox 本身以 GPL-3.0 发布，MIT 许可的代码可以并入。上游许可证全文与版权声明已随本目录保留。

## 入口

设置 → 插件 → 大肥鱼消除计划。

- 总开关**默认关闭**。
- 开关与详情入口分开：点击标题进入详情页，右侧开关单独控制启用；关闭时也能进入详情页完成配置。

## 移植了什么

| 模块 | 上游来源 | 本项目文件 |
| --- | --- | --- |
| 检测规则表（昵称 / 签名 / 正文 / 真人特征 / 点名） | `src/detector.js` | `lib/services/dafeiyu/rules.dart` |
| 打分引擎（文本分、账号分、综合判定、等级、点名统计、空间鉴定） | `src/detector.js`、`src/space.js` | `lib/services/dafeiyu/detector.dart` |
| 设置、名单、前科记忆、战绩 | `src/storage.js` | `lib/services/dafeiyu/preferences.dart` |
| 评论区会话：归并、判定、隐藏、折叠、清场、撤销、白名单、显示全部 | `src/comments.js` | `lib/services/dafeiyu/session.dart` |
| gRPC 评论 → 检测输入 | `src/main-world.js`（读组件 `.data`） | `lib/services/dafeiyu/reply_adapter.dart` |
| DeepSeek 逐项评估（评论 / 空间 / 自动 / 看头像） | `src/background.js` | `lib/services/dafeiyu/deepseek.dart` |
| 头像蓝色占比（canvas → dart:ui 解码 32×32 算 HSV） | `src/detector.js` 的 `avatarBlue` | `lib/services/dafeiyu/avatar.dart` |
| 空间鉴定取数（投稿列表 + 头像 + 打分） | `src/space.js` 的 `S.inspect` | `lib/services/dafeiyu/space_inspect.dart` |
| 设置面板 | `popup/popup.js` | `lib/pages/dafeiyu/settings.dart` |
| 评论区标记与操作条 | `src/comments.js` 的 DOM 装饰 | `lib/pages/dafeiyu/comments.dart` |
| 评论区精判入口（手动 / 自动） | `src/comments.js` 的 `llmJudge` / `llmAuto` | `lib/pages/dafeiyu/ai_judge.dart` |
| 空间鉴定报告与昵称旁药丸 | `src/space.js` 的报告卡 | `lib/pages/dafeiyu/space_report.dart` |
| 名单导入导出 | `src/storage.js` 的导出 | `lib/utils/config_archive.dart` + BiliFox 内置 `showImportExportDialog` |

权重、命中上限、理由文案、阈值（默认 60）与 `fish / suspect / human` 三档口径均与上游一致。

接入范围：视频评论、动态/专栏评论、通用评论页、楼中楼详情页；评论判定结果以极小药丸内联在时间/IP 属地旁（楼中楼跟在内容末尾），空间主页在昵称等级徽章右侧显示鉴定药丸。大会员判定以 `vipStatus`（当前是否有效）为准，避免已过期会员被误报为开着大会员。

## 与上游表现层的差异

- **头像蓝色占比**：上游靠浏览器 canvas 读像素，这里用 `dart:ui` 把头像解码缩放到 32×32 后逐像素算 HSV，色相 205~250、饱和度 >0.35、明度 >0.18 的口径与上游一致；需要额外联网拉头像，因此默认关闭，插件总开关也需开启才生效。
- **签名分**：BiliFox 的 gRPC 评论 `Member` 没有签名字段，评论区拿不到签名分；空间鉴定走资料卡时有签名，签名规则在该场景生效。
- **鲸鱼娘形象、武器动画、粒子特效、合成音效、泡泡大炮、图鉴**：浏览器扩展的页面表现层，全部用 BiliFox 现有的 `PBadge`、`ListTile`、`AlertDialog`、主题色重做，不嵌入扩展网页，不引入上游图片与字体资源。
- **名单导入导出**：上游用浏览器下载 / 文件选择器；这里走 BiliFox 内置的剪贴板 / 本地文件导入导出通道，并纳入全局数据压缩包（setting/account/blacklist 等所在的 zip）的 `dafeiyu.json` 条目，导入同样遵守容量上限与双向互斥。
- **空间鉴定**：投稿列表按上游公开接口 `recArchivesByKeywords` 取精确 pubdate；结果以极小药丸内联在昵称等级徽章右侧，点击展开报告，不做上游的印章/动画特效。
- **DeepSeek 看头像**（上游 `llmVision` 的图片输入）：这里只把头像**地址**作为文本附上（不上传头像二进制），且仅在用户显式开启「看头像」时；`llmAuto` 自动精判仍要求先展示实际发送文本并取得用户确认。

## 行为约束

- 关闭时不检测、不额外联网、不改动任何现有评论的显示。
- 清场、隐藏、折叠都只改变本地显示：不删除、不举报、不在 B 站拉黑任何内容。
- 名单容量上限 2000 条。名单已满或本批将超限时**拒绝整批**并提示，不挤掉旧条目；清场前的预检同样不改任何状态。
- 撤销只移除本次新增的名单条目，此前已在名单里的账号保持不变。
- 头像蓝色占比检测默认关闭，开启后也仅在插件总开关开启时才联网拉头像；关闭时不拉头像。
- DeepSeek 精判默认关闭，其下的自动精判与看头像同样默认关闭；密钥只存内存，不写入设置导出与 WebDAV 备份；任何精判（含自动）发送前都先把实际发送的 JSON 原文展示给用户确认，不发送凭据、Cookie 或额外账号资料。
