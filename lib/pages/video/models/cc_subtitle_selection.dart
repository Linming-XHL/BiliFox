/// Indices are one-based; zero means off, and -1 means CC has not been queried.
typedef CcSubtitleSelection = ({int primary, int? secondary});

CcSubtitleSelection toggleCcSubtitle(
  CcSubtitleSelection selection,
  int index, {
  bool replaceAutomatic = false,
}) {
  final (:primary, :secondary) = selection;
  if (index <= 0) return (primary: 0, secondary: null);
  if (primary <= 0 || replaceAutomatic) {
    return (primary: index, secondary: null);
  }
  if (index == primary) return (primary: secondary ?? 0, secondary: null);
  if (index == secondary) return (primary: primary, secondary: null);
  if (secondary == null) return (primary: primary, secondary: index);
  return selection;
}
