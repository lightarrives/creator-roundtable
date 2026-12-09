import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:creator_roundtable/config/client_assets.dart';
import 'package:creator_roundtable/pages/creator_roundtable/creator_roundtable_scene.dart';

void main() {
  test('八个稳定席位的名牌与人物完整位于场景内，桌子随人数分档', () {
    double previous = 0;
    for (var count = 0; count <= 8; count++) {
      final geometry = RoundtableGeometry(count);
      expect(geometry.tableScale, greaterThanOrEqualTo(previous));
      previous = geometry.tableScale;
      expect(geometry.seat(7).height, greaterThan(geometry.seat(5).height));
      expect(geometry.seat(5).height, greaterThan(geometry.seat(3).height));
      expect(geometry.seat(3).height, greaterThan(geometry.seat(1).height));
      expect(geometry.seat(7).bottom, greaterThan(geometry.seat(5).bottom));
      expect(geometry.seat(5).bottom, greaterThan(geometry.seat(3).bottom));
      expect(geometry.seat(3).bottom, greaterThan(geometry.seat(1).bottom));
      for (final pair in const [(0, 1), (2, 3), (4, 5), (6, 7)]) {
        expect(
          geometry.seat(pair.$1).center.dx + geometry.seat(pair.$2).center.dx,
          closeTo(1.0, 1e-6),
        );
        expect(
          geometry.seat(pair.$1).bottom,
          closeTo(geometry.seat(pair.$2).bottom, 1e-6),
        );
      }
      final bounds = const Rect.fromLTWH(0, 0, 1, 1);
      for (var slot = 0; slot < 8; slot++) {
        for (final rect in [geometry.seat(slot), geometry.badge(slot)]) {
          expect(bounds.contains(rect.topLeft), isTrue);
          expect(bounds.contains(rect.bottomRight), isTrue);
        }
      }
      final badges = [
        for (var slot = 0; slot < 8; slot++) geometry.badge(slot)
      ];
      for (var i = 0; i < badges.length; i++) {
        for (var j = i + 1; j < badges.length; j++) {
          expect(badges[i].overlaps(badges[j]), isFalse,
              reason: 'count=$count slots=$i,$j');
        }
      }
    }
    expect(RoundtableGeometry(4).tableScale,
        greaterThan(RoundtableGeometry(3).tableScale));
    expect(RoundtableGeometry(7).tableScale,
        greaterThan(RoundtableGeometry(6).tableScale));
  });

  test('席位地面投影覆盖脚底接触点，桌影与桌脚投影保持在场景内', () {
    const bounds = Rect.fromLTWH(0, 0, 1, 1);
    for (final count in [1, 4, 8]) {
      final geometry = RoundtableGeometry(count);
      expect(bounds.contains(geometry.tableShadow.topLeft), isTrue);
      expect(bounds.contains(geometry.tableShadow.bottomRight), isTrue);
      for (final side in const [-1, 1]) {
        final foot = geometry.tableFoot(side);
        expect(bounds.contains(foot.topLeft), isTrue);
        expect(bounds.contains(foot.bottomRight), isTrue);
      }
      for (var slot = 0; slot < 8; slot++) {
        final shadow = geometry.chairShadow(slot);
        final contact = geometry.seat(slot).bottomCenter;
        expect(shadow.contains(contact), isTrue, reason: 'slot=$slot');
        expect(bounds.contains(shadow.topLeft), isTrue);
        expect(bounds.contains(shadow.bottomRight), isTrue);
      }
    }
  });

  test('少人时镜头拉近，宽窄窗口都能容纳入座人物和名牌', () {
    for (final viewport in [
      const Size(940, 680),
      const Size(480, 650),
      const Size(1024, 360),
    ]) {
      const bottomControlsHeight = 56.0;
      final single =
          RoundtableGeometry(1).framing(viewport, [0], bottomControlsHeight);
      final full = RoundtableGeometry(8)
          .framing(viewport, List.generate(8, (i) => i), bottomControlsHeight);
      expect(single.width, greaterThan(full.width));
      for (final slots in [
        [0],
        [7],
        [1, 2],
        [0, 3, 6, 7],
        List.generate(8, (i) => i),
      ]) {
        final geometry = RoundtableGeometry(slots.length);
        final art = geometry.framing(viewport, slots, bottomControlsHeight);
        for (final slot in slots) {
          for (final rect in [geometry.seat(slot), geometry.badge(slot)]) {
            expect(art.left + rect.left * art.width, greaterThanOrEqualTo(0));
            expect(art.left + rect.right * art.width,
                lessThanOrEqualTo(viewport.width));
            expect(art.top + rect.top * art.height,
                greaterThanOrEqualTo(56 - .001));
            expect(art.top + rect.bottom * art.height,
                lessThanOrEqualTo(viewport.height - bottomControlsHeight));
          }
        }
      }
    }
  });

  testWidgets('人数切换保持席位身份，缩放复位，小窗口无溢出', (tester) async {
    final previous = ClientAssets.packageName;
    ClientAssets.packageName = null;
    addTearDown(() => ClientAssets.packageName = previous);
    Widget scene(int count, Size size) => MaterialApp(
          home: Center(
            child: SizedBox.fromSize(
              size: size,
              child: CreatorRoundtableScene(
                portraits: const {},
                badges: {
                  for (var i = 0; i < count; i++)
                    i: TextButton(onPressed: () {}, child: Text('专家 $i'))
                },
              ),
            ),
          ),
        );
    for (final count in [0, 1, 3, 4, 6, 7, 8, 3]) {
      await tester.pumpWidget(scene(count, const Size(780, 488)));
      await tester.pumpAndSettle();
      for (var i = 0; i < count; i++) {
        expect(find.byKey(ValueKey('roundtable-seat-$i')), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    }
    final room = find.byKey(const ValueKey('roundtable-scene'));
    final table = find.byKey(const ValueKey('roundtable-table-0'));
    final roomBounds = tester.getRect(room);
    final tableWidth = tester.getRect(table).width;
    await tester.tap(find.byTooltip('缩小圆桌'));
    await tester.pump();
    expect(find.text('83%'), findsOneWidget);
    expect(tester.getRect(table).width, lessThan(tableWidth));
    expect(tester.getRect(room), roomBounds);
    for (var step = 0; step < 3; step++) {
      await tester.tap(find.byTooltip('缩小圆桌'));
      await tester.pump();
    }
    expect(find.text('60%'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('roundtable-zoom-reset')));
    await tester.pump();
    expect(find.text('100%'), findsOneWidget);
    expect(tester.getRect(table).width, closeTo(tableWidth, .001));
    await tester.tap(find.byTooltip('放大圆桌'));
    await tester.pump();
    expect(find.text('120%'), findsOneWidget);
    final zoomedTable = tester.getRect(table);
    final stage = find.byKey(const ValueKey('roundtable-viewer'));
    await tester.dragFrom(tester.getRect(stage).center + const Offset(0, 90),
        const Offset(115, -55));
    await tester.pumpAndSettle();
    expect(tester.getRect(table), zoomedTable);
    expect(find.text('120%'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('roundtable-zoom-reset')));
    await tester.pump();
    expect(find.text('100%'), findsOneWidget);
    await tester.pumpWidget(scene(8, const Size(360, 225)));
    await tester.pumpAndSettle();
    expect(find.byType(IconButton), findsNWidgets(2));
    expect(find.byKey(const ValueKey('roundtable-table-2')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('空缺席位保留身份，可点击；跨档复位且尊重减少动画', (tester) async {
    final previous = ClientAssets.packageName;
    ClientAssets.packageName = null;
    addTearDown(() => ClientAssets.packageName = previous);
    final tapped = <int>[];
    Widget scene(List<int> slots) => MaterialApp(
            home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Center(
              child: SizedBox(
            width: 780,
            height: 488,
            child: CreatorRoundtableScene(portraits: const {}, badges: {
              for (final slot in slots)
                slot: TextButton(
                    onPressed: () => tapped.add(slot),
                    child: Text('seat $slot')),
            }),
          )),
        ));
    await tester.pumpWidget(scene([0, 1, 2, 3, 4, 5, 6, 7]));
    await tester.pumpAndSettle();
    for (var slot = 0; slot < 8; slot++) {
      await tester.tap(find.text('seat $slot'));
    }
    expect(tapped, [0, 1, 2, 3, 4, 5, 6, 7]);
    final seat = find.byKey(const ValueKey('roundtable-seat-7'));
    final position = tester.getRect(seat);
    final identity = tester.element(seat);
    await tester.pumpWidget(scene([0, 2, 3, 4, 5, 6, 7]));
    await tester.pumpAndSettle();
    expect(tester.getRect(seat), position);
    expect(tester.element(seat), same(identity));
    await tester.tap(find.byTooltip('放大圆桌'));
    await tester.pump();
    expect(find.text('120%'), findsOneWidget);
    await tester.pumpWidget(scene([0, 6, 7]));
    await tester.pump();
    expect(find.text('100%'), findsOneWidget);
    expect(tester.widget<AnimatedPositioned>(seat).duration, Duration.zero);
    expect(find.text('seat 6'), findsOneWidget);
    expect(find.text('seat 7'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // Explicit opt-in uses the user-supplied fictional portraits only in QA.
  testWidgets('本机摄影素材渲染验收', (tester) async {
    final source = Platform.environment['ROUNDTABLE_VISUAL_SOURCE'];
    final fixtureRoot = await tester
        .runAsync(() => Directory.systemTemp.createTemp('roundtable-people-'));
    addTearDown(() => fixtureRoot!.delete(recursive: true));
    await tester.runAsync(() async {
      final font = FontLoader('RoundtablePreview')
        ..addFont(File(
                '../zhiban-ui/assets/fonts/harmonyos-sans/HarmonyOS_Sans_SC.ttf')
            .readAsBytes()
            .then((bytes) => ByteData.sublistView(bytes)));
      await font.load();
      final cupertino = FontLoader('packages/cupertino_icons/CupertinoIcons')
        ..addFont(rootBundle
            .load('packages/cupertino_icons/assets/CupertinoIcons.ttf'));
      await cupertino.load();
    });
    final previous = ClientAssets.packageName;
    ClientAssets.packageName = null;
    addTearDown(() => ClientAssets.packageName = previous);
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final files = <File>[];
    // Match the transparent-margin trimming done by the production portrait service.
    for (final (index, view)
        in ['0-0', '1-1', '2-1', '2-0', '1-0', '0-2', '2-2', '1-3'].indexed) {
      final file = await tester.runAsync(() => _previewCutout(
          File('$source/assets/original/person-$view.webp'),
          File('${fixtureRoot!.path}/$index.png'),
          mirror: index == 2 || index == 6));
      files.add(file!);
    }
    final boundary = GlobalKey();
    for (final count in [3, 6, 8]) {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'RoundtablePreview'),
        home: RepaintBoundary(
          key: boundary,
          child: ColoredBox(
            color: const Color(0xff172024),
            child: Center(
              child: SizedBox(
                width: 1200,
                height: 750,
                child: CreatorRoundtableScene(
                  portraits: {
                    for (var i = 0; i < count; i++) i: Future.value(files[i])
                  },
                  badges: {
                    for (var i = 0; i < count; i++)
                      i: Material(
                        color: const Color(0xff263b42),
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 6),
                            child: Text('专家 ${i + 1}',
                                style: const TextStyle(color: Colors.white))),
                      )
                  },
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.runAsync(() async {
        final context = boundary.currentContext!;
        await Future.wait([
          for (final file in files) precacheImage(FileImage(file), context),
          precacheImage(
              const AssetImage('assets/images/creator_roundtable_room.png'),
              context),
          precacheImage(
            AssetImage('assets/images/creator_roundtable_table_'
                '${RoundtableGeometry(count).tier}.png'),
            context,
          ),
        ]);
      });
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final render = boundary.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
        final image = await render.toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('/tmp/roundtable-flutter-v1/scene-$count.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
      expect(tester.takeException(), isNull);
    }
  }, skip: Platform.environment['ROUNDTABLE_VISUAL_SOURCE'] == null);
}

Future<File> _previewCutout(File source, File target,
    {required bool mirror}) async {
  final codec = await ui.instantiateImageCodec(await source.readAsBytes());
  final image = (await codec.getNextFrame()).image;
  final rgba = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  var left = image.width, top = image.height, right = 0, bottom = 0;
  for (var y = 0; y < image.height; y++) {
    for (var x = 0; x < image.width; x++) {
      if (rgba.getUint8((y * image.width + x) * 4 + 3) < 16) continue;
      if (x < left) left = x;
      if (x > right) right = x;
      if (y < top) top = y;
      if (y > bottom) bottom = y;
    }
  }
  final width = right - left + 1, height = bottom - top + 1;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  if (mirror) {
    canvas.translate(width.toDouble(), 0);
    canvas.scale(-1, 1);
  }
  canvas.drawImage(image, Offset(-left.toDouble(), -top.toDouble()), Paint());
  final picture = recorder.endRecording();
  final cropped = await picture.toImage(width, height);
  final bytes = await cropped.toByteData(format: ui.ImageByteFormat.png);
  await target.writeAsBytes(bytes!.buffer.asUint8List());
  cropped.dispose();
  picture.dispose();
  image.dispose();
  codec.dispose();
  return target;
}
