# WebView 登录态与主题

## B 站官方页面

- 联合投稿邀请、Toy 和普通 B 站 HTTPS 网页使用现有内置 WebView。
- 导航前先等待主账号 Cookie 原生同步，使用限定的 `.bilibili.com` 域、Secure、SameSite=Lax；SESSDATA 强制 HttpOnly。Linux 使用 webview_all_linux 1.5.6 的原生 Cookie 管理，不再往页面/子框架注入账号 Cookie JavaScript。不会把 access_key、access_token 或 refresh_token 当作网页 Cookie 传递。
- 切换主账号、退出登录时串行清理已知官方域中的账号 Cookie 并设置新账号状态，不主动清除其它站点的 Cookie 或 Toy 本地存档；同步失败不自动打开待认证的官方页面。
- 浏览器继续使用现有桌面/移动网页兼容 User-Agent。暂无可靠官方最新 WebView UA 公开资料，故不拼造设备指纹、版本或安全认证字段，不绕过官方风控。
- 不自动提交联合投稿邀请或接受授权。

## 第三方网页登录联动（默认关闭）

官方开放平台网页 OAuth2 授权地址（已更新的 Web 页面）：<https://bilibili.apifox.cn/doc-885676>。仅允许这个受信任的 HTTPS 授权页、唯一 client_id/state/gourl（HTTPS 回调）及用户明确同意的流程，最终的权限和授权确认由官方页面完成。第三方网站只获得官方开放平台产生、按注册回调返回的授权结果；BiliFox 不注入主账号 Cookie、原始 Access Token、MID 或其他内部身份字段给第三方网页。关闭设置时禁止第三方来源的官方登录/授权跳转；嵌入子框架不能发起联动。原生浏览器域隔离和 SameSite 仍适用；不使用破坏 Android 全局 Cookie 的 incognito 实现。

## 主题与存档

Android 应用主题属性与仅网页主题的深色策略、Linux GTK/WebKit 原生深色首选项、Windows WebView2 标准媒体查询仿真，以及 iOS/macOS 原生窗口外观，向网页提供深浅色主题；不强制反色或开启 algorithmicDarkening。内置浏览器不再在打开时自动清空缓存，Toy 的本地数据不应被普通导航删除。手动清理功能保留。

不同版本平台 WebView 的原生主题变化行为仍需真机验证；真正的 B 站登录、邀请确认、Toy 云存档以及第三方 OAuth 网站回调需要已登录账号和真实页面测试。Linux/Windows/Android 由完整 CI 编译验证，不能把静态检查等同于线上功能验证。
