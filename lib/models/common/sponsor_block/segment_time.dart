/// SponsorBlock API timestamps are seconds; player positions and the skip
/// scheduler use milliseconds. Do not round to whole seconds or add an offset.
abstract final class SegmentTime {
  static int millisecondsFromSeconds(num seconds) => (seconds * 1000).round();

  static double secondsFromMilliseconds(int milliseconds) =>
      milliseconds / 1000;

  static double normalizeSeconds(num seconds) =>
      secondsFromMilliseconds(millisecondsFromSeconds(seconds));
}
