import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:creator_roundtable/pages/creator_roundtable/creator_skill_preview.dart';

void main() {
  testWidgets('技能预览在目录、翻节和缩放间保持当前章节，并能下载', (tester) async {
    var downloads = 0;
    await tester.pumpWidget(MaterialApp(
      home: CreatorSkillPreview(
        title: '试点核验',
        content: '# 试点核验\n\n## 输入\n\n客户访谈记录\n\n'
            '## 操作步骤\n\n复核近期记录\n\n## 来源\n\n证据 1',
        onDownload: () => downloads++,
      ),
    ));
    IconButton navigation(String label) =>
        tester.widget<IconButton>(find.byWidgetPredicate(
            (widget) => widget is IconButton && widget.tooltip == label));

    expect(navigation('上一节').onPressed, isNull);
    await tester.tap(find.widgetWithText(ListTile, '操作步骤'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 3'), findsOneWidget);
    expect(find.text('复核近期记录'), findsOneWidget);
    await tester.tap(find.byTooltip('放大'));
    await tester.pumpAndSettle();
    expect(find.text('125%'), findsOneWidget);
    expect(find.text('复核近期记录'), findsOneWidget);
    await tester.tap(find.byTooltip('下一节'));
    await tester.pumpAndSettle();
    expect(find.text('证据 1'), findsOneWidget);
    expect(navigation('下一节').onPressed, isNull);
    await tester.tap(find.byTooltip('上一节'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 3'), findsOneWidget);
    await tester.tap(find.text('下载技能'));
    expect(downloads, 1);
  });

  testWidgets('缺少已知标题的旧技能仍可预览完整内容', (tester) async {
    const text = '# 旧技能\n\n手工核对原记录';
    await tester.pumpWidget(MaterialApp(
      home: CreatorSkillPreview(
        title: '旧技能',
        content: text,
        onDownload: () {},
      ),
    ));
    expect(find.text('全文'), findsOneWidget);
    expect(find.text(text), findsOneWidget);
  });

  testWidgets('支持在多文件技能包内切换预览不同文件', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: CreatorSkillPreview(
        title: '多文件技能',
        content: '## 停止条件\n缺少数据停止',
        files: const {
          'SKILL.md': '## 停止条件\n缺少数据停止\n\n## 参考文件\n见 references/knowledge.md',
          'references/knowledge.md': '# 精华索引\n\n## 《第一期视频》\n核心做法要点',
        },
        onDownload: () {},
      ),
    ));

    expect(find.text('技能 · SKILL.md'), findsOneWidget);
    expect(find.text('references/knowledge.md'), findsOneWidget);

    await tester.tap(find.text('references/knowledge.md'));
    await tester.pumpAndSettle();

    expect(find.text('技能 · references/knowledge.md'), findsOneWidget);
    expect(find.text('《第一期视频》'), findsOneWidget);
    expect(find.text('核心做法要点'), findsOneWidget);
  });
}
