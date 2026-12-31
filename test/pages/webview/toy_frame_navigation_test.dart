import 'dart:convert';

import 'package:bilifox/pages/webview/toy_frame_navigation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final shell = Uri.parse('https://www.bilibili.com/toy/toys/bili.html');
  String request(
    String target, {
    String source = 'https://www.bilibilitoy.com',
  }) =>
      ToyFrameNavigation.messagePrefix +
      jsonEncode({'source': source, 'target': target});

  test('accepts public web and Bilibili link requests from a Toy frame', () {
    for (final link in [
      'https://www.bilibili.com/toy/example/index.html',
      'https://space.bilibili.com/13450091',
      'https://example.org/page?x=1#section',
      'bilibili://video/123',
    ]) {
      expect(
        ToyFrameNavigation.targetFromMessage(request(link), shell: shell),
        Uri.parse(link),
      );
    }
    expect(
      ToyFrameNavigation.targetFromMessage(
        request('https://example.org/', source: 'https://www.bebox.net'),
        shell: shell,
      ),
      Uri.parse('https://example.org/'),
    );
  });

  test('rejects non-Toy shell and spoofed or insecure frame origins', () {
    for (final page in [
      null,
      Uri.parse('https://www.bilibili.com/video/BV1xx411c7mD'),
      Uri.parse('https://www.bilibili.com.evil.test/toy/toys/bili.html'),
    ]) {
      expect(
        ToyFrameNavigation.targetFromMessage(
          request('https://example.org/'),
          shell: page,
        ),
        isNull,
      );
    }
    for (final source in [
      'https://evil.test',
      'https://www.bilibilitoy.com.evil.test',
      'https://www.bilibilitoy.com:8443',
      'http://www.bilibilitoy.com',
      'https://user@www.bilibilitoy.com',
    ]) {
      expect(
        ToyFrameNavigation.targetFromMessage(
          request('https://example.org/', source: source),
          shell: shell,
        ),
        isNull,
      );
    }
  });

  test('rejects malformed messages and unsafe target schemes', () {
    for (final target in [
      'javascript:alert(1)',
      'file:///tmp/example',
      'data:text/html,hello',
      'intent://foo',
      'https://user:pass@example.org/',
      'https://',
      '/relative.html',
    ]) {
      expect(
        ToyFrameNavigation.targetFromMessage(request(target), shell: shell),
        isNull,
      );
    }
    for (final message in [
      'finishButtonClicked',
      'bilifoxToyNavigate:invalid',
      'bilifoxToyNavigate:{}',
      request('https://example.org/' + List.filled(8192, 'x').join()),
    ]) {
      expect(
        ToyFrameNavigation.targetFromMessage(message, shell: shell),
        isNull,
      );
    }
  });
}
