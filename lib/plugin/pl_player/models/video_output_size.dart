/// The media's display dimensions as reported by mpv's video-out-params.
/// This is not the viewport size: even a small or zoomed player keeps every
/// pixel of the selected video and lets the renderer perform its usual scaling.
({int width, int height})? naturalVideoOutputSize({
  required int? displayWidth,
  required int? displayHeight,
  required int? rotation,
}) {
  if (displayWidth == null ||
      displayHeight == null ||
      displayWidth <= 0 ||
      displayHeight <= 0) {
    return null;
  }
  final rotate = (rotation ?? 0) % 180 != 0;
  return rotate
      ? (width: displayHeight, height: displayWidth)
      : (width: displayWidth, height: displayHeight);
}
