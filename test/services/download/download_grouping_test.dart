import 'package:bilifox/models_new/download/bili_download_entry_info.dart';
import 'package:bilifox/models_new/download/download_info.dart';
import 'package:flutter_test/flutter_test.dart';

SeasonInfo _season(int id, int index) => SeasonInfo(
  id: id,
  index: index,
  title: 'season $id',
  cover: '',
  mid: 1,
  uname: '',
);

BiliDownloadEntryInfo _entry(
  int avid,
  int cid,
  int part, {
  SeasonInfo? season,
  String? seasonId,
  bool audioOnly = false,
}) => BiliDownloadEntryInfo(
  avid: avid,
  bvid: 'BV$avid',
  isCompleted: true,
  totalBytes: 1,
  downloadedBytes: 1,
  title: 'title $cid',
  cover: 'cover $cid',
  preferedVideoQuality: 80,
  guessedTotalBytes: 1,
  totalTimeMilli: 1,
  danmakuCount: 0,
  seasonInfo: season,
  seasonId: seasonId,
  audioOnly: audioOnly,
  pageData: PageInfo(cid: cid, page: part, hasAlias: false, tid: 0),
)..pageDirPath = '/fixture/$avid';

void main() {
  test(
    'empty; standalone multi-part grouping preserves order and metadata',
    () {
      expect(groupDownloadEntries([]), isEmpty);
      final entries = [
        _entry(3, 30, 3),
        _entry(2, 20, 1),
        _entry(3, 31, 1, audioOnly: true),
        _entry(3, 32, 1),
      ];
      final groups = groupDownloadEntries(entries);
      expect(groups.map((e) => e.pageId), ['3', '2']);
      final page = groups.first.pages.single;
      expect(page.entries, [entries[0], entries[2], entries[3]]);
      expect(page.title, 'title 30');
      expect(page.dirPath, '/fixture/3');
      // First entry with the smallest sort key supplies the cover.
      expect(page.cover, 'cover 31');
      expect(page.sortKey, 1);
      expect(page.entries[1].audioOnly, isTrue);
    },
  );

  test('collection and standalone lookups retain first-match semantics', () {
    final entries = [
      _entry(10, 1, 1, season: _season(7, 12)),
      _entry(10, 2, 1, season: _season(8, 15)), // same root, another collection
      _entry(20, 3, 1, season: _season(7, 8)), // collection 7, secondary page
      _entry(30, 4, 1, season: _season(7, 9)),
      _entry(10, 5, 2), // standalone matches the first group's root
      _entry(20, 6, 1), // secondary page isn't a root: new standalone group
      _entry(20, 7, 3, season: _season(7, 99)), // equal id, different metadata
      _entry(
        40,
        8,
        1,
        seasonId: '20',
      ), // PGC season ids share the page id space
    ];
    final groups = groupDownloadEntries(entries);
    expect(groups.map((e) => e.seasonInfo?.id), [7, 8, null]);
    expect(groups.map((e) => e.pageId), ['10', '10', '20']);
    expect(groups.first.pages.map((e) => e.pageId), ['10', '20', '30']);
    expect(groups.first.pages[0].entries, [entries[0], entries[4]]);
    expect(groups.first.pages[1].entries, [entries[2], entries[6]]);
    expect(groups.first.pages[1].cover, 'cover 7');
    expect(groups.first.pages[1].sortKey, 3);
    expect(groups.first.pages[2].sortKey, 9);
    expect(groups[1].pages.single.entries, [entries[1]]);
    expect(groups.last.pages.single.entries, [entries[5], entries[7]]);
  });
}
