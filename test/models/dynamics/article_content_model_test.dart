import 'package:bilifox/models/dynamics/article_content_model.dart';
import 'package:flutter/foundation.dart' show Brightness;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('opus word handles plain and CSS-variable colors by theme', () {
    final word = Word.fromJson({
      'words': '测试',
      'color': 'var(--Re6, #E23D3D)',
      'dark_color': '#66CCFF',
      'style': {'font_level': 'small'},
    });
    expect(word.adaptiveColor(Brightness.light), 0xFFE23D3D);
    expect(word.adaptiveColor(Brightness.dark), 0xFF66CCFF);
    expect(word.effectiveFontSize, 13.0);
  });

  test('unknown or malformed dark color falls back to ordinary color', () {
    final word = Word.fromJson({
      'color': '#123456',
      'dark_color': 'var(--missing)',
    });
    expect(word.adaptiveColor(Brightness.dark), 0xFF123456);
    expect(Word.fromJson({'color': 'var(x, #badzz!)'}).color, isNull);
  });

  test('opus link node parses label, destination and style', () {
    final node = Node.fromJson({
      'link': {
        'show_text': '查看',
        'link': 'https://example.com/',
        'style': {'font_level': 'small'},
      },
    });
    expect(node.link!.showText, '查看');
    expect(node.link!.link, 'https://example.com/');
    expect(node.link!.effectiveFontSize, 13.0);
    expect(Node.fromJson({'link': 'unsupported'}).link, isNull);
    expect(
      Node.fromJson({
        'link': {'show_text': '文字'},
      }).link!.link,
      isNull,
    );
  });
}
