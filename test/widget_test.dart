import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tvbox/models/models.dart';
import 'package:tvbox/ui/widgets/cards.dart';
import 'package:tvbox/ui/widgets/esc_back.dart';

const _item = VideoItem(
  id: 1,
  title: '测试影片',
  typeId: 1,
  typeName: '电影',
  poster: '',
  remarks: '',
  year: '2026',
  area: '',
  rating: '0.0',
  sourceId: 'ffzy',
);

FocusNode _cardFocus(WidgetTester tester, Finder card) {
  final focus = tester.widget<Focus>(
    find.descendant(of: card, matching: find.byType(Focus)).first,
  );
  return focus.focusNode!;
}

void main() {
  testWidgets('VideoCard 获得焦点后回车触发 onTap', (tester) async {
    var tapped = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: VideoCard(item: _item, onTap: () => tapped++),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(VideoCard));
    await tester.pump();
    expect(tapped, 1);

    _cardFocus(tester, find.byType(VideoCard)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(tapped, 2);
  });

  testWidgets('PosterCard 键盘激活', (tester) async {
    var tapped = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: PosterCard(item: _item, onTap: () => tapped++),
          ),
        ),
      ),
    );
    _cardFocus(tester, find.byType(PosterCard)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(tapped, 1);
  });

  testWidgets('EscBackScope：子页面按 Esc 返回上一页，对话框按 Esc 关闭', (tester) async {
    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navKey,
        builder: (context, child) =>
            EscBackScope(navigatorKey: navKey, child: child!),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ElevatedButton(
                    onPressed: () {
                      Navigator.of(ctx).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              const Scaffold(body: Center(child: Text('子页面'))),
                        ),
                      );
                    },
                    child: const Text('进入子页面'),
                  ),
                  ElevatedButton(
                    onPressed: () {
                      showDialog<void>(
                        context: ctx,
                        builder: (_) =>
                            const AlertDialog(content: Text('对话框内容')),
                      );
                    },
                    child: const Text('打开对话框'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('进入子页面'), findsOneWidget);

    await tester.tap(find.text('进入子页面'));
    await tester.pumpAndSettle();
    expect(find.text('子页面'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('子页面'), findsNothing);
    expect(find.text('进入子页面'), findsOneWidget);

    await tester.tap(find.text('打开对话框'));
    await tester.pumpAndSettle();
    expect(find.text('对话框内容'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('对话框内容'), findsNothing);
  });

  testWidgets('方向键在卡片间移动焦点', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              VideoCard(item: _item, onTap: () {}),
              const SizedBox(width: 24),
              VideoCard(item: _item, onTap: () {}),
            ],
          ),
        ),
      ),
    );
    final cards = find.byType(VideoCard);
    _cardFocus(tester, cards.at(0)).requestFocus();
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(_cardFocus(tester, cards.at(1)).hasFocus, isTrue);
  });
}
