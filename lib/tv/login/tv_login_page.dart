import 'dart:async';

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/login/controller.dart';
import 'package:PiliPlus/pages/login/view.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';

/// Login by scanning a QR code with the bilibili app on a phone.
///
/// Upstream's page opens on the phone-number tab, and its QR tab is laid out
/// for a phone. This one shows the code at once, large enough to scan from
/// the sofa, and gets a new one when it expires. The login itself is
/// upstream's.
class TvLoginPage extends StatefulWidget {
  const TvLoginPage({super.key});

  @override
  State<TvLoginPage> createState() => _TvLoginPageState();
}

class _TvLoginPageState extends State<TvLoginPage> {
  /// Upstream's controller only asks for the result while this tab is open.
  static const _qrTab = 2;

  /// About half an hour: a page left open does not ask forever.
  static const _maxRenewals = 10;
  static const _retryAfter = Duration(seconds: 8);

  /// Its own: the other login page makes one too, and outlives this page.
  final _controller = Get.put(LoginPageController(), tag: 'tv');
  late final StreamSubscription<int> _expiry;
  Timer? _retryTimer;
  int _renewals = 0;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _expiry = _controller.qrCodeLeftTime.listen((left) {
      if (left <= 0 && _renewals < _maxRenewals) {
        _renewals++;
        _refresh();
      }
    });
    _controller.tabController.index = _qrTab;
    _watchFirstCode();
  }

  @override
  void dispose() {
    _expiry.cancel();
    _retryTimer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final before = _controller.codeInfo.value;
    if (mounted) setState(() => _failed = false);
    try {
      await _controller.refreshQRCode();
    } catch (_) {}
    if (!mounted || !identical(before, _controller.codeInfo.value)) return;
    setState(() => _failed = true);
  }

  /// Upstream shows nothing when no code could be fetched.
  void _watchFirstCode() {
    _retryTimer?.cancel();
    if (!mounted) return;
    setState(() => _failed = false);
    _retryTimer = Timer(_retryAfter, () {
      if (mounted && _controller.codeInfo.value is! Success) {
        setState(() => _failed = true);
      }
    });
  }

  void _refreshByHand() {
    _renewals = 0;
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return Scaffold(
      body: Center(
        child: Row(
          mainAxisAlignment: .center,
          children: [
            _buildCode(colorScheme),
            const SizedBox(width: 56),
            SizedBox(width: 380, child: _buildGuide(colorScheme)),
          ],
        ),
      ),
    );
  }

  Widget _buildCode(ColorScheme colorScheme) => Container(
    width: 320,
    height: 320,
    padding: const .all(18),
    decoration: BoxDecoration(
      // Always black on white: phones read nothing else reliably.
      color: Colors.white,
      borderRadius: .circular(20),
    ),
    child: Obx(() {
      final left = _controller.qrCodeLeftTime.value;
      final code = switch (_controller.codeInfo.value) {
        Success(:final response) => response.url,
        _ => null,
      };
      if (code == null || (_failed && left <= 0)) {
        return Center(
          child: _failed
              ? const Text(
                  '二维码获取失败\n请检查网络后刷新',
                  textAlign: .center,
                  style: TextStyle(color: Colors.black87, fontSize: 18),
                )
              : const CircularProgressIndicator(),
        );
      }
      return Opacity(
        opacity: left > 0 ? 1 : 0.12,
        child: PrettyQrView.data(
          data: code,
          decoration: const PrettyQrDecoration(
            shape: PrettyQrSquaresSymbol(color: Colors.black),
          ),
        ),
      );
    }),
  );

  Widget _buildGuide(ColorScheme colorScheme) => Column(
    mainAxisSize: .min,
    crossAxisAlignment: .start,
    children: [
      const Text('扫码登录', style: TextStyle(fontSize: 32, fontWeight: .w600)),
      const SizedBox(height: 18),
      for (final (index, step) in const [
        '打开手机上的哔哩哔哩官方 App',
        '点「我的」右上角的扫一扫',
        '扫描左侧二维码，在手机上确认登录',
      ].indexed)
        Padding(
          padding: const .only(bottom: 10),
          child: Text(
            '${index + 1}.  $step',
            style: const TextStyle(fontSize: 18),
          ),
        ),
      const SizedBox(height: 10),
      Obx(() {
        final left = _controller.qrCodeLeftTime.value;
        final status = _controller.statusQRCode.value;
        return Text(
          [
            if (status.isNotEmpty) status,
            if (left > 0) '$left 秒后自动换新',
          ].join('  ·  '),
          style: TextStyle(fontSize: 16, color: colorScheme.primary),
        );
      }),
      const SizedBox(height: 22),
      Row(
        spacing: 14,
        children: [
          FilledButton.icon(
            autofocus: true,
            onPressed: _refreshByHand,
            icon: const Icon(Icons.refresh),
            label: const Text('刷新二维码'),
          ),
          OutlinedButton(
            onPressed: () => Get.off(() => const LoginPage()),
            child: const Text('其他登录方式'),
          ),
        ],
      ),
    ],
  );
}
