# 评论翻译 (#3831)

上游 [PiliPlus #3831](https://github.com/bggRGjQaUbCoE/PiliPlus/issues/3831)。

2026-12-27 使用问题报告中的公开视频 `BV1XJ2VzfEyV` 进行只读匿名请求，未读取任何用户登录信息。视频公开接口返回 aid `117855748098740`；`Reply/MainList` 返回一条 translationSwitch=2 的公开评论（rpid `324360945393`）。同一条评论的 protobuf 请求使用 type=1、oid、packed repeated rpids，`app.bilibili.com` 与 `grpc.biliapi.net` 均 HTTP/2 200、gRPC status 0，返回对应评论的非空译文。旧域也使用当前 HD 匿名客户端元数据复测成功。

维护中的 BiliPai [68f56bee](https://github.com/jay3-yy/BiliPai/commit/68f56bee17ee94dcdfbda686803aece84574634e) 已使用后者作为原生 gRPC 主机，但该主机通过 HTTP/2 trailers 返回最终状态；本次没有证据证明旧接口全面不可用，因此不盲目切换域名或修改鉴权。缺失状态仍视为明确错误，不将有数据但无最终状态的响应宣称成功。

已定位的客户端问题：成功回包后原先只设置 `translatedContent` / `showTranslation`，正文和楼中楼预览仍直接渲染 `content`。现在统一选择当前展示内容，原评论保留，可反复切换且缓存译文；同一条评论的并发请求受到保护。错误和空译文不会覆盖原文，失败后可以重试；gRPC 错误优先显示服务端可读的状态详情/消息，未返回状态码时明确提示，不再显示空错误。

真实登录账号与设备上的网络、用户实际场景仍需验证，此处不声称已经重现或解决所有服务端/登录态故障。
