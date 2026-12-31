import 'package:bilifox/pages/webview/toy_shell_style.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('stock interactions only removed on a verified Toy scope', () {
    final toy = Uri.parse('https://www.bilibili.com/toy/toys/bili.html');
    final script = toyShellStyle(toy, ready: true, fullRail: true);
    expect(script, contains('location.origin !== "https://www.bilibili.com"'));
    expect(script, contains('location.pathname.split(\'/\')[2] !== "toys"'));
    expect(script, contains('aria-label="点赞"'));
    expect(script, contains('.toy-comments-widget'));
    expect(script, contains('textContent.trim() === \'相关\''));
    expect(script, contains('data-bilifox-bottom'));
    expect(script, contains('pointer-events:none!important'));
    expect(script, contains('controls.every'));
    expect(script, contains('width:100%!important;height:0!important'));
    expect(script, isNot(contains('#toy-shell-sidebar{display:none')));
    expect(script, isNot(contains('iframe.remove')));
    expect(toyShellStyle(toy, ready: false), contains('if (!false) return;'));
  });

  test(
    'details and install invoke only known controls on the verified shell',
    () {
      final uri = Uri.parse('https://www.bilibili.com/toy/toys/bili.html');
      final details = toyShellAction(uri, ToyShellAction.details);
      expect(details, contains('button[aria-label="展开详情"]'));
      expect(details, contains('button[aria-label="收起"]'));
      expect(details, contains('matches.length === 1'));
      expect(
        toyShellAction(uri, ToyShellAction.install),
        contains('button[aria-label="添加到桌面"]'),
      );
      expect(toyShellStyle(uri, ready: true), contains('var known = false'));
    },
  );

  test('no style or bridge is injected into ordinary or spoofed pages', () {
    for (final url in [
      'https://www.bilibili.com/video/BV1xx411c7mD',
      'https://bilibili.com.evil.test/toy/toys/index.html',
      'http://www.bilibili.com/toy/toys/index.html',
      'https://www.bilibili.com:8080/toy/toys/index.html',
      'https://example.org/toy/toys/index.html',
    ]) {
      expect(toyShellStyle(Uri.parse(url), ready: true), isEmpty, reason: url);
      expect(
        toyShellAction(Uri.parse(url), ToyShellAction.details),
        isEmpty,
        reason: url,
      );
    }
  });
}
