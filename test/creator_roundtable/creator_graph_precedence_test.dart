import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:creator_roundtable/pages/creator_roundtable/services/creator_graph_precedence.dart';
import 'package:creator_roundtable/pages/creator_roundtable/services/creator_graph_checkpoint.dart';

void main() {
  test('前置关系续跑跳过已检查的空批次，并保留已保存的关系', () async {
    final evidence = [
      for (var i = 0; i < 9; i++)
        <String, Object>{
          'id': 'e$i',
          'text': '先核对实际发票，再确认审批人。',
        },
    ];
    final methods = [
      for (final (id, label) in [('a', '核对实际发票'), ('b', '确认审批人')])
        <String, Object>{
          'id': id,
          'problem': label,
          'steps': [
            {
              'action': label,
              'evidence_ids': [for (final item in evidence) item['id']]
            }
          ]
        },
    ];
    final stored = <String, List<Map<String, Object>>>{};
    final requests = <String>[];
    (int, int)? restored;
    final progress = <(int, int)>[];
    Future<List<Map<String, Object>>> run({bool interrupt = false}) =>
        buildCreatorGraphPrecedence(
          methods: methods,
          evidence: evidence,
          previous: null,
          checkpoint: CreatorGraphCheckpoint(jsonDecode(jsonEncode(stored)),
              save: (key, result) async => stored[key] = result),
          onResume: (saved, total) => restored = (saved, total),
          onBatchSaved: (saved, total) => progress.add((saved, total)),
          complete: (_, input) async {
            final source =
                ((input as Map)['sources'] as List).first['id'] as String;
            requests.add(source);
            if (source == 'e8' && interrupt) throw StateError('暂停');
            if (source != 'e0') return '{"precedence":[]}';
            return jsonEncode({
              'precedence': [
                {
                  'source_id': source,
                  'before': 'a',
                  'after': 'b',
                  'before_quote': '核对实际发票',
                  'after_quote': '确认审批人'
                },
              ]
            });
          },
        );
    await expectLater(run(interrupt: true), throwsStateError);
    expect(stored.length, 2);
    expect(stored.values.last, isEmpty);
    expect(progress, [(1, 3), (2, 3)]);
    progress.clear();
    requests.clear();
    final resumed = await run();
    expect(restored, (2, 3));
    expect(progress, [(3, 3)]);
    expect(requests, ['e8']);
    expect(resumed.single['source_id'], 'e0');
  });

  test('前置关系必须有两个方法共同引用的明确顺序原文', () async {
    Map<String, Object> method(
            String id, String action, List<String> sources) =>
        {
          'id': id,
          'problem': action,
          'steps': [
            {'action': action, 'evidence_ids': sources}
          ],
        };
    Map<String, Object> link(
            String before, String after, String id, String head, String tail) =>
        {
          'before': before,
          'after': after,
          'source_id': id,
          'before_quote': head,
          'after_quote': tail,
        };
    const a = '核对实际发票';
    const b = '确认审批人';
    const c = '提交正式订单';
    final methods = [
      method('a', a,
          ['ordered', 'reverse', 'cooccur', 'private', 'negative', 'cycle']),
      method('b', b, ['ordered', 'reverse', 'cooccur', 'negative', 'second']),
      method('c', c, ['second', 'cycle']),
    ];
    final evidence = <Map<String, Object>>[
      {'id': 'ordered', 'text': '先$a，再$b。'},
      {'id': 'reverse', 'text': '先$a，再$b。'},
      {'id': 'second', 'text': '先$b，再$c。'},
      {'id': 'cycle', 'text': '先$c，再$a。'},
      {'id': 'cooccur', 'text': '安排$a和$b。'},
      {'id': 'private', 'text': '先$a，再$b。'},
      {'id': 'negative', 'text': '不要先$a，再$b。'},
    ];
    final expected = [
      link('a', 'b', 'ordered', a, b),
      link('b', 'c', 'second', b, c)
    ];
    final all = [
      link('b', 'a', 'reverse', b, a),
      link('a', 'b', 'cooccur', a, b),
      link('a', 'b', 'private', a, b),
      link('a', 'b', 'negative', a, b),
      ...expected,
      link('c', 'a', 'cycle', c, a),
    ];
    final result = await buildCreatorGraphPrecedence(
      methods: methods,
      evidence: evidence,
      previous: null,
      complete: (_, data) async {
        final sources = ((data as Map)['sources'] as List)
            .map((source) => source['id'])
            .toSet();
        return jsonEncode({
          'precedence':
              all.where((edge) => sources.contains(edge['source_id'])).toList()
        });
      },
    );
    expect(result, expected);
    final reused = await buildCreatorGraphPrecedence(
      methods: methods,
      evidence: evidence,
      previous: {
        'content': jsonEncode({'methods': methods, 'graph_precedence': result}),
        'evidence': jsonEncode(evidence)
      },
      complete: (_, __) async => throw StateError('未变版本无需再次推理'),
    );
    expect(reused, expected);
  });
}
