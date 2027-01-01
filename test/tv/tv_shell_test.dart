import 'package:PiliPlus/common/widgets/dialog/export_import.dart';
import 'package:PiliPlus/common/widgets/flutter/text_field/controller.dart';
import 'package:PiliPlus/common/widgets/flutter/text_field/text_field.dart';
import 'package:PiliPlus/common/widgets/radio_widget.dart';
import 'package:PiliPlus/pages/setting/widgets/select_dialog.dart';
import 'package:PiliPlus/tv/focus/tv_focus_ring.dart';
import 'package:PiliPlus/tv/focus/tv_shell.dart';
import 'package:PiliPlus/tv/focus/tv_tap_targets.dart';
import 'package:PiliPlus/tv/focus/tv_traversal.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// The traversal policy on real widgets, laid out like the pages of the app.
Widget _app(Widget child) => MaterialApp(
  home: FocusTraversalGroup(
    policy: TvTraversalPolicy(),
    child: Stack(
      children: [
        Scaffold(body: child),
        const TvFocusRing(color: Colors.blue),
      ],
    ),
  ),
);

String? get _focused =>
    (FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<_Item>())
        ?.name;

class _Item extends StatelessWidget {
  const _Item(this.name, {this.width = 200, this.height = 100, this.auto});

  final String name;
  final double width;
  final double height;
  final bool? auto;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: InkWell(autofocus: auto ?? false, onTap: () {}, child: Text(name)),
  );
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.physicalSize = const Size(1920, 1080);
    view.devicePixelRatio = 2;
  });
  tearDown(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.reset();
  });

  testWidgets('goes down a long list, row by row, and scrolls it', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        ListView(
          children: [
            for (var row = 0; row < 20; row++)
              _Item('row $row', auto: row == 0),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(_focused, 'row 0');
    for (var row = 1; row < 20; row++) {
      await _press(tester, LogicalKeyboardKey.arrowDown);
      expect(_focused, 'row $row');
      final rect = tester.getRect(find.text('row $row'));
      expect(rect.top, inInclusiveRange(0, 540), reason: 'row $row is visible');
    }
    for (var row = 18; row >= 0; row--) {
      await _press(tester, LogicalKeyboardKey.arrowUp);
      expect(_focused, 'row $row');
    }
  });

  testWidgets('never goes to a page that is kept alive but hidden', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const Row(
          children: [
            _Item('rail', auto: true),
            Expanded(
              child: IndexedStack(
                index: 1,
                children: [
                  Center(child: _Item('hidden')),
                  Align(
                    alignment: Alignment.bottomRight,
                    child: _Item('shown'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(_focused, 'shown');
  });

  testWidgets('skips the menu button on a card, but enters a row with Right', (
    tester,
  ) async {
    Widget withButton(String name, {required double width, bool? auto}) =>
        SizedBox(
          width: width,
          height: 90,
          child: Stack(
            children: [
              _Item(name, width: width, height: 90, auto: auto),
              Positioned(
                right: 4,
                bottom: 4,
                child: _Item('$name menu', width: 30, height: 30),
              ),
            ],
          ),
        );
    await tester.pumpWidget(
      _app(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                withButton('card 1', width: 200, auto: true),
                withButton('card 2', width: 200),
              ],
            ),
            withButton('row', width: 700),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(_focused, 'card 1');
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(_focused, 'card 2');
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(_focused, 'row');
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(_focused, 'row menu');
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    expect(_focused, 'row');
  });

  testWidgets('goes up from a grid to the open tab, not to the side bar', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        Row(
          crossAxisAlignment: .start,
          children: [
            const SizedBox(
              width: 80,
              child: Align(
                alignment: .topCenter,
                child: _Item('avatar', width: 40, height: 40),
              ),
            ),
            Expanded(
              child: DefaultTabController(
                length: 3,
                initialIndex: 1,
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    const Padding(
                      padding: .only(left: 300),
                      child: TabBar(
                        isScrollable: true,
                        tabs: [
                          Tab(text: 'live'),
                          Tab(text: 'for you'),
                          Tab(text: 'hot'),
                        ],
                      ),
                    ),
                    Row(
                      children: [
                        for (var column = 0; column < 4; column++)
                          _Item('card $column', auto: column == 0),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    bool isOn(String tab) => TvTraversalPolicy.rectOf(
      FocusManager.instance.primaryFocus!,
    )!.contains(tester.getCenter(find.text(tab)));

    expect(_focused, 'card 0');
    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(isOn('for you'), isTrue);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(isOn('hot'), isTrue);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(isOn('for you'), isTrue);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    for (var i = 0; i < 4; i++) {
      await _press(tester, LogicalKeyboardKey.arrowLeft);
    }
    expect(_focused, 'avatar');
  });

  testWidgets('selects widgets made for touch only, until they are gone', (
    tester,
  ) async {
    var taps = 0;
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    await tester.pumpWidget(
      _app(
        Row(
          children: [
            const _Item('start', auto: true),
            ValueListenableBuilder(
              valueListenable: shown,
              builder: (_, isShown, _) => !isShown
                  ? const SizedBox()
                  : GestureDetector(
                      onTap: () => taps++,
                      child: const SizedBox(
                        width: 80,
                        height: 80,
                        child: Text('avatar'),
                      ),
                    ),
            ),
            const _Item('end'),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _press(tester, LogicalKeyboardKey.arrowRight);
    final node = FocusManager.instance.primaryFocus;
    expect(node, isA<TvTapNode>());
    (node! as TvTapNode).tap();
    expect(taps, 1);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(_focused, 'end');
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    expect(FocusManager.instance.primaryFocus, isA<TvTapNode>());

    shown.value = false;
    await tester.pumpAndSettle();
    TvTapNode.prune();
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus, isNot(isA<TvTapNode>()));
  });

  testWidgets('reaches the buttons in a tall comment', (tester) async {
    await tester.pumpWidget(
      _app(
        const Stack(
          children: [
            _Item('comment', width: 340, height: 200, auto: true),
            Positioned(
              left: 20,
              top: 150,
              child: _Item('like', width: 40, height: 40),
            ),
            Positioned(
              left: 80,
              top: 150,
              child: _Item('reply', width: 40, height: 40),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(_focused, 'like');
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(_focused, 'reply');
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    expect(_focused, 'like');
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    expect(_focused, 'comment');
  });

  testWidgets('stays on its tab, whatever is on the next one', (tester) async {
    await tester.pumpWidget(
      _app(
        PageView(
          allowImplicitScrolling: true,
          children: const [
            Align(alignment: .topRight, child: _Item('own', auto: true)),
            Align(alignment: .topLeft, child: _Item('next tab')),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(_focused, 'own');
  });

  testWidgets('stays in its row, however fast the keys come', (tester) async {
    Widget row(String name, int count) => SizedBox(
      height: 120,
      child: ListView.builder(
        scrollDirection: .horizontal,
        itemCount: count,
        itemBuilder: (_, index) =>
            _Item('$name $index', auto: name == 'b' && index == 0),
      ),
    );
    await tester.pumpWidget(
      _app(Column(children: [row('a', 30), row('b', 20), row('c', 30)])),
    );
    await tester.pumpAndSettle();
    expect(_focused, 'b 0');
    for (var i = 1; i < 20; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 16));
      expect(_focused, 'b $i');
    }
    await tester.pumpAndSettle();
    for (var i = 0; i < 5; i++) {
      await _press(tester, LogicalKeyboardKey.arrowRight);
    }
    // And it stops at the end.
    expect(_focused, 'b 19');
    for (var i = 18; i >= 0; i--) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump(const Duration(milliseconds: 16));
      expect(_focused, 'b $i');
    }
  });

  testWidgets('Down does not go to something beside it', (tester) async {
    await tester.pumpWidget(
      _app(
        const Stack(
          children: [
            Positioned(
              left: 400,
              top: 300,
              child: _Item('retry', width: 80, height: 40, auto: true),
            ),
            Positioned(
              left: 0,
              top: 300,
              child: _Item('side bar', width: 70, height: 60),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(_focused, 'retry');
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    expect(_focused, 'side bar');
  });

  /// Opens [dialog] over an empty page, and waits for the focus to be in it.
  Future<void> openDialog(WidgetTester tester, Widget dialog) async {
    await tester.pumpWidget(
      GetMaterialApp(
        builder: FlutterSmartDialog.init(
          builder: (_, child) => TvShell(child: child!),
        ),
        navigatorObservers: [FlutterSmartDialog.observer],
        home: const Scaffold(),
      ),
    );
    showDialog<void>(context: Get.context!, builder: (_) => dialog);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
  }

  bool isOn(String text) {
    final context = FocusManager.instance.primaryFocus!.context!;
    return find
        .descendant(
          of: find.byElementPredicate((element) => element == context),
          matching: find.text(text),
        )
        .evaluate()
        .isNotEmpty;
  }

  testWidgets('chooses an account, then goes on to OK', (tester) async {
    // Like the dialog after the login.
    var account = 'anonymous';
    String? confirmed;
    await openDialog(
      tester,
      StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('accounts'),
          content: SingleChildScrollView(
            child: RadioGroup<String>(
              groupValue: account,
              onChanged: (value) => setState(() => account = value!),
              child: Column(
                mainAxisSize: .min,
                crossAxisAlignment: .start,
                children: [
                  for (final name in ['anonymous', 'me'])
                    RadioWidget<String>(value: name, title: Text(name)),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () {}, child: const Text('cancel')),
            TextButton(
              onPressed: () => confirmed = account,
              child: const Text('confirm'),
            ),
          ],
        ),
      ),
    );
    expect(isOn('anonymous'), isTrue);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(isOn('me'), isTrue);
    expect(account, 'anonymous', reason: 'moving chooses nothing');
    await press(tester, LogicalKeyboardKey.select);
    expect(account, 'me');
    expect(isOn('me'), isTrue);

    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(isOn('cancel') || isOn('confirm'), isTrue);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(isOn('confirm'), isTrue);
    await press(tester, LogicalKeyboardKey.select);
    expect(confirmed, 'me');
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(isOn('me'), isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('leaves a text field of many lines', (tester) async {
    Object? imported;
    await openDialog(tester, const SizedBox());
    importFromInput<Map<String, dynamic>>(
      Get.context!,
      title: 'settings',
      onImport: (json) => imported = json,
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    await tester.enterText(find.byType(TextField), '{\n"a": 1,\n"b": 2\n}');
    // In the first line, so that Down could also go to the next one.
    tester
        .state<EditableTextState>(find.byType(EditableText))
        .widget
        .controller
        .selection = const TextSelection.collapsed(
      offset: 1,
    );
    await tester.pump();
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(isOn('取消') || isOn('确定'), isTrue);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(isOn('确定'), isTrue);

    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(
      FocusManager.instance.primaryFocus!.context!
          .findAncestorStateOfType<EditableTextState>(),
      isNotNull,
    );
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.select);
    expect(imported, {'a': 1, 'b': 2});
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('leaves the text field for comments', (tester) async {
    final controller = RichTextEditingController();
    addTearDown(controller.dispose);
    await openDialog(
      tester,
      AlertDialog(
        content: RichTextField(
          controller: controller,
          autofocus: true,
          minLines: 4,
          maxLines: 8,
        ),
        actions: [TextButton(onPressed: () {}, child: const Text('send'))],
      ),
    );
    expect(isOn('send'), isFalse);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(isOn('send'), isTrue);
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(isOn('send'), isFalse);
    tester.testTextInput.hide();
    await press(tester, LogicalKeyboardKey.select);
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('goes from the end of a text to the button beside it', (
    tester,
  ) async {
    final controller = RichTextEditingController(
      items: [RichTextItem.fromStart('ab')],
    );
    addTearDown(controller.dispose);
    await openDialog(
      tester,
      AlertDialog(
        content: Row(
          children: [
            TextButton(onPressed: () {}, child: const Text('emoji')),
            Expanded(
              child: RichTextField(controller: controller, autofocus: true),
            ),
            TextButton(onPressed: () {}, child: const Text('send')),
          ],
        ),
      ),
    );
    bool isInText() =>
        FocusManager.instance.primaryFocus!.context!
            .findAncestorWidgetOfExactType<RichTextField>() !=
        null;
    controller.selection = const TextSelection.collapsed(offset: 1);
    await tester.pump();
    expect(isInText(), isTrue);

    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(isInText(), isTrue, reason: 'there is more text on that side');
    expect(controller.selection.baseOffset, 2);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(isOn('send'), isTrue);

    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(isInText(), isTrue);
    controller.selection = const TextSelection.collapsed(offset: 0);
    await tester.pump();
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(isOn('emoji'), isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('moves through the choices of a setting without choosing', (
    tester,
  ) async {
    await openDialog(tester, const SizedBox());
    int? chosen;
    showDialog<int>(
      context: Get.context!,
      builder: (_) => const SelectDialog<int>(
        title: 'quality',
        value: 1,
        values: [(1, 'one'), (2, 'two'), (3, 'three')],
      ),
    ).then((value) => chosen = value);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(find.text('quality'), findsOneWidget);
    expect(isOn('three'), isTrue);
    // No way round from the last one to the first.
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(isOn('three'), isTrue);
    await press(tester, LogicalKeyboardKey.select);
    expect(find.text('quality'), findsNothing);
    expect(chosen, 3);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the focus is back in the page once a dialog above it closed', (
    tester,
  ) async {
    await tester.pumpWidget(
      GetMaterialApp(
        builder: FlutterSmartDialog.init(
          builder: (_, child) => TvShell(child: child!),
        ),
        navigatorObservers: [FlutterSmartDialog.observer],
        home: Scaffold(
          body: Column(
            children: [
              for (final name in ['a', 'b', 'c'])
                _Item(name, auto: name == 'a'),
            ],
          ),
        ),
      ),
    );
    Future<void> wait() => tester.pump(const Duration(milliseconds: 300));
    await wait();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await wait();
    expect(_focused, 'b');

    SmartDialog.show<void>(
      animationTime: const Duration(milliseconds: 600),
      builder: (_) => const Row(
        mainAxisSize: .min,
        children: [_Item('no'), _Item('yes')],
      ),
    );
    await wait();
    await wait();
    await wait();
    expect(_focused, 'no');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await wait();
    expect(_focused, 'yes');

    SmartDialog.dismiss<void>();
    await wait();
    await wait();
    await wait();
    await wait();
    expect(_focused, 'b');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await wait();
    expect(_focused, 'c');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('reads a long text below a button, then leaves the list', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _app(
        Column(
          children: [
            const _Item('tab', height: 40),
            Expanded(
              child: SingleChildScrollView(
                controller: scroll,
                child: const Column(
                  children: [
                    SizedBox(height: 900),
                    _Item('button', auto: true, height: 60),
                    SizedBox(height: 1500),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    var before = scroll.offset;
    while (scroll.offset < scroll.position.maxScrollExtent) {
      await _press(tester, LogicalKeyboardKey.arrowDown);
      expect(scroll.offset, greaterThan(before));
      before = scroll.offset;
    }
    var presses = 0;
    while (_focused != 'tab' && presses++ < 20) {
      await _press(tester, LogicalKeyboardKey.arrowUp);
      // Bit by bit, not over the whole text.
      expect(before - scroll.offset, lessThan(540));
      before = scroll.offset;
    }
    expect(_focused, 'tab');
    expect(scroll.offset, lessThan(40));
  });

  testWidgets('scrolls a text that has nothing to select', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _app(
        ListView(
          controller: scroll,
          children: const [
            _Item('top', auto: true),
            SizedBox(height: 2000, child: Text('long')),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(scroll.offset, greaterThan(100));
  });

  testWidgets('a new page gets its focus on the content, not the title bar', (
    tester,
  ) async {
    final scope = FocusScopeNode();
    addTearDown(scope.dispose);
    await tester.pumpWidget(
      _app(
        FocusScope(
          node: scope,
          child: Column(
            children: [
              const _Item('back button', height: 50),
              Expanded(
                child: ListView(children: const [_Item('a'), _Item('b')]),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(TvTraversalPolicy.focusFirst(scope), isTrue);
    await tester.pumpAndSettle();
    expect(_focused, 'a');
  });
}
