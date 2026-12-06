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
| DeepSeek 逐项评估 | `src/background.js` | `lib/services/dafeiyu/deepseek.dart` |
| 设置面板 | `popup/popup.js` | `lib/pages/dafeiyu/settings.dart` |
| 评论区标记与操作条 | `src/comments.js` 的 DOM 装饰 | `lib/pages/dafeiyu/comments.dart` |

权重、命中上限、理由文案、阈值（默认 60）与 `fish / suspect / human` 三档口径均与上游一致。

接入范围：视频评论、动态/专栏评论、通用评论页、楼中楼详情页。

## 哪些没有照搬

- **头像蓝色占比**（上游 `avatarBlue`）：依赖浏览器 canvas 读像素，且要为每个账号额外联网拉一次头像。App 内不做，账号分相应少一项，理由里不会出现「头像 xx% 是鲸鱼蓝」。
- **签名分**：BiliFox 的 gRPC 评论数据里 `Member` 没有签名字段，评论区判定拿不到签名分；只有空间鉴定（走 HTTP 资料卡）时才用得上签名规则。
- **鲸鱼娘形象、武器动画、粒子特效、合成音效、泡泡大炮、图鉴**：这些是浏览器扩展的页面表现层，与 App 的交互习惯不协调，全部用 BiliFox 现有的 `PBadge`、`ListTile`、`AlertDialog`、主题色重做，不嵌入任何扩展网页，也不引入上游的图片与字体资源。
- **名单导入导出**：上游用浏览器下载 / 文件选择器实现；App 内没有对应的通用文件通道，本 PR 未实现。
- **空间主页鉴定入口**：打分逻辑已移植为 `judgeFishProfile` 并有测试覆盖，但未接入空间页 UI（需要新增资料卡与投稿列表请求）。
- **DeepSeek 自动精判与看头像**（上游 `llmAuto` / `llmVision`）：不做。只保留用户主动触发并确认文本后的逐项评估。

## 行为约束

- 关闭时不检测、不额外联网、不改动任何现有评论的显示。
- 清场、隐藏、折叠都只改变本地显示：不删除、不举报、不在 B 站拉黑任何内容。
- 名单容量上限 2000 条。名单已满或本批将超限时**拒绝整批**并提示，不挤掉旧条目；清场前的预检同样不改任何状态。
- 撤销只移除本次新增的名单条目，此前已在名单里的账号保持不变。
- DeepSeek 精判默认关闭；密钥只存内存，不写入设置导出与 WebDAV 备份；仅在用户主动选择并确认实际发送的文本后调用，不发送凭据、Cookie 或额外账号资料。
