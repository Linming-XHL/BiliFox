# BiliFox casting transports

- **DLNA** sends a single, already-muxed Bilibili TV media URL; it is capped at 720p and does not offer danmaku.
- **哔哩必连 (NVA/1.0)** sends video/episode IDs and receiver controls. The receiver fetches media and danmaku independently. The phone never downloads or combines media. The quality list and actual quality come from the receiver. Account and content restrictions still apply.

The “官” badge denotes protocol compatibility, not device authenticity. Discovery is unauthenticated. Guest mode never sends account credentials; the user can choose to share the playback account key on a trusted LAN for that one cast. NVA itself does not encrypt this exchange. Never log or persist the key in the sender's casting code.

Protocol interoperability reference: [kodi-bilibili-cast (MIT), revision a3a3869](https://github.com/autulin/kodi-bilibili-cast/tree/a3a386901c304ac66c4cd9441295e25a3626b051), which also credits [Macast nirvana](https://github.com/xfangfang/Macast-plugins/tree/main/nirvana). See the receiver's wire framing and its example clients.

The Play request includes field names observed in both the [older official-client capture](https://www.xfangfang.cn/028) and the newer [compatibility test sender](https://github.com/autulin/kodi-bilibili-cast/blob/a3a386901c304ac66c4cd9441295e25a3626b051/tools/cast_test.py). A successful command acknowledgment does not mean playback started; the casting screen distinguishes these stages.

### Current-generation local SOAP projection

[DanmuTV receiver d28b8ae](https://github.com/CurryFishBalls9527/DanmuTV/tree/d28b8aed03e6da6df47469ac22771dc40ae228f4) documents a newer official-client path: AVTransport `SetAVTransportURI` with `bilibili://projection` and encoded identity in DIDL `longDescription`, plus NirvanaControl `GetPlayInfo`. BiliFox implements these wire facts independently; no receiver source is copied. A successful read-only probe selects this path, otherwise legacy binary NVA remains available. A matching media identity and receiver playback state are required for success, not just HTTP 200. No cloud service, media remux, or extra credential authorization is added; the metadata encoding is not encryption against an observer who knows the protocol. The receiver fixture is synthetic, so official TV hardware compatibility still needs to be verified.
