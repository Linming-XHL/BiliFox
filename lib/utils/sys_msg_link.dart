/// System notices can carry raw app links in addition to HTTPS links, or
/// use the existing #{label}{url} format. Keep punctuation out of raw links
/// and preserve wrapper query parameters when an invitation is tapped.
abstract final class SysMsgLink {
  static final pattern = RegExp(
    r'''#\{([^}]*)\}\{([^}]*)\}|(?:https?://|bilibili://|www\.)[^\s<>"'{}，。；！、（）【】]+|【(.*?)】|（(\d+)）''',
    caseSensitive: false,
  );

  // A collaboration notice supplies the actual page URL. Do not try to infer
  // or invoke an acceptance action from notice text.
  static bool isCollaborationNotice(String? title, String? content) {
    final text = '${title ?? ''}\n${content ?? ''}';
    return const ['联合投稿', '联合创作', '多人合作', '合作投稿'].any(text.contains);
  }

  static String unwrap(String input) {
    final value = input.trim();
    if (value.length >= 2 &&
        ((value.startsWith('"') && value.endsWith('"')) ||
            (value.startsWith("'") && value.endsWith("'")))) {
      return value.substring(1, value.length - 1).trim();
    }
    return value;
  }
}
