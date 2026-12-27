import 'package:bilifox/pages/webview/toy_shell_style.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('stock interactions only removed on a verified Toy scope', () {
    final toy = Uri.parse('https://www.bilibili.com/toy/toys/bili.html');
    final script = toyShellStyle(toy, ready: true);
    expect(script, contains('location.origin !== "https://www.bilibili.com"'));
    expect(script, contains('location.pathname.split(\'/\')[2] !== "toys"'));
    expect(script, contains('#toy-shell-sidebar .toy-actions'));
    expect(script, contains('aria-label="点赞"'));
    expect(script, contains('.toy-comments-widget'));
    expect(script, contains('textContent.trim() === \'相关\''));
    expect(script, isNot(contains('#toy-shell-sidebar{display:none')));
    expect(script, isNot(contains('iframe.remove')));
    expect(toyShellStyle(toy, ready: false), contains('if (!false) return;'));
  });

  test('no style or bridge is injected into ordinary or spoofed pages', () {
    for (final url in [
      'https://www.bilibili.com/video/BV1xx411c7mD',
      'https://bilibili.com.evil.test/toy/toys/index.html',
      'http://www.bilibili.com/toy/toys/index.html',
      'https://www.bilibili.com:8080/toy/toys/index.html',
      'https://example.org/toy/toys/index.html',
    ]) {
      expect(toyShellStyle(Uri.parse(url), ready: true), isEmpty, reason: url);
    }
  });
}
