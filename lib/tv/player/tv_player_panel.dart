import 'dart:math' as math;

import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/model_hot_video_item.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/models_new/pgc/pgc_info_model/episode.dart' as pgc;
import 'package:PiliPlus/models_new/video/video_detail/episode.dart';
import 'package:PiliPlus/models_new/video/video_detail/page.dart';
import 'package:PiliPlus/pages/common/common_intro_controller.dart';
import 'package:PiliPlus/pages/video/introduction/pgc/controller.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:PiliPlus/pages/video/related/controller.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/tv/player/tv_choice_dialog.dart';
import 'package:PiliPlus/tv/player/tv_player_focus.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:collection/collection.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

const _sidePadding = 48.0;
const _shadow = [Shadow(blurRadius: 6, color: Colors.black87)];

/// Title, position and state of the video, shown for a moment.
class TvPlayerHud extends StatelessWidget {
  const TvPlayerHud({
    super.key,
    required this.page,
    required this.visible,
    this.seekTarget,
  });

  final TvPlayerFocusState page;
  final bool visible;
  final int? seekTarget;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: const Duration(milliseconds: 150),
      child: _Shade(
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          children: [
            Padding(
              padding: const .symmetric(horizontal: _sidePadding),
              child: _Title(page: page),
            ),
            const SizedBox(height: 6),
            if (page.widget.liveController == null)
              Padding(
                padding: const .symmetric(horizontal: _sidePadding),
                child: TvProgress(player: page.player, target: seekTarget),
              ),
            const SizedBox(height: 28),
          ],
        ),
      ),
    ),
  );
}

/// Everything the remote can do with the video, opened with Up or Down.
class TvPlayerPanel extends StatelessWidget {
  const TvPlayerPanel({super.key, required this.page, this.atShelf = false});

  final TvPlayerFocusState page;

  /// Starts at the videos to watch next, not at the buttons.
  final bool atShelf;

  @override
  Widget build(BuildContext context) {
    final intro = page.widget.introController;
    final hasRelated =
        intro != null &&
        intro.videoDetailCtr.isUgc &&
        page.player.showRelatedVideo;
    return FocusScope(
      autofocus: true,
      child: Material(
        type: .transparency,
        child: _Shade(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.heightOf(context) * 0.68,
            ),
            child: SingleChildScrollView(
              padding: const .only(top: 16, bottom: 24),
              child: Column(
                crossAxisAlignment: .stretch,
                children: [
                  Padding(
                    padding: const .symmetric(horizontal: _sidePadding),
                    child: _Title(page: page),
                  ),
                  if (intro != null)
                    Padding(
                      padding: const .symmetric(horizontal: _sidePadding - 8),
                      child: _SeekBar(page: page),
                    ),
                  const SizedBox(height: 6),
                  _Buttons(page: page, autofocus: !atShelf || !hasRelated),
                  if (intro != null) ...[
                    _EpisodeShelf(page: page, intro: intro),
                    if (hasRelated)
                      _RelatedShelf(page: page, autofocus: atShelf),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Darkens the lower part of the picture, so white text is readable on it.
class _Shade extends StatelessWidget {
  const _Shade({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: .bottomCenter,
    child: DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: .topCenter,
          end: .bottomCenter,
          colors: [Colors.transparent, Color(0xB3000000), Color(0xE6000000)],
          stops: [0, 0.35, 1],
        ),
      ),
      child: Padding(
        padding: const .only(top: 40),
        child: SizedBox(width: .infinity, child: child),
      ),
    ),
  );
}

class _Title extends StatelessWidget {
  const _Title({required this.page});

  final TvPlayerFocusState page;

  @override
  Widget build(BuildContext context) => Obx(() {
    final (String? title, String? subtitle) = _text();
    return Row(
      crossAxisAlignment: .end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: .start,
            mainAxisSize: .min,
            children: [
              Text(
                title ?? '',
                maxLines: 1,
                overflow: .ellipsis,
                style: const TextStyle(
                  fontSize: 20,
                  color: Colors.white,
                  fontWeight: .w600,
                  shadows: _shadow,
                ),
              ),
              if (subtitle != null && subtitle.isNotEmpty)
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: .ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    color: Colors.white70,
                    shadows: _shadow,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  });

  (String?, String?) _text() {
    if (page.widget.liveController case final live?) {
      final room = live.roomInfoH5.value;
      return (room?.roomInfo?.title, room?.anchorInfo?.baseInfo?.uname);
    }
    final intro = page.widget.introController;
    if (intro == null) return (null, null);
    final detail = intro.videoDetail.value;
    final cid = intro.cid.value;
    if (intro is PgcIntroController) {
      final episode = intro.episodes.firstWhereOrNull((e) => e.cid == cid);
      return (intro.pgcItem.title, episode?.showTitle ?? episode?.title);
    }
    final pages = detail.pages;
    final part = pages != null && pages.length > 1
        ? pages.firstWhereOrNull((part) => part.cid == cid)
        : null;
    return (
      detail.title ?? intro.videoDetailCtr.args['title'],
      [
        ?detail.owner?.name,
        if (part != null) 'P${part.page} ${part.part}',
      ].join('  ·  '),
    );
  }
}

/// Position bar; [target] is where a seek in progress would go.
class TvProgress extends StatelessWidget {
  const TvProgress({
    super.key,
    required this.player,
    this.target,
    this.focused = false,
  });

  final PlPlayerController player;
  final int? target;
  final bool focused;

  @override
  Widget build(BuildContext context) => Obx(() {
    final duration = math.max(1, player.duration.value);
    final position = target ?? player.position.value;
    final color = ColorScheme.of(context).primary;
    final height = focused || target != null ? 8.0 : 5.0;
    return Row(
      spacing: 14,
      children: [
        Text(
          DurationUtils.formatDuration(position),
          style: TextStyle(
            fontSize: target == null ? 15 : 20,
            fontWeight: target == null ? .w400 : .w700,
            color: Colors.white,
            shadows: _shadow,
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: .circular(4),
            child: Stack(
              children: [
                LinearProgressIndicator(
                  value: (player.buffered.value / duration).clamp(0.0, 1.0),
                  minHeight: height,
                  color: Colors.white38,
                  backgroundColor: Colors.white24,
                ),
                LinearProgressIndicator(
                  value: (position / duration).clamp(0.0, 1.0),
                  minHeight: height,
                  color: color,
                  backgroundColor: Colors.transparent,
                ),
              ],
            ),
          ),
        ),
        Text(
          DurationUtils.formatDuration(player.duration.value),
          style: const TextStyle(
            fontSize: 15,
            color: Colors.white,
            shadows: _shadow,
          ),
        ),
      ],
    );
  });
}

/// The position bar of the panel: Left and Right seek while it is selected.
class _SeekBar extends StatefulWidget {
  const _SeekBar({required this.page});

  final TvPlayerFocusState page;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => Actions(
    actions: {
      ActivateIntent: CallbackAction<ActivateIntent>(
        onInvoke: (_) {
          widget.page.confirmSeek();
          return null;
        },
      ),
    },
    child: Focus(
      onFocusChange: (focused) => setState(() => _focused = focused),
      onKeyEvent: (_, event) {
        final key = event.logicalKey;
        if (key != LogicalKeyboardKey.arrowLeft &&
            key != LogicalKeyboardKey.arrowRight) {
          return .ignored;
        }
        if (event is! KeyUpEvent) {
          widget.page.seekFromPanel(
            key == LogicalKeyboardKey.arrowRight ? 1 : -1,
            held: event is KeyRepeatEvent,
          );
        }
        return .handled;
      },
      child: Padding(
        padding: const .symmetric(horizontal: 8, vertical: 6),
        child: TvProgress(
          player: widget.page.player,
          target: widget.page.seekTarget,
          focused: _focused,
        ),
      ),
    ),
  );
}

class _Buttons extends StatelessWidget {
  const _Buttons({required this.page, required this.autofocus});

  final TvPlayerFocusState page;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final player = page.player;
    final intro = page.widget.introController;
    final live = page.widget.liveController;
    return SingleChildScrollView(
      scrollDirection: .horizontal,
      padding: const .symmetric(horizontal: _sidePadding - 8, vertical: 4),
      child: Row(
        children: [
          StreamBuilder<bool>(
            stream: player.videoPlayerController?.stream.playing,
            builder: (context, _) {
              final isPlaying = VideoStateSource(player).isPlaying;
              return _PanelButton(
                autofocus: autofocus,
                icon: isPlaying
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
                label: isPlaying ? '暂停' : '播放',
                onTap: page.togglePlay,
              );
            },
          ),
          if (intro != null) ...[
            Obx(() {
              intro.videoDetail.value;
              return intro.hasEpisodes
                  ? Row(
                      children: [
                        _PanelButton(
                          icon: Icons.skip_previous_rounded,
                          label: '上一个',
                          onTap: page.playPrevious,
                        ),
                        _PanelButton(
                          icon: Icons.skip_next_rounded,
                          label: '下一个',
                          onTap: page.playNext,
                        ),
                      ],
                    )
                  : const SizedBox.shrink();
            }),
          ] else if (live != null)
            _PanelButton(
              icon: Icons.refresh_rounded,
              label: '刷新',
              onTap: () {
                page.closePanel();
                live.queryLiveUrl();
              },
            ),
          Obx(() {
            final isOn = player.enableShowDanmakuAdaptive.value;
            return _PanelButton(
              icon: isOn ? Icons.subtitles_rounded : Icons.subtitles_off,
              label: isOn ? '弹幕：开' : '弹幕：关',
              selected: isOn,
              onTap: player.toggleDanmaku,
            );
          }),
          if (intro != null)
            ..._videoButtons(context, intro)
          else if (live != null)
            Obx(
              () => _PanelButton(
                icon: Icons.high_quality_outlined,
                label: live.currentQn.value?.desc ?? '清晰度',
                onTap: () => _chooseLiveQuality(context),
              ),
            ),
          _PanelButton(
            icon: Icons.notes_rounded,
            label: live != null ? '直播间' : '简介评论',
            onTap: page.showPage,
          ),
          if (intro?.videoDetailCtr.onShowSettingSheet case final settings?)
            _PanelButton(
              icon: Icons.settings_outlined,
              label: '更多设置',
              onTap: settings,
            ),
        ],
      ),
    );
  }

  List<Widget> _videoButtons(
    BuildContext context,
    CommonIntroController intro,
  ) {
    final player = page.player;
    final video = intro.videoDetailCtr;
    return [
      if (!video.isFileSource)
        Obx(
          () => _PanelButton(
            icon: Icons.high_quality_outlined,
            label: video.currentVideoQa.value?.desc ?? '画质',
            onTap: () => _chooseQuality(context, intro),
          ),
        ),
      _Speed(player: player),
      Obx(
        () => video.subtitles.isEmpty
            ? const SizedBox.shrink()
            : _PanelButton(
                icon: video.vttSubtitlesIndex.value > 0
                    ? Icons.closed_caption
                    : Icons.closed_caption_off_outlined,
                label: '字幕',
                selected: video.vttSubtitlesIndex.value > 0,
                onTap: () => _chooseSubtitle(context, intro),
              ),
      ),
      _PlayMode(player: player),
      if (!video.isFileSource) ...[
        Obx(
          () => _PanelButton(
            icon: intro.hasLike.value
                ? Icons.thumb_up
                : Icons.thumb_up_outlined,
            label: '点赞',
            selected: intro.hasLike.value,
            onTap: intro.actionLikeVideo,
          ),
        ),
        Obx(
          () => _PanelButton(
            icon: Icons.monetization_on_outlined,
            label: '投币',
            selected: intro.hasCoin,
            onTap: intro.actionCoinVideo,
          ),
        ),
        Obx(
          () => _PanelButton(
            icon: intro.hasFav.value ? Icons.star : Icons.star_outline,
            label: '收藏',
            selected: intro.hasFav.value,
            onTap: () => intro.showFavBottomSheet(context),
          ),
        ),
        Obx(
          () => _PanelButton(
            icon: intro.hasLater.value
                ? Icons.watch_later
                : Icons.watch_later_outlined,
            label: '稍后再看',
            selected: intro.hasLater.value,
            onTap: intro.viewLater,
          ),
        ),
        Obx(() {
          final owner = intro.videoDetail.value.owner;
          return owner?.mid == null
              ? const SizedBox.shrink()
              : _PanelButton(
                  icon: Icons.account_circle_outlined,
                  label: 'UP主',
                  onTap: () => Get.toNamed('/member?mid=${owner!.mid}'),
                );
        }),
      ],
    ];
  }

  Future<void> _chooseQuality(
    BuildContext context,
    CommonIntroController intro,
  ) async {
    final video = intro.videoDetailCtr;
    final current = video.currentVideoQa.value;
    final dash = video.data.dash;
    final formats = video.data.supportFormats;
    if (current == null || dash?.video == null || formats == null) {
      SmartDialog.showToast('当前视频不支持选择画质');
      return;
    }
    final available = dash!.video!.availableVideoQualities;
    final code = await TvChoiceDialog.show<int>(
      context,
      title: '画质',
      selected: current.code,
      choices: [
        for (final format in formats)
          if (format.quality case final quality?)
            TvChoice(
              quality,
              format.newDesc ?? '$quality',
              // Upstream greys these out as well: they need a membership.
              enabled: available.contains(quality),
            ),
      ],
    );
    if (code == null || code == current.code || !page.mounted) return;
    final quality = VideoQuality.fromCode(code);
    video
      ..plPlayerController.cacheVideoQa = quality.code
      ..currentVideoQa.value = quality
      ..updatePlayer();
    SmartDialog.showToast('画质已变为：${quality.desc}');
    if (!page.player.tempPlayerConf) {
      // A TV on a cable or on Wi-Fi is the same: no mobile data to save.
      await GStorage.setting.putAll({
        SettingBoxKey.defaultVideoQa: code,
        SettingBoxKey.defaultVideoQaCellular: code,
      });
    }
  }

  Future<void> _chooseLiveQuality(BuildContext context) async {
    final live = page.widget.liveController!;
    final quality = await TvChoiceDialog.show<LiveQuality>(
      context,
      title: '画质',
      selected: live.currentQn.value,
      choices: [
        for (final quality in live.acceptQnList)
          TvChoice(quality, quality.desc),
      ],
    );
    if (quality != null && page.mounted) live.changeQn(quality);
  }

  Future<void> _chooseSubtitle(
    BuildContext context,
    CommonIntroController intro,
  ) async {
    final video = intro.videoDetailCtr;
    final index = await TvChoiceDialog.show<int>(
      context,
      title: '字幕',
      selected: math.max(0, video.vttSubtitlesIndex.value),
      choices: [
        const TvChoice(0, '关闭'),
        for (final (index, subtitle) in video.subtitles.indexed)
          TvChoice(index + 1, subtitle.lanDoc ?? subtitle.lan),
      ],
    );
    if (index != null && page.mounted) await video.setSubtitle(index);
  }
}

class _Speed extends StatefulWidget {
  const _Speed({required this.player});

  final PlPlayerController player;

  @override
  State<_Speed> createState() => _SpeedState();
}

class _SpeedState extends State<_Speed> {
  @override
  Widget build(BuildContext context) => _PanelButton(
    icon: Icons.speed_rounded,
    label: '${widget.player.playbackSpeed}x',
    onTap: () async {
      final speed = await TvChoiceDialog.show<double>(
        context,
        title: '倍速',
        selected: widget.player.playbackSpeed,
        choices: [
          for (final speed in widget.player.speedList)
            TvChoice(speed, '${speed}x'),
        ],
      );
      if (speed == null || !mounted) return;
      await widget.player.setPlaybackSpeed(speed);
      if (mounted) setState(() {});
    },
  );
}

class _PlayMode extends StatefulWidget {
  const _PlayMode({required this.player});

  final PlPlayerController player;

  @override
  State<_PlayMode> createState() => _PlayModeState();
}

class _PlayModeState extends State<_PlayMode> {
  @override
  Widget build(BuildContext context) => _PanelButton(
    icon: Icons.repeat_rounded,
    label: widget.player.playRepeat.label,
    onTap: () async {
      final mode = await TvChoiceDialog.show<PlayRepeat>(
        context,
        title: '播放顺序',
        selected: widget.player.playRepeat,
        choices: [
          for (final mode in PlayRepeat.values) TvChoice(mode, mode.label),
        ],
      );
      if (mode == null || !mounted) return;
      widget.player.setPlayRepeat(mode);
      if (mounted) setState(() {});
    },
  );
}

class _PanelButton extends StatelessWidget {
  const _PanelButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.autofocus = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final color = selected ? ColorScheme.of(context).primary : Colors.white;
    return InkWell(
      autofocus: autofocus,
      borderRadius: .circular(12),
      onTap: onTap,
      child: SizedBox(
        width: 84,
        height: 62,
        child: Column(
          mainAxisAlignment: .center,
          spacing: 4,
          children: [
            Icon(icon, size: 28, color: color),
            Text(
              label,
              maxLines: 1,
              overflow: .ellipsis,
              style: TextStyle(fontSize: 13, color: color),
            ),
          ],
        ),
      ),
    );
  }
}

class _EpisodeShelf extends StatelessWidget {
  const _EpisodeShelf({required this.page, required this.intro});

  final TvPlayerFocusState page;
  final CommonIntroController intro;

  List<BaseEpisodeItem> _episodes() {
    final detail = intro.videoDetail.value;
    if (intro case final PgcIntroController bangumi) return bangumi.episodes;
    if (intro is! UgcIntroController) return const [];
    if (detail.pages case final pages? when pages.length > 1) return pages;
    if (intro.videoDetailCtr.isPlayAll) return intro.videoDetailCtr.mediaList;
    return [
      for (final section in detail.ugcSeason?.sections ?? const [])
        ...?section.episodes,
    ];
  }

  @override
  Widget build(BuildContext context) => Obx(() {
    final cid = intro.cid.value;
    final episodes = _episodes();
    if (episodes.length < 2) return const SizedBox.shrink();
    return _Shelf(
      title: '选集（${episodes.length}）',
      height: 60,
      itemWidth: 220,
      itemCount: episodes.length,
      initialIndex: math.max(0, episodes.indexWhere((e) => e.cid == cid)),
      itemBuilder: (context, index) {
        final episode = episodes[index];
        final isCurrent = episode.cid == cid;
        final title = switch (episode) {
          Part() => 'P${episode.page}  ${episode.part ?? ''}',
          pgc.EpisodeItem() => episode.showTitle ?? episode.title,
          _ => episode.title,
        };
        return Material(
          color: isCurrent
              ? ColorScheme.of(context).primaryContainer
              : Colors.white12,
          borderRadius: .circular(10),
          child: InkWell(
            borderRadius: .circular(10),
            onTap: () {
              page.closePanel();
              if (!isCurrent) intro.onChangeEpisode(episode);
            },
            child: Padding(
              padding: const .symmetric(horizontal: 12),
              child: Align(
                alignment: .centerLeft,
                child: Text(
                  title ?? '${index + 1}',
                  maxLines: 2,
                  overflow: .ellipsis,
                  style: const TextStyle(fontSize: 14, color: Colors.white),
                ),
              ),
            ),
          ),
        );
      },
    );
  });
}

class _RelatedShelf extends StatelessWidget {
  const _RelatedShelf({required this.page, required this.autofocus});

  final TvPlayerFocusState page;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final related = Get.putOrFind(
      RelatedController.new,
      tag: page.widget.introController!.heroTag,
    );
    return Obx(() {
      final videos = switch (related.loadingState.value) {
        Success(:final response) => response ?? const <HotVideoItemModel>[],
        _ => const <HotVideoItemModel>[],
      };
      if (videos.isEmpty) return const SizedBox.shrink();
      return _Shelf(
        title: '相关视频',
        height: 152,
        itemWidth: 180,
        itemCount: videos.length,
        autofocus: autofocus,
        itemBuilder: (context, index) => _VideoCard(
          video: videos[index],
          autofocus: autofocus && index == 0,
          onTap: () => _play(videos[index]),
        ),
      );
    });
  }

  void _play(HotVideoItemModel video) {
    final cid = video.cid;
    if (cid == null) return;
    page.closePanel();
    PageUtils.toVideoPage(
      aid: video.aid,
      bvid: video.bvid,
      cid: cid,
      cover: video.cover,
      title: video.title,
      dimension: video.dimension,
    );
  }
}

class _VideoCard extends StatelessWidget {
  const _VideoCard({
    required this.video,
    required this.onTap,
    required this.autofocus,
  });

  final HotVideoItemModel video;
  final VoidCallback onTap;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => InkWell(
    autofocus: autofocus,
    borderRadius: .circular(12),
    onTap: onTap,
    child: Column(
      crossAxisAlignment: .start,
      children: [
        Stack(
          children: [
            NetworkImgLayer(src: video.cover, width: 180, height: 101),
            Positioned(
              right: 6,
              bottom: 6,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: .circular(4),
                ),
                child: Padding(
                  padding: const .symmetric(horizontal: 4, vertical: 1),
                  child: Text(
                    DurationUtils.formatDuration(video.duration),
                    style: const TextStyle(fontSize: 11, color: Colors.white),
                  ),
                ),
              ),
            ),
          ],
        ),
        Padding(
          padding: const .fromLTRB(6, 5, 6, 0),
          child: Text(
            video.title,
            maxLines: 2,
            overflow: .ellipsis,
            style: const TextStyle(
              fontSize: 13,
              height: 1.3,
              color: Colors.white,
            ),
          ),
        ),
      ],
    ),
  );
}

/// A titled row to go through with Left and Right.
class _Shelf extends StatefulWidget {
  const _Shelf({
    required this.title,
    required this.height,
    required this.itemWidth,
    required this.itemCount,
    required this.itemBuilder,
    this.initialIndex = 0,
    this.autofocus = false,
  });

  final String title;
  final double height;
  final double itemWidth;
  final int itemCount;
  final int initialIndex;
  final bool autofocus;
  final IndexedWidgetBuilder itemBuilder;

  @override
  State<_Shelf> createState() => _ShelfState();
}

class _ShelfState extends State<_Shelf> {
  static const _gap = 14.0;

  late final _scroll = ScrollController(
    initialScrollOffset: widget.initialIndex * (widget.itemWidth + _gap),
  );

  @override
  void initState() {
    super.initState();
    if (widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Scrollable.maybeOf(context)?.position.ensureVisible(
          context.findRenderObject()!,
          alignment: 1,
        );
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .start,
    children: [
      Padding(
        padding: const .fromLTRB(_sidePadding, 12, _sidePadding, 2),
        child: Text(
          widget.title,
          style: const TextStyle(
            fontSize: 15,
            color: Colors.white,
            fontWeight: .w600,
          ),
        ),
      ),
      SizedBox(
        height: widget.height + 12,
        child: ListView.separated(
          controller: _scroll,
          scrollDirection: .horizontal,
          padding: const .symmetric(horizontal: _sidePadding, vertical: 6),
          itemCount: widget.itemCount,
          separatorBuilder: (_, _) => const SizedBox(width: _gap),
          itemBuilder: (context, index) => SizedBox(
            width: widget.itemWidth,
            child: widget.itemBuilder(context, index),
          ),
        ),
      ),
    ],
  );
}
