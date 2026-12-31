import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/search.dart';
import 'package:PiliPlus/models/common/search/search_type.dart';
import 'package:PiliPlus/models/search/result.dart';
import 'package:PiliPlus/models_new/video/video_detail/dimension.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:flutter/foundation.dart' show debugPrint;

/// Finds out which bilibili video a phone cast.
///
/// A cast only carries the address of a stream and a title. With the stream
/// alone there is no bullet chat, no quality to choose and no history. But
/// its address names the `cid` of the video, and a search for the title finds
/// the video with that `cid`. Then the TV can open it as its own.
abstract final class CastResolver {
  static final _path = RegExp(r'/upgcxcode/\d+/\d+/(\d+)/');
  static final _file = RegExp(
    r'/(\d{5,})(?:[-_][a-zA-Z0-9]+)*-\d+-\d+\.(?:mp4|m4s|flv)$',
  );

  /// How many results of a search are looked into, one request each.
  static const _maxCandidates = 6;

  static const _hosts = [
    'bilivideo.com',
    'bilivideo.cn',
    'hdslb.com',
    'szbdyd.com',
  ];

  /// A server of bilibili, or one of its names at a shared provider.
  static bool isBilibili(Uri uri) {
    final host = uri.host.toLowerCase();
    return _hosts.any(
          (domain) => host == domain || host.endsWith('.$domain'),
        ) ||
        (host.startsWith('upos-') && host.endsWith('.akamaized.net'));
  }

  /// Null for anything that is not from bilibili: what else is watched at
  /// home is not searched for there.
  static int? cidOf(Uri uri) {
    // Some of its servers have no name; only their paths look like this.
    final match =
        _path.firstMatch(uri.path) ??
        (isBilibili(uri) ? _file.firstMatch(uri.path) : null);
    return match == null ? null : int.tryParse(match[1]!);
  }

  /// Opens the page of the video; false if it was not found.
  static Future<bool> open(
    Uri uri,
    String? title, {
    required bool Function() replace,
    required bool Function() isStillWanted,
  }) async {
    final cid = cidOf(uri);
    if (cid == null || title == null || title.isEmpty) return false;
    try {
      return await _openVideo(cid, title, replace, isStillWanted) ||
          await _openBangumi(cid, title, replace, isStillWanted);
    } catch (e) {
      debugPrint('Cast video not found: $e');
      return false;
    }
  }

  static Future<bool> _openVideo(
    int cid,
    String title,
    bool Function() replace,
    bool Function() isStillWanted,
  ) async {
    final result = await SearchHttp.searchByType<SearchVideoData>(
      searchType: SearchType.video,
      keyword: title,
      page: 1,
      onSuccess: (_) {},
    );
    if (result is! Success<SearchVideoData>) return false;
    final videos = [...?result.response.list]
      // The same title first.
      ..sort((a, b) {
        int rank(SearchVideoItemModel video) => video.title == title ? 0 : 1;
        return rank(a).compareTo(rank(b));
      });
    for (final video in videos.take(_maxCandidates)) {
      final bvid = video.bvid;
      // A paid course has a page of its own kind, which a cast can't open.
      if (bvid == null || bvid.isEmpty || video.isPugv == true) continue;
      if (!isStillWanted()) return true;
      final part = await _findPart(bvid, cid);
      if (part == null) continue;
      if (!isStillWanted()) return true;
      PageUtils.toVideoPage(
        aid: video.aid,
        bvid: bvid,
        cid: cid,
        cover: video.cover,
        title: video.title,
        dimension: part['dimension'] == null
            ? null
            : Dimension.fromJson(part['dimension']),
        off: replace(),
      );
      return true;
    }
    return false;
  }

  /// The part of the video that has this [cid]; most videos have only one.
  static Future<Map<String, dynamic>?> _findPart(String bvid, int cid) async {
    final result = await Request().get(
      Api.ab2c,
      queryParameters: {'bvid': bvid},
    );
    if (result.data case {'code': 0, 'data': final List parts}) {
      for (final part in parts) {
        if (part case {'cid': final int partCid} when partCid == cid) {
          return part.cast<String, dynamic>();
        }
      }
    }
    return null;
  }

  static Future<bool> _openBangumi(
    int cid,
    String title,
    bool Function() replace,
    bool Function() isStillWanted,
  ) async {
    for (final type in [SearchType.media_bangumi, SearchType.media_ft]) {
      final result = await SearchHttp.searchByType<SearchPgcData>(
        searchType: type,
        keyword: title,
        page: 1,
        onSuccess: (_) {},
      );
      if (result is! Success<SearchPgcData>) continue;
      for (final season in [...?result.response.list].take(3)) {
        if (!isStillWanted()) return true;
        final info = await SearchHttp.pgcInfo(seasonId: season.seasonId);
        if (info is! Success) continue;
        final seasonInfo = info.data;
        final episodes = [
          ...?seasonInfo.episodes,
          for (final section in seasonInfo.sections ?? const [])
            ...?section.episodes,
        ];
        for (final episode in episodes) {
          if (episode.cid != cid ||
              episode.epId == null ||
              episode.bvid == null) {
            continue;
          }
          if (!isStillWanted()) return true;
          final (_, sectionIndex) = seasonInfo.findEpisode(episode.epId);
          // What PageUtils.viewPgc does once it has the season.
          PageUtils.toVideoPage(
            videoType: .pgc,
            bvid: episode.bvid!,
            cid: cid,
            seasonId: seasonInfo.seasonId,
            epId: episode.epId,
            cover: episode.cover,
            title: episode.title,
            dimension: episode.dimension,
            extraArguments: {
              'pgcItem': seasonInfo,
              'sectionIndex': ?sectionIndex,
            },
            off: replace(),
          );
          return true;
        }
      }
    }
    return false;
  }
}
