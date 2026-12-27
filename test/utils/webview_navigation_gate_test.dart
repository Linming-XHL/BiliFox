import 'package:bilifox/utils/webview_navigation_gate.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only new top-level destinations are eligible for confirmation', () {
    final gate = WebviewNavigationGate();
    final current = Uri.parse('https://example.org/');
    final video = Uri.parse('https://www.bilibili.com/video/BV1xx411c7mD');
    expect(
      gate.shouldInspect(video, current: current, mainFrame: true),
      isTrue,
    );
    expect(
      gate.shouldInspect(video, current: current, mainFrame: false),
      isFalse,
    );
    expect(
      gate.shouldInspect(current, current: current, mainFrame: true),
      isFalse,
    );
    expect(
      gate.shouldInspect(
        current.replace(fragment: 'section'),
        current: current,
        mainFrame: true,
      ),
      isFalse,
    );
    expect(
      gate.shouldInspect(
        Uri.parse('about:blank'),
        current: current,
        mainFrame: true,
      ),
      isFalse,
    );
  });

  test('a single confirmation owns navigation, then releases on exit', () {
    final gate = WebviewNavigationGate();
    expect(gate.begin(), isTrue);
    expect(gate.busy, isTrue);
    expect(gate.begin(), isFalse);
    gate.end();
    expect(gate.busy, isFalse);
    expect(gate.begin(), isTrue);
  });
}
