import 'package:PiliPlus/tv/cast/tv_cast_service.dart';
import 'package:get/get.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// The settings only the TV version has, and what the keys do.
class TvSettingPage extends StatefulWidget {
  const TvSettingPage({super.key});

  /// The entry in upstream's list of settings.
  static Widget tile(TextStyle? style) => ListTile(
    onTap: () => Get.to<void>(() => const TvSettingPage()),
    leading: const Icon(Icons.tv_outlined),
    title: Text('电视与遥控器', style: style),
    subtitle: const Text('接收手机投屏、按键说明'),
  );

  @override
  State<TvSettingPage> createState() => _TvSettingPageState();
}

class _TvSettingPageState extends State<TvSettingPage> {
  static const _keys = [
    (
      '任意页面',
      [
        ('方向键', '移动选中框'),
        ('确定', '打开'),
        ('长按确定', '打开菜单（稍后再看、不感兴趣、保存封面等）'),
        ('返回', '回到上一页'),
      ],
    ),
    (
      '全屏播放',
      [
        ('确定', '播放或暂停；出现「跳过片段」时为跳过'),
        ('长按确定', '倍速播放，松开恢复'),
        ('左 / 右', '快退、快进，按住可连续跳转'),
        ('上 / 下', '打开面板：选集、弹幕、画质、倍速、字幕、点赞、相关视频'),
        ('返回', '关闭面板；再按离开视频'),
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('电视与遥控器')),
      body: ListView(
        padding: const .symmetric(horizontal: 32, vertical: 8),
        children: [
          SwitchListTile(
            autofocus: true,
            title: const Text('接收手机投屏'),
            subtitle: Text(
              '在手机 PiliPlus 的视频页点「投屏」，选择「${TvCastService.name}」。'
              '手机和电视要在同一个网络，电视要打开着本应用。',
            ),
            value: TvCastService.isEnabled,
            onChanged: (enabled) async {
              if (!await TvCastService.instance.setEnabled(enabled)) {
                SmartDialog.showToast('投屏接收没能启动，请检查网络后重开');
              }
              if (mounted) setState(() {});
            },
          ),
          for (final (title, keys) in _keys) ...[
            Padding(
              padding: const .fromLTRB(16, 20, 16, 6),
              child: Text(
                title,
                style: theme.textTheme.titleMedium!.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
            for (final (key, action) in keys)
              Padding(
                padding: const .symmetric(horizontal: 16, vertical: 5),
                child: Row(
                  children: [
                    SizedBox(width: 120, child: Text(key)),
                    Expanded(
                      child: Text(
                        action,
                        style: TextStyle(color: theme.colorScheme.outline),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
