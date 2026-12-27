import 'package:bilifox/models_new/download/bili_download_entry_info.dart';
import 'package:bilifox/pages/common/multi_select/base.dart'
    show MultiSelectData;

class DownloadPageInfo with MultiSelectData {
  final String pageId;
  final String dirPath;
  final String title;
  String cover;
  int sortKey;
  final int? seasonType;
  final List<BiliDownloadEntryInfo> entries;

  DownloadPageInfo({
    required this.pageId,
    required this.dirPath,
    required this.title,
    required this.cover,
    required this.sortKey,
    this.seasonType,
    required this.entries,
  });
}

class DownloadSeasonInfo with MultiSelectData {
  SeasonInfo? seasonInfo;
  final String pageId;
  final List<DownloadPageInfo> pages;

  DownloadSeasonInfo({
    required this.seasonInfo,
    required this.pageId,
    required this.pages,
  });
}

/// Group downloads in their existing display order. Indexes are discarded
/// after each refresh (entries can move between refreshes).
List<DownloadSeasonInfo> groupDownloadEntries(
  Iterable<BiliDownloadEntryInfo> entries,
) {
  final groups = <DownloadSeasonInfo>[];
  final bySeason = <int, DownloadSeasonInfo>{};
  final byRootPage = <String, DownloadSeasonInfo>{};
  final extraPages = <(int, String), DownloadPageInfo>{};
  for (final entry in entries) {
    final pageId = entry.pageId;
    final info = entry.seasonInfo;
    final group = info == null ? byRootPage[pageId] : bySeason[info.id];
    if (group == null) {
      final created = DownloadSeasonInfo(
        pageId: pageId,
        seasonInfo: info,
        pages: [entry.toDownloadPageInfo(pageId, sortKey: info?.index)],
      );
      groups.add(created);
      if (info != null) bySeason[info.id] = created;
      // Standalone entries match the first group with this root page,
      // even when that group belongs to a collection.
      byRootPage[pageId] ??= created;
      continue;
    }

    // A standalone entry can only match a group's root page.
    final page = group.pageId == pageId
        ? group.pages.first
        : extraPages[(info!.id, pageId)];
    if (page == null) {
      final created = entry.toDownloadPageInfo(pageId, sortKey: info!.index);
      group.pages.add(created);
      extraPages[(info.id, pageId)] = created;
    } else {
      final key = entry.sortKey;
      if (key < page.sortKey) {
        page
          ..cover = entry.cover
          ..sortKey = key;
      }
      page.entries.add(entry);
    }
  }
  return groups;
}
