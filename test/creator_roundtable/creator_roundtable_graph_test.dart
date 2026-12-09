import 'dart:convert';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:creator_roundtable/pages/creator_roundtable/creator_roundtable_graph.dart';

void main() {
  testWidgets('点击前置连线只回到支持先后顺序的那一段', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1024, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final opened = <Object?>[];
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: CreatorRoundtableGraph(
      experts: [
        {
          'id': 'creator',
          'name': '博主',
          'version': 1,
          'content': jsonEncode({
            'methods': [
              {
                'id': 'before',
                'problem': '核对实际发票',
                'steps': [
                  {
                    'evidence_ids': ['ordered', 'support']
                  }
                ]
              },
              {
                'id': 'after',
                'problem': '确认审批人',
                'steps': [
                  {
                    'evidence_ids': ['ordered']
                  }
                ]
              },
            ],
            'graph_precedence': [
              {
                'before': 'before',
                'after': 'after',
                'source_id': 'ordered',
                'before_quote': '核对实际发票',
                'after_quote': '确认审批人'
              },
            ],
          }),
          'evidence': jsonEncode([
            {'id': 'ordered', 'work_id': 'first', 'text': '先核对实际发票，再确认审批人。'},
            {'id': 'support', 'work_id': 'second', 'text': '录入发票的独立证据。'},
          ]),
        }
      ],
      onOpenWork: (_, evidence) => opened.add(evidence['id']),
    ))));
    await tester.pumpAndSettle();
    final first = tester.getRect(find.widgetWithText(FilterChip, '核对实际发票'));
    final second = tester.getRect(find.widgetWithText(FilterChip, '确认审批人'));
    await tester.tapAt(Offset.lerp(first.center, second.center, .5)!);
    await tester.pumpAndSettle();
    expect(find.text('前置关系 · 原文顺序'), findsOneWidget);
    expect(find.text('先核对实际发票，再确认审批人。'), findsOneWidget);
    expect(find.text('录入发票的独立证据。'), findsNothing);
    final openWork = find.byTooltip('查看归档作品');
    final excerpt = find.text('先核对实际发票，再确认审批人。');
    expect(find.text('查看归档作品'), findsNothing);
    expect(
        find.descendant(
            of: openWork, matching: find.byIcon(CupertinoIcons.arrow_up_right)),
        findsOneWidget);
    expect(tester.getRect(openWork).left,
        closeTo(tester.getRect(excerpt).right + 3, .1));
    expect(tester.getCenter(openWork).dy, tester.getCenter(excerpt).dy);
    await tester.tap(openWork);
    expect(opened, ['ordered']);
  });

  testWidgets('同一主题的两份作品回跳到各自博主', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1024, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final opened = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CreatorRoundtableGraph(
          experts: [
            for (final id in ['甲', '乙'])
              {
                'id': id,
                'name': '博主$id',
                'version': 1,
                'content': jsonEncode({
                  'methods': [
                    {
                      'id': '方法$id',
                      'problem': '核实预算$id',
                      'applies_when': '已取得$id方书面预算',
                      'limits': '只适用$id方的预算审批',
                      'steps': [
                        {
                          'evidence_ids': ['来源$id']
                        }
                      ],
                    },
                  ],
                  'graph_topics': [
                    {
                      'id': 'shared',
                      'title': '付费验证',
                      'meaning': '验证预算',
                      'method_id': '方法$id',
                      'fingerprint': id,
                      'evidence_ids': ['来源$id'],
                    },
                  ],
                }),
                'evidence': jsonEncode([
                  {'id': '来源$id', 'work_id': '作品$id', 'text': '原文$id'},
                ]),
              },
          ],
          onOpenWork: (creatorId, source) =>
              opened.add('$creatorId/${source['work_id']}'),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilterChip, '全部博主'), findsOneWidget);
    expect(find.widgetWithText(FilterChip, '作品 1'), findsNothing);
    expect(find.widgetWithText(FilterChip, '作品 2'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.byTooltip('筛选作品'), findsNothing);
    await tester.tap(find.widgetWithText(FilterChip, '付费验证'));
    await tester.pumpAndSettle();
    expect(find.text('关联作品 · 2'), findsOneWidget);
    final method = find.widgetWithText(FilterChip, '核实预算甲');
    final methodB = find.widgetWithText(FilterChip, '核实预算乙');
    final condition = find.widgetWithText(FilterChip, '适用条件 · 已取得甲方书面预算');
    expect(find.widgetWithText(FilterChip, '适用条件 · 已取得乙方书面预算'), findsOneWidget);
    final sourceBox = tester.getRect(method);
    final targetBox = tester.getRect(condition);
    await tester.tap(method);
    await tester.pumpAndSettle();
    expect(tester.widget<FilterChip>(method).selected, isTrue);
    expect(find.text('关联作品 · 1'), findsOneWidget);
    expect(find.text('原文甲'), findsOneWidget);
    expect(find.text('原文乙'), findsNothing);
    await tester.tapAt(Offset.lerp(sourceBox.center, targetBox.center, .5)!);
    await tester.pumpAndSettle();
    expect(tester.widget<FilterChip>(method).selected, isFalse);
    expect(find.text('关联作品 · 1'), findsOneWidget);
    expect(find.text('原文甲'), findsOneWidget);
    await tester.tap(condition);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('查看归档作品'));
    await tester.pumpAndSettle();
    await tester.tap(methodB);
    await tester.pumpAndSettle();
    expect(find.text('原文乙'), findsOneWidget);
    await tester.tap(find.byTooltip('查看归档作品'));
    await tester.pumpAndSettle();
    expect(opened, ['甲/作品甲', '乙/作品乙']);
  });

  testWidgets('图谱的方法和条件节点在抽屉中打开真实证据且无筛选项和作品节点', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: CreatorRoundtableGraph(
      title: '知识图谱',
      experts: [
        {
          'id': 'author',
          'name': '验收专家',
          'version': 1,
          'evidence': jsonEncode([
            {
              'id': 'source',
              'work_id': 'work',
              'start_ms': 0,
              'text': '核对支出发票',
              'url': 'https://www.douyin.com/video/1234567890123456789',
            },
            {
              'id': 'source-2',
              'work_id': 'work-2',
              'image_number': 2,
              'text': '验收第二批样本',
              'url': 'https://www.douyin.com/note/1234567890123456790',
            },
          ]),
          'content': jsonEncode({
            'methods': [
              {
                'id': 'method',
                'problem': '确认预算',
                'steps': [
                  {
                    'action': '查发票',
                    'evidence_ids': ['source']
                  },
                ]
              },
              {
                'id': 'method-2',
                'problem': '确定验收范围',
                'applies_when': '有试点交付',
                'steps': [
                  {
                    'action': '检查样本',
                    'evidence_ids': ['source-2']
                  },
                ],
              },
            ]
          }),
        }
      ],
    ))));
    await tester.pumpAndSettle();
    expect(find.text('知识图谱'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.byTooltip('筛选作品'), findsNothing);
    expect(find.text('验收专家 · v1'), findsNothing);
    expect(find.widgetWithText(FilterChip, '作品 1'), findsNothing);
    expect(find.widgetWithText(FilterChip, '作品 2'), findsNothing);

    await tester.tap(find.widgetWithText(FilterChip, '确认预算'));
    await tester.pumpAndSettle();
    expect(find.text('核对支出发票'), findsOneWidget);
    expect(find.byTooltip('打开原作品'), findsOneWidget);

    final root = find.byKey(const ValueKey('roundtable-graph-graph-root'));
    final selectedNode = find.widgetWithText(FilterChip, '确认预算');
    final normalNode = find.widgetWithText(FilterChip, '确定验收范围');
    expect(tester.widget<FilterChip>(normalNode).side, BorderSide.none);
    expect(tester.widget<FilterChip>(normalNode).color!.resolve({}),
        Colors.transparent);
    expect(tester.widget<FilterChip>(selectedNode).side, isNot(BorderSide.none));
    final canvas = tester.getRect(find.byType(InteractiveViewer));
    expect(tester.getCenter(root).dx, closeTo((canvas.width - 290) / 2, 1));
    expect(tester.getCenter(root).dy,
        greaterThan(canvas.top + canvas.height * .3));
    final networkCenter = tester.getCenter(normalNode);

    final modeTabs = find.byType(TabBar);
    expect(tester.widget<TabBar>(modeTabs).controller!.index, 0);
    final modeCenter = tester.getCenter(modeTabs).dy;
    expect(modeCenter,
        closeTo(tester.getCenter(find.textContaining('条关系')).dy, 1));
    for (final label in ['网络', '散点']) {
      expect(tester.getCenter(find.text(label)).dy, closeTo(modeCenter, 1));
    }
    final worksCard = find.byKey(const ValueKey('roundtable-related-works'));
    expect(tester.widget<Material>(worksCard).clipBehavior, Clip.antiAlias);
    await tester.tap(find.text('散点'));
    await tester.pumpAndSettle();
    expect(tester.widget<TabBar>(modeTabs).controller!.index, 1);
    for (final label in ['网络', '散点']) {
      expect(tester.getCenter(find.text(label)).dy, closeTo(modeCenter, 1));
    }
    expect(tester.getCenter(normalNode), isNot(networkCenter));
    final chips = find.byType(FilterChip);
    final boxes = List.generate(
        chips.evaluate().length, (index) => tester.getRect(chips.at(index)));
    for (final (index, box) in boxes.indexed) {
      expect(boxes.skip(index + 1).any(box.overlaps), isFalse);
    }
    expect(find.text('核对支出发票'), findsOneWidget);
    await tester.tap(find.byTooltip('放大图谱'));
    await tester.pumpAndSettle();
    expect(find.text('125%'), findsOneWidget);
    final transform = tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer))
        .transformationController!;
    final viewportBefore = transform.value.storage.toList();
    await tester.tap(find.text('关联作品 · 1'));
    await tester.pumpAndSettle();
    expect(find.text('核对支出发票'), findsNothing);
    await tester.tap(find.byTooltip('全屏知识图谱'));
    await tester.pumpAndSettle();
    final full = find.byType(Dialog);
    final fullTabs = find.descendant(of: full, matching: modeTabs);
    expect(tester.widget<TabBar>(fullTabs).controller!.index, 1);
    expect(
        find.descendant(of: full, matching: find.text('125%')), findsOneWidget);
    await tester
        .tap(find.descendant(of: full, matching: find.text('关联作品 · 1')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: full, matching: find.text('核对支出发票')),
      findsOneWidget,
    );
    await tester
        .tap(find.descendant(of: full, matching: find.byType(BackButton)));
    await tester.pumpAndSettle();
    expect(find.text('核对支出发票'), findsOneWidget);
    expect(find.text('125%'), findsOneWidget);
    expect(transform.value.storage, viewportBefore);
    await tester.tap(find.byTooltip('全屏知识图谱'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(full, findsNothing);
    expect(find.text('核对支出发票'), findsOneWidget);
    await tester.tap(find.byTooltip('复位图谱'));
    await tester.pumpAndSettle();
    expect(find.text('100%'), findsOneWidget);
    await tester.tap(find.text('网络'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, '适用条件 · 有试点交付'));
    await tester.pumpAndSettle();
    expect(find.text('第 2 张图片'), findsNothing);
    expect(find.text('验收第二批样本'), findsOneWidget);
    await tester.binding.setSurfaceSize(const Size(700, 600));
    await tester.pumpAndSettle();
    expect(find.text('验收第二批样本'), findsOneWidget);
    await tester.tap(find.text('关联作品 · 1'));
    await tester.pumpAndSettle();
    expect(find.text('验收第二批样本'), findsNothing);

    await tester.binding.setSurfaceSize(const Size(520, 600));
    await tester.pumpAndSettle();
    expect(find.text('确定验收范围'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('空专家列表安全展示空态提示而不抛异常', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: CreatorRoundtableGraph(experts: []),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('暂无可展示的知识节点'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('多博主密集图谱切换为星云点阵画布，支持悬停预览、点击抽屉与散点切换', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final experts = [
      for (final creatorIndex in [1, 2])
        {
          'id': 'c$creatorIndex',
          'name': '博主$creatorIndex',
          'version': 1,
          'content': jsonEncode({
            'methods': [
              for (var i = 0; i < 4; i++)
                {
                  'id': 'm-$creatorIndex-$i',
                  'problem': '核心方法问题 $creatorIndex-$i 如何稳定落地与复盘',
                  'applies_when': '适用条件：处于阶段 $creatorIndex-$i 且有明确样本数据时',
                  'limits': '边界：原文未覆盖极端异常场景 $creatorIndex-$i',
                  'steps': [
                    {
                      'evidence_ids': ['e-$creatorIndex-$i'],
                    }
                  ],
                },
            ],
            'graph_topics': [
              for (var i = 0; i < 4; i++)
                {
                  'id': 'topic-${i % 4}',
                  'title': '主题簇 ${i % 4}',
                  'meaning': '主题说明 ${i % 4}',
                  'method_id': 'm-$creatorIndex-$i',
                  'fingerprint': '$creatorIndex-$i',
                  'evidence_ids': ['e-$creatorIndex-$i'],
                },
            ],
          }),
          'evidence': jsonEncode([
            for (var i = 0; i < 4; i++)
              {
                'id': 'e-$creatorIndex-$i',
                'work_id': 'w-$creatorIndex-$i',
                'text': '证据原文 $creatorIndex-$i',
              },
          ]),
        },
    ];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: CreatorRoundtableGraph(experts: experts)),
    ));
    await tester.pumpAndSettle();

    // 密集图谱自动切入星云画布，不再堆叠满屏 FilterChip。
    final nebulaFinder = find.byKey(const ValueKey('roundtable-graph-nebula'));
    expect(nebulaFinder, findsOneWidget);
    expect(find.byType(FilterChip), findsNothing);
    expect(find.text('悬停亮邻居 · 滚轮放大显文字'), findsOneWidget);

    final nebulaRect = tester.getRect(nebulaFinder);
    final positions = debugRoundtableConstellationPositions(
      tester.widget<CustomPaint>(nebulaFinder),
    );
    expect(positions.length, greaterThanOrEqualTo(25));
    final rootPos = positions['graph-root']!;
    final leftCount =
        positions.values.where((p) => p.dx < rootPos.dx - 16).length;
    final rightCount =
        positions.values.where((p) => p.dx > rootPos.dx + 16).length;
    final aboveCount =
        positions.values.where((p) => p.dy < rootPos.dy - 16).length;
    final belowCount =
        positions.values.where((p) => p.dy > rootPos.dy + 16).length;
    expect(leftCount, greaterThanOrEqualTo(6));
    expect(rightCount, greaterThanOrEqualTo(6));
    expect(aboveCount, greaterThanOrEqualTo(6));
    expect(belowCount, greaterThanOrEqualTo(6));

    // 鼠标悬停到方法节点，展示限宽悬浮卡片。
    final targetMethodPos = positions['c1:m-1-0']!;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(nebulaRect.topLeft + targetMethodPos);
    await tester.pumpAndSettle();
    final hoverCard = find.byKey(const ValueKey('roundtable-graph-hover-card'));
    expect(hoverCard, findsOneWidget);
    expect(tester.getSize(hoverCard).width, lessThanOrEqualTo(280));
    expect(find.text('核心方法问题 1-0 如何稳定落地与复盘'), findsOneWidget);

    // 点击该方法节点，打开右侧关联作品抽屉并显示对应证据。
    await tester.tapAt(nebulaRect.topLeft + targetMethodPos);
    await tester.pumpAndSettle();
    expect(find.text('关联作品 · 1'), findsOneWidget);
    expect(find.text('证据原文 1-0'), findsOneWidget);

    // 切换散点模式后节点位置产生可见展开，且放大/复位正常工作。
    final beforeScatter = positions['topic-0']!;
    await tester.tap(find.text('散点'));
    await tester.pumpAndSettle();
    final afterPositions = debugRoundtableConstellationPositions(
      tester.widget<CustomPaint>(nebulaFinder),
    );
    expect(afterPositions['topic-0'], isNot(beforeScatter));
    await tester.tap(find.byTooltip('放大图谱'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('复位图谱'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('700+ 超大节点图谱保持紧凑星云聚簇与单博主星云模式正常渲染', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    // 构造 729 个节点（1 root + 12 topics + 240 methods + 480 conditions = 733）
    final experts = [
      for (var c = 0; c < 4; c++)
        {
          'id': 'c$c',
          'name': '博主$c',
          'version': 1,
          'content': jsonEncode({
            'methods': [
              for (var i = 0; i < 60; i++)
                {
                  'id': 'm-$c-$i',
                  'problem': '实操方法 $c-$i',
                  'applies_when': '适用场景 $c-$i',
                  'limits': '边界限制 $c-$i',
                  'steps': [
                    {
                      'evidence_ids': ['e-$c-$i'],
                    }
                  ],
                },
            ],
            'graph_topics': [
              for (var i = 0; i < 60; i++)
                {
                  'id': 'topic-${i % 12}',
                  'title': '主题 ${i % 12}',
                  'meaning': '主题说明 ${i % 12}',
                  'method_id': 'm-$c-$i',
                  'fingerprint': '$c-$i',
                  'evidence_ids': ['e-$c-$i'],
                },
            ],
          }),
          'evidence': jsonEncode([
            for (var i = 0; i < 60; i++)
              {
                'id': 'e-$c-$i',
                'work_id': 'w-$c-$i',
                'text': '证据原文 $c-$i',
              },
          ]),
        },
    ];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: CreatorRoundtableGraph(experts: experts)),
    ));
    await tester.pumpAndSettle();

    final nebulaFinder = find.byKey(const ValueKey('roundtable-graph-nebula'));
    expect(nebulaFinder, findsOneWidget);
    expect(find.byType(FilterChip), findsNothing);
    expect(find.textContaining('733 个节点'), findsOneWidget);

    final viewer =
        tester.widget<InteractiveViewer>(find.byType(InteractiveViewer));
    final scale = viewer.transformationController!.value.getMaxScaleOnAxis();
    final positions = debugRoundtableConstellationPositions(
      tester.widget<CustomPaint>(nebulaFinder),
    );
    expect(positions.length, 733);

    // 校验场景坐标系中主题 -> 方法、方法 -> 条件连线都保持紧密聚簇。
    final topicToMethodLengths = <double>[];
    final methodToConditionLengths = <double>[];
    for (var c = 0; c < 4; c++) {
      for (var i = 0; i < 60; i++) {
        final tPos = positions['topic-${i % 12}']!;
        final mPos = positions['c$c:m-$c-$i']!;
        final cPos = positions['condition:c$c:m-$c-$i:applies_when']!;
        topicToMethodLengths.add((mPos - tPos).distance / scale);
        methodToConditionLengths.add((cPos - mPos).distance / scale);
      }
    }
    final avgTopicToMethod =
        topicToMethodLengths.reduce((a, b) => a + b) /
            topicToMethodLengths.length;
    final avgMethodToCond =
        methodToConditionLengths.reduce((a, b) => a + b) /
            methodToConditionLengths.length;
    expect(avgTopicToMethod, lessThan(130));
    expect(avgMethodToCond, lessThan(22));

    // 点击一个主题节点即可打开右侧关联作品。
    final nebulaRect = tester.getRect(nebulaFinder);
    await tester.tapAt(nebulaRect.topLeft + positions['topic-0']!);
    await tester.pumpAndSettle();
    expect(find.textContaining('关联作品 · '), findsOneWidget);

    // 单博主密集图谱（无主题层）同样平滑渲染星云模式。
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: CreatorRoundtableGraph(experts: [experts.first])),
    ));
    await tester.pumpAndSettle();
    expect(nebulaFinder, findsOneWidget);
    expect(find.byType(FilterChip), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('150 个零散主题自动按博主星团收敛、过滤空泛边界且初始一屏完整可见，支持切换单博主', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    // 复现真实库结构：5 位博主，其中 1 位有 120 条碎片主题（多数为单条），另含跨博主共享主题和模板占位边界。
    final creatorCounts = [120, 15, 10, 8, 6];
    final experts = [
      for (var c = 0; c < creatorCounts.length; c++)
        {
          'id': 'creator-$c',
          'name': '测试博主$c',
          'version': 1,
          'content': jsonEncode({
            'methods': [
              for (var i = 0; i < creatorCounts[c]; i++)
                {
                  'id': 'm-$c-$i',
                  'problem': '方法 $c-$i',
                  'applies_when': i.isEven ? '按原文所述场景适用' : '明确场景 $c-$i',
                  'limits': '原文未说明额外边界',
                  'steps': [
                    {
                      'evidence_ids': ['e-$c-$i'],
                    }
                  ],
                },
            ],
            'graph_topics': [
              for (var i = 0; i < creatorCounts[c]; i++)
                {
                  // 前 2 条跨博主共享主题，其余为单条碎片主题（模拟旧库 115/150 单身主题）
                  'id': i < 2 ? 'shared-topic-$i' : 'solo-topic-$c-$i',
                  'title': i < 2 ? '共享主题 $i' : '零散主题 $c-$i',
                  'meaning': '说明',
                  'method_id': 'm-$c-$i',
                  'fingerprint': '$c-$i',
                  'evidence_ids': ['e-$c-$i'],
                },
            ],
          }),
          'evidence': jsonEncode([
            for (var i = 0; i < creatorCounts[c]; i++)
              {
                'id': 'e-$c-$i',
                'work_id': 'w-$c-$i',
                'text': '证据原文 $c-$i',
              },
          ]),
        },
    ];

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: CreatorRoundtableGraph(experts: experts)),
    ));
    await tester.pumpAndSettle();

    final nebulaFinder = find.byKey(const ValueKey('roundtable-graph-nebula'));
    expect(nebulaFinder, findsOneWidget);
    final nebulaRect = tester.getRect(nebulaFinder);
    final positions = debugRoundtableConstellationPositions(
      tester.widget<CustomPaint>(nebulaFinder),
    );

    // 1. 应收敛为 5 个博主星团 + 2 个跨博主共享主题，单身主题包装节点不再膨胀。
    for (var c = 0; c < 5; c++) {
      expect(positions.containsKey('creator-hub:creator-$c'), isTrue);
    }
    expect(positions.containsKey('shared-topic-0'), isTrue);
    expect(positions.containsKey('solo-topic-0-5'), isFalse);

    // 2. 模板占位边界（原文未说明额外边界 / 按原文所述场景适用）被过滤。
    expect(
      positions.containsKey('condition:creator-0:m-0-0:limits'),
      isFalse,
    );
    expect(
      positions.containsKey('condition:creator-0:m-0-0:applies_when'),
      isFalse,
    );
    expect(
      positions.containsKey('condition:creator-0:m-0-1:applies_when'),
      isTrue,
    );

    // 3. 所有可见星团与方法节点都在初始视口范围内，不再被推到视口外形成放射线。
    for (final entry in positions.entries) {
      if (entry.key.startsWith('condition:')) continue;
      expect(entry.value.dx, inInclusiveRange(-20, nebulaRect.width + 20));
      expect(entry.value.dy, inInclusiveRange(-20, nebulaRect.height + 20));
    }

    // 4. 顶部博主筛选器可切换到单博主视图并切回全部博主。
    final filterFinder =
        find.byKey(const ValueKey('roundtable-graph-creator-filter'));
    expect(filterFinder, findsOneWidget);
    await tester.tap(filterFinder);
    await tester.pumpAndSettle();
    await tester.tap(find.text('测试博主1').last);
    await tester.pumpAndSettle();
    final singlePositions = debugRoundtableConstellationPositions(
      tester.widget<CustomPaint>(nebulaFinder),
    );
    expect(singlePositions.containsKey('creator-hub:creator-0'), isFalse);
    expect(singlePositions.containsKey('m-1-0'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('知识图谱关联作品按作品去重且不展示具体时间点', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1024, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CreatorRoundtableGraph(
          experts: [
            {
              'id': 'creator',
              'name': '博主',
              'version': 1,
              'content': jsonEncode({
                'methods': [
                  {
                    'id': 'm1',
                    'problem': '如何做预算复核',
                    'steps': [
                      {
                        'evidence_ids': ['e1', 'e2'],
                      }
                    ],
                  },
                ],
                'graph_topics': [
                  {
                    'id': 't1',
                    'title': '预算复核',
                    'meaning': '核对发票与预算',
                    'method_id': 'm1',
                    'fingerprint': 'f1',
                    'evidence_ids': ['e1', 'e2'],
                  },
                ],
              }),
              'evidence': jsonEncode([
                {
                  'id': 'e1',
                  'work_id': 'w1',
                  'title': '新手预算避坑指南',
                  'start_ms': 15620,
                  'end_ms': 20100,
                  'text': '这是一句很长的逐字稿内容不应替代作品标题',
                },
                {
                  'id': 'e2',
                  'work_id': 'w1',
                  'title': '新手预算避坑指南',
                  'start_ms': 41000,
                  'end_ms': 47000,
                  'text': '同一作品的第二段引用应当被去重',
                },
              ]),
            },
          ],
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, '如何做预算复核'));
    await tester.pumpAndSettle();
    expect(find.text('关联作品 · 1'), findsOneWidget);
    expect(find.text('新手预算避坑指南'), findsOneWidget);
    expect(find.text('00:16 – 00:20'), findsNothing);
    expect(find.text('00:41 – 00:47'), findsNothing);
    expect(find.text('这是一句很长的逐字稿内容不应替代作品标题'), findsNothing);
    expect(find.text('同一作品的第二段引用应当被去重'), findsNothing);
  });
}
