import 'package:creator_roundtable/widgets/ui/ui_page_bar.dart';
import 'package:creator_roundtable/window/windows_window_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:window_manager/window_manager.dart';
import 'package:zhiban_ui/zhiban_ui.dart';

void main() {
  testWidgets('WindowsTitleBar renders seamless drag area and 3 caption buttons',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 620));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              WindowsTitleBar(),
              Expanded(child: SizedBox()),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(DragToMoveArea), findsOneWidget);
    expect(find.byTooltip('最小化'), findsOneWidget);
    expect(find.byTooltip('最大化'), findsOneWidget);
    expect(find.byTooltip('关闭'), findsOneWidget);
    expect(find.byType(Text), findsNothing);
    expect(find.byType(Image), findsNothing);
    expect(tester.getRect(find.byTooltip('关闭')).right, closeTo(900, 0.5));
    expect(tester.takeException(), isNull);
  });

  for (final size in const [Size(900, 620), Size(520, 620)]) {
    testWidgets(
        'UiPageBar with Windows caption controls lays out cleanly at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(
            appBar: UiPageBar(
              title: '配置',
              showWindowsCaptionControls: true,
            ),
            body: SizedBox.expand(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip('返回'), findsOneWidget);
      expect(find.text('配置'), findsOneWidget);
      expect(find.byType(DragToMoveArea), findsOneWidget);
      expect(find.byTooltip('最小化'), findsOneWidget);
      expect(find.byTooltip('最大化'), findsOneWidget);
      expect(find.byTooltip('关闭'), findsOneWidget);
      expect(
          tester.getRect(find.byTooltip('关闭')).right, closeTo(size.width, 0.5));
      expect(tester.takeException(), isNull);
    });
  }
}
