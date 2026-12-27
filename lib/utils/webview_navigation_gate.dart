/// Prevent automatic native handoffs for the page that was explicitly opened
/// in the web browser, for reloads and for same-document anchor changes.
/// A single pending handoff owns the confirmation UI until it closes.
class WebviewNavigationGate {
  bool _busy = false;

  bool get busy => _busy;

  bool shouldInspect(
    Uri target, {
    required Uri? current,
    required bool mainFrame,
  }) {
    if (!mainFrame || target.scheme == 'about') return false;
    if (current != null &&
        target.removeFragment() == current.removeFragment()) {
      return false;
    }
    return true;
  }

  bool begin() {
    if (_busy) return false;
    _busy = true;
    return true;
  }

  void end() => _busy = false;
}
