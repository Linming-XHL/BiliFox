import 'package:bilifox/pages/danmaku/danmaku_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('live public sender name remains separate from report payload', () {
    const extra = LiveDanmaku(
      id: 'dm1',
      mid: 9000000001,
      senderName: '公开昵称',
      dmType: 0,
      ts: 123,
      ct: 'sign',
    );
    expect(extra.senderName, '公开昵称');
    expect(extra.mid, 9000000001);
    expect(extra.toJson(), {
      'id': 'dm1',
      'mid': 9000000001,
      'dm_type': 0,
      'ts': 123,
      'ct': 'sign',
    });
  });

  test('missing name remains absent; video mid is an opaque string', () {
    const extra = LiveDanmaku(id: 1, mid: 0, dmType: 0, ts: 0, ct: '');
    expect(extra.senderName, isNull);
    expect(VideoDanmaku(id: 1, mid: 'a1b2c3d4').mid, 'a1b2c3d4');
  });
}
