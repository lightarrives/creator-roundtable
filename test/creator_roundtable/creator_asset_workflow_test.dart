import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:creator_roundtable/pages/creator_roundtable/services/creator_asset_workflow.dart';
import 'package:creator_roundtable/pages/creator_roundtable/services/creator_expert_workflow.dart';
import 'package:creator_roundtable/pages/creator_roundtable/services/creator_subtitles.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const source = {
    'id': 'e1',
    'work_id': 'archived-work',
    'source_version': 1,
    'start_ms': 1200,
    'end_ms': 4300,
    'url': 'https://www.douyin.com/video/1234567890123456789',
    'text': '先核对已有支出',
  };
  final expert = {
    'id': 'author',
    'version': 1,
    'evidence': jsonEncode([source]),
    'content': jsonEncode({
      'methods': [
        {
          'id': 'budget-review',
          'problem': '核对预算',
          'steps': [
            {
              'action': '核对已有支出',
              'evidence_ids': ['e1']
            },
          ]
        },
      ]
    }),
  };

  test('专家清单只暴露已复核的能力并保持发布时的身份', () {
    const author = {
      'name': '原始作者',
      'has_avatar': true,
      'source_account_id': 'source-author',
    };
    const method = {
      'id': 'budget-review',
      'problem': '核对预算',
      'applies_when': '提交采购前',
      'limits': '缺发票暂停',
      'steps': [
        {
          'action': '核对已有支出',
          'evidence_ids': ['e1']
        },
      ],
    };
    final manifest = creatorExpertProfile(
      author: author,
      methods: [method],
      evidence: [source],
      previousVersion: 1,
      previousMethods: [
        {...method, 'limits': '旧边界'},
        {'id': 'prior-method'},
      ],
    );
    expect((manifest['capabilities'] as List).single,
        containsPair('evidence_ids', ['e1']));
    expect(manifest['soul'], [
      containsPair('decision_order', ['核对已有支出'])
    ]);
    expect(manifest['appearance'], containsPair('kind', 'creator_avatar'));
    expect(manifest['source_work_count'], 1);

    final payload = bundlePublishedCreatorExpert({
      ...expert,
      'status': 'published',
      'version': 2,
      'created': 123,
      'content': jsonEncode({
        'methods': [method],
        'skill_profile': manifest,
      }),
    }, '后来改名');
    final files = {
      for (final file in ZipDecoder().decodeBytes(payload).files)
        file.name: utf8.decode(file.content)
    };
    final frozen = jsonDecode(files['manifest.json']!) as Map;
    expect(frozen['creator'], author);
    expect(frozen['previous_version'], 1);
    expect(frozen['method_changes'], {
      'updated': ['budget-review'],
      'added': [],
      'removed': ['prior-method'],
    });
    expect(frozen['verified_method_count'], 1);
    expect(files['SKILL.md'], contains('原始作者 · v2'));
    expect(files['SKILL.md'], contains('停止边界'));
    expect(
      () => creatorExpertProfile(
        author: author,
        methods: [method],
        evidence: [],
        previousVersion: 0,
      ),
      throwsA(isA<CreatorWorkflowException>()),
    );
  });

  test('已发布专家技能包固定包含调用说明、方法、冻结证据及版本图谱', () {
    final payload = bundlePublishedCreatorExpert(
        {...expert, 'status': 'published'}, '验收博主');
    final archive = ZipDecoder().decodeBytes(payload, verify: true);
    final files = {
      for (final file in archive.files) file.name: utf8.decode(file.content)
    };
    expect(
        files.keys,
        unorderedEquals(
            ['SKILL.md', 'methods.json', 'evidence.json', 'graph.json']));
    expect(files['SKILL.md'], contains('验收博主 · v1'));
    expect((jsonDecode(files['methods.json']!) as Map)['version'], 1);
    expect(jsonDecode(files['evidence.json']!), [source]);
    final graph = jsonDecode(files['graph.json']!) as Map;
    expect(graph['version'], 1);
    expect(graph['source_refs'], [source]);
    final nodes = (graph['nodes'] as List).cast<Map>();
    final edges = (graph['edges'] as List).cast<Map>();
    final ids = nodes.map((node) => node['id']).toSet();
    expect(nodes.map((node) => node['type']),
        containsAll(['author', 'method', 'work', 'evidence']));
    expect(graph['counts'],
        {'nodes': nodes.length, 'edges': edges.length, 'sources': 1});
    expect(edges.any((edge) => edge['type'] == 'supports'), isTrue);
    for (final edge in edges) {
      expect(ids, containsAll([edge['from_id'], edge['to_id']]));
      expect(edge['evidence_ids'], ['e1']);
    }
  });

  for (final kind in CreatorAssetKind.values) {
    test('生成并读取真实 ${kind.extension} 字节', () async {
      final draft = await generateCreatorAssetDraft(
        kind: kind,
        title: '预算验证手册',
        experts: [expert],
        complete: (_, input) async {
          return (input as Map).containsKey('required')
              ? jsonEncode({
                  'sections': [
                    for (final heading in kind.sections)
                      {
                        'heading': heading,
                        'text': heading == '检查清单'
                            ? '- 核对已有支出 <script>\n2. 让预算负责人确认'
                            : '先核对已有支出 <script>',
                        'evidence_ids': ['e1']
                      },
                  ]
                })
              : '{"approved":true}';
        },
      );
      final checkpoint = creatorAssetCheckpoint(draft);
      final restored = restoreCreatorAssetDraft(kind, jsonEncode(checkpoint));
      expect(creatorAssetCheckpoint(restored), checkpoint);
      final bytes = await renderCreatorAsset(kind, '预算验证手册', restored);
      verifyRenderedCreatorAsset(kind, bytes);
      if (kind == CreatorAssetKind.ebook) {
        expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
      } else if (kind == CreatorAssetKind.web) {
        final html = utf8.decode(bytes);
        expect(html, contains('id="e0"'));
        expect(html, isNot(contains('class="cite"')));
        expect(html, contains('&lt;script&gt;'));
        expect(RegExp('<script>').allMatches(html), hasLength(1));
        expect(RegExp('<input type="checkbox"').allMatches(html), hasLength(2));
        expect(html, contains('让预算负责人确认'));
        expect(html, isNot(contains('2. 让预算负责人确认')));
        expect(html, contains('creator-roundtable-checklist:'));
      } else {
        final expanded = ZipDecoder().decodeBytes(bytes, verify: true);
        final names = expanded.files.map((f) => f.name).toList();
        expect(
            names,
            containsAll([
              'SKILL.md',
              'references/knowledge.md',
              'references/cases.md',
              'templates/output.md',
            ]));
        final skillFile = expanded.files.firstWhere((f) => f.name == 'SKILL.md');
        expect(utf8.decode(skillFile.content), contains('## 停止条件'));
      }
      final path = Platform.environment['ROUNDTABLE_TEST_ARTIFACTS'];
      if (path != null) {
        await File('$path/roundtable.${kind.extension}').writeAsBytes(bytes);
      }
    });
  }

  test('同一组双博主证据可复核并生成三类文件，两条出处保持可区分', () async {
    final second = {
      ...source,
      'id': 'second-evidence',
      'work_id': 'second-archived-work',
      'source_version': 3,
      'start_ms': 6000,
      'end_ms': 9500,
      'url': 'https://www.douyin.com/video/1234567890123456790',
      'text': '让预算负责人书面确认',
    };
    final secondExpert = {
      'id': 'second-author',
      'version': 3,
      'evidence': jsonEncode([second]),
      'content': jsonEncode({
        'methods': [
          {
            'id': 'budget-approval',
            'problem': '确认预算',
            'steps': [
              {
                'action': '让预算负责人书面确认',
                'evidence_ids': ['second-evidence'],
              },
            ],
          },
        ],
      }),
    };
    for (final kind in CreatorAssetKind.values) {
      final draft = await generateCreatorAssetDraft(
        kind: kind,
        title: '两位博主的预算验证',
        experts: [expert, secondExpert],
        complete: (_, payload) async {
          final input = payload as Map;
          expect((input['evidence'] as Map).values,
              unorderedEquals([source, second]));
          if (!input.containsKey('required')) return '{"approved":true}';
          return jsonEncode({
            'sections': [
              for (final heading in kind.sections)
                {
                  'heading': heading,
                  'text': '1. 核对支出\n2. 让预算负责人确认',
                  'evidence_ids': ['e1', 'second-evidence'],
                },
            ],
          });
        },
      );
      final bytes = await renderCreatorAsset(kind, '预算验证', draft);
      verifyRenderedCreatorAsset(kind, bytes);
      final String output = switch (kind) {
        CreatorAssetKind.ebook => latin1.decode(bytes),
        CreatorAssetKind.web => utf8.decode(bytes),
        CreatorAssetKind.skill => utf8.decode(ZipDecoder()
            .decodeBytes(bytes, verify: true)
            .files
            .firstWhere((f) => f.name == 'SKILL.md')
            .content),
      };
      if (kind == CreatorAssetKind.ebook) {
        expect(output, contains('/S/GoTo/D(sources)'));
        for (final anchor in ['source-0', 'source-1']) {
          expect(output, isNot(contains('/S/GoTo/D($anchor)')));
          expect(output, contains('($anchor)<</D['));
        }
      }
      for (final evidence in [source, second]) {
        final url = evidence['url'] as String;
        final link = kind == CreatorAssetKind.web
            ? const HtmlEscape().convert(url)
            : url;
        expect(output, contains(link));
      }
      final malformed = bytes.sublist(0, 16);
      expect(() => verifyRenderedCreatorAsset(kind, malformed),
          throwsA(isA<CreatorWorkflowException>()));
    }
  });

  test('按中文资产名称召回后面的相关专家，优先占用上下文额度', () async {
    final irrelevant = {
      ...expert,
      'evidence': jsonEncode([
        for (var n = 0; n < 10; n++)
          {...source, 'id': 'irrelevant-$n', 'text': '记录每周交接清单。' * 400},
      ]),
      'content': jsonEncode({
        'methods': [
          for (var n = 0; n < 10; n++)
            {
              'id': 'irrelevant-$n',
              'problem': '人员交接记录',
              'steps': [
                {
                  'action': '核对交接清单',
                  'evidence_ids': ['irrelevant-$n']
                },
              ],
            },
        ],
      }),
    };
    final draft = await generateCreatorAssetDraft(
      kind: CreatorAssetKind.web,
      title: '为项目核对预算的实操手册',
      experts: [irrelevant, expert],
      complete: (_, input) async {
        final data = input as Map;
        if (!data.containsKey('required')) {
          expect((data['evidence'] as Map).keys, ['e1']);
          return '{"approved":true}';
        }
        expect((data['methods'] as List).first['id'], 'budget-review');
        expect((data['evidence'] as Map).keys.first, 'e1');
        return jsonEncode({
          'sections': [
            for (final heading in CreatorAssetKind.web.sections)
              {
                'heading': heading,
                'text': '先核对已有支出',
                'evidence_ids': ['e1']
              },
          ],
        });
      },
    );
    expect(draft.sources.keys, ['e1']);
    expect(CreatorEvidenceQuery('如何核对 GPU 预算').score('核对 gpu 内存预算'), 3);
  });

  test('证据不足时保留填写内容，跳过候选保存和复核', () async {
    var modelRequests = 0;
    var candidateSaved = false;
    await expectLater(
      generateCreatorAssetDraft(
        kind: CreatorAssetKind.ebook,
        title: '资料中没有的主题',
        experts: [expert],
        onCandidate: (_) async => candidateSaved = true,
        complete: (instruction, input) async {
          modelRequests++;
          expect((input as Map)['title'], '资料中没有的主题');
          return '{"status":"insufficient_evidence"}';
        },
      ),
      throwsA(isA<CreatorWorkflowException>().having(
        (error) => error.message,
        'message',
        contains('请补充更多作品或选择更多博主后重试'),
      )),
    );
    expect(modelRequests, 1);
    expect(candidateSaved, isFalse);
  });

  test('拒绝引用不存在的资料', () async {
    await expectLater(
        generateCreatorAssetDraft(
            kind: CreatorAssetKind.web,
            title: '测试',
            experts: [expert],
            complete: (_, __) async => jsonEncode({
                  'sections': [
                    for (final heading in CreatorAssetKind.web.sections)
                      {
                        'heading': heading,
                        'text': '错误',
                        'evidence_ids': ['missing']
                      }
                  ],
                })),
        throwsA(isA<CreatorWorkflowException>()));
  });

  test('首轮复核驳回时自动按意见修订一轮，二次复核通过后发布', () async {
    var calls = 0;
    final logs = <String>[];
    final draft = await generateCreatorAssetDraft(
      kind: CreatorAssetKind.ebook,
      title: '付费验证',
      experts: [expert],
      enableReview: true,
      onLog: logs.add,
      complete: (instruction, input) async {
        calls++;
        final data = input as Map;
        if (calls == 1) {
          return jsonEncode({
            'sections': [
              for (final heading in CreatorAssetKind.ebook.sections)
                {
                  'heading': heading,
                  'text': heading == '案例' ? '未经证实的案例细节' : '依据原文说明',
                  'evidence_ids': ['e1'],
                },
            ],
          });
        }
        if (calls == 2) {
          return jsonEncode({
            'approved': false,
            'reason': '「案例」包含原文未提及的细节',
          });
        }
        if (calls == 3) {
          expect(data['review_feedback'], '「案例」包含原文未提及的细节');
          return jsonEncode({
            'sections': [
              for (final heading in CreatorAssetKind.ebook.sections)
                {
                  'heading': heading,
                  'text': heading == '案例' ? '严格依据原文的案例' : '依据原文说明',
                  'evidence_ids': ['e1'],
                },
            ],
          });
        }
        expect(calls, 4);
        return '{"approved":true}';
      },
    );
    expect(calls, 4);
    expect(
      draft.sections.firstWhere((s) => s.heading == '案例').text,
      '严格依据原文的案例',
    );
    expect(logs.any((line) => line.contains('「案例」包含原文未提及的细节')), isTrue);
  });

  test('二次复核仍不通过时抛出带具体原因的拒绝异常', () async {
    var calls = 0;
    await expectLater(
      generateCreatorAssetDraft(
        kind: CreatorAssetKind.ebook,
        title: '付费验证',
        experts: [expert],
        enableReview: true,
        complete: (_, __) async {
          calls++;
          if (calls == 1 || calls == 3) {
            return jsonEncode({
              'sections': [
                for (final heading in CreatorAssetKind.ebook.sections)
                  {
                    'heading': heading,
                    'text': '草稿内容',
                    'evidence_ids': ['e1'],
                  },
              ],
            });
          }
          return jsonEncode({
            'approved': false,
            'failed_sections': ['实操清单'],
            'reason': '「实操清单」缺少原文步骤依据',
            'suggestion': '建议先同步更多包含具体操作步骤的作品后重试',
          });
        },
      ),
      throwsA(isA<CreatorAssetReviewRejected>()
          .having((error) => error.message, 'message',
              contains('「实操清单」缺少原文步骤依据'))
          .having((error) => error.failedSections, 'failedSections', ['实操清单'])
          .having((error) => error.suggestion, 'suggestion',
              '建议先同步更多包含具体操作步骤的作品后重试')),
    );
    expect(calls, 4);
  });

  test('自动修订阶段遇到模型服务异常时透传原异常而非误判为复核驳回', () async {
    var calls = 0;
    await expectLater(
      generateCreatorAssetDraft(
        kind: CreatorAssetKind.ebook,
        title: '付费验证',
        experts: [expert],
        enableReview: true,
        complete: (_, __) async {
          calls++;
          if (calls == 1) {
            return jsonEncode({
              'sections': [
                for (final heading in CreatorAssetKind.ebook.sections)
                  {
                    'heading': heading,
                    'text': '初稿内容',
                    'evidence_ids': ['e1'],
                  },
              ],
            });
          }
          if (calls == 2) {
            return jsonEncode({
              'approved': false,
              'failed_sections': ['案例'],
              'reason': '「案例」缺少原文依据',
            });
          }
          throw const CreatorWorkflowException('上游模型服务暂时不可用');
        },
      ),
      throwsA(isA<CreatorWorkflowException>()
          .having((e) => e is CreatorAssetReviewRejected, 'isReviewRejected',
              isFalse)
          .having((e) => e.message, 'message', '上游模型服务暂时不可用')),
    );
    expect(calls, 3);
  });

  test('默认仅单轮生成且支持自定义生成提示词', () async {
    var calls = 0;
    String? seenInstruction;
    final draft = await generateCreatorAssetDraft(
      kind: CreatorAssetKind.ebook,
      title: '测试手册',
      experts: [expert],
      customPrompt: '只保留关键步骤并严格按 JSON 输出',
      complete: (instruction, _) async {
        calls++;
        seenInstruction = instruction;
        return jsonEncode({
          'sections': [
            for (final heading in CreatorAssetKind.ebook.sections)
              {
                'heading': heading,
                'text': '依据原文生成内容',
                'evidence_ids': ['e1'],
              },
          ],
        });
      },
    );
    expect(calls, 1);
    expect(seenInstruction, '只保留关键步骤并严格按 JSON 输出');
    expect(draft.sections, hasLength(CreatorAssetKind.ebook.sections.length));
  });

  test('紧凑时间码正确格式化小时、分钟与图文证据位置', () {
    expect(creatorShortTimecode(15620), '00:16');
    expect(creatorShortTimecode(59600), '01:00');
    expect(
      creatorCompactEvidenceLocation({'start_ms': 1200, 'end_ms': 65400}),
      '00:01 – 01:05',
    );
    expect(
      creatorCompactEvidenceLocation({'start_ms': 15620, 'end_ms': 15800}),
      '00:16',
    );
    expect(
      creatorEvidenceLocation({'start_ms': 15620, 'end_ms': 15620}),
      '00:16',
    );
    expect(
      creatorEvidenceLocation({'start_ms': 15620, 'end_ms': 20100}),
      '00:16 – 00:20',
    );
    expect(
      creatorCompactEvidenceLocation({'start_ms': 3661000, 'end_ms': 3725000}),
      '1:01:01 – 1:02:05',
    );
    expect(creatorCompactEvidenceLocation({'image_number': 3}), '第 3 张图片');
    expect(creatorCompactEvidenceLocation({'paragraph_number': 2}), '正文第 2 段');
    expect(creatorCompactEvidenceLocation(const {}), '原作品');
  });

  test('renderCreatorAsset 去除章节内重复引用并在文末按作品去重展示来源', () async {
    const url = 'https://www.douyin.com/video/1234567890123456789';
    const untitledUrl = 'https://www.douyin.com/video/9876543210987654321';
    final CreatorAssetDraft webDraft = (
      sections: [
        for (final heading in CreatorAssetKind.web.sections)
          (
            heading: heading,
            text: heading == '检查清单' ? '- 核对预算条目' : '正文内容',
            ids: const ['titled', 'titled_dup', 'legacy'],
          ),
      ],
      sources: {
        'titled': {
          'id': 'titled',
          'work_id': 'w1',
          'title': '预算复核\n  实战指南',
          'start_ms': 15620,
          'end_ms': 20100,
          'text': '这是逐字稿原文',
          'url': url,
        },
        'titled_dup': {
          'id': 'titled_dup',
          'work_id': 'w1',
          'title': '预算复核\n  实战指南',
          'start_ms': 41000,
          'end_ms': 47000,
          'text': '同一作品的第二段内容',
          'url': url,
        },
        'legacy': {
          'id': 'legacy',
          'work_id': 'w2',
          'start_ms': 15620,
          'end_ms': 15800,
          'text': '无标题历史原文',
          'url': untitledUrl,
        },
      },
    );
    final webHtml = utf8.decode(
      await renderCreatorAsset(CreatorAssetKind.web, '预算页面', webDraft),
    );
    final escapedUrl = const HtmlEscape().convert(url);
    final escapedUntitledUrl = const HtmlEscape().convert(untitledUrl);
    expect(webHtml, isNot(contains('class="cite"')));
    expect(webHtml, contains('参考 2 篇作品'));
    expect(
      webHtml,
      contains('[1] <a href="$escapedUrl">《预算复核 实战指南》</a>'),
    );
    expect(webHtml, contains('[2] <a href="$escapedUntitledUrl">00:16</a>'));
    expect(webHtml, isNot(contains('id="e2"')));
    expect(webHtml, isNot(contains('00:16 – 00:20')));

    final CreatorAssetDraft ebookDraft = (
      sections: [
        for (final heading in CreatorAssetKind.ebook.sections)
          (
            heading: heading,
            text: '正文内容',
            ids: const ['titled', 'titled_dup', 'legacy'],
          ),
      ],
      sources: webDraft.sources,
    );
    final ebookBytes =
        await renderCreatorAsset(CreatorAssetKind.ebook, '预算手册', ebookDraft);
    verifyRenderedCreatorAsset(CreatorAssetKind.ebook, ebookBytes);
    expect(latin1.decode(ebookBytes), contains(url));

    final CreatorAssetDraft skillDraft = (
      sections: [
        for (final heading in CreatorAssetKind.skill.sections)
          (
            heading: heading,
            text: '步骤内容',
            ids: const ['titled', 'titled_dup'],
          ),
      ],
      sources: {
        'titled': webDraft.sources['titled']!,
        'titled_dup': webDraft.sources['titled_dup']!,
      },
    );
    final skillBytes =
        await renderCreatorAsset(CreatorAssetKind.skill, '预算技能', skillDraft);
    final skillMd = utf8.decode(
      ZipDecoder()
          .decodeBytes(skillBytes, verify: true)
          .files
          .firstWhere((f) => f.name == 'SKILL.md')
          .content,
    );
    expect(skillMd, isNot(contains('引用出处：')));
    expect(skillMd, contains('[1] [《预算复核 实战指南》]($url)'));
    expect(skillMd, isNot(contains('[2]')));
  });

  test('三类资产在生成提示词与成品排版上具备明显区分度', () async {
    final prompts = <CreatorAssetKind, String>{};
    for (final kind in CreatorAssetKind.values) {
      await generateCreatorAssetDraft(
        kind: kind,
        title: '通用标题',
        experts: [expert],
        complete: (instruction, payload) async {
          final input = payload as Map;
          if (!input.containsKey('required')) return '{"approved":true}';
          prompts[kind] = instruction;
          return jsonEncode({
            'sections': [
              for (final heading in kind.sections)
                {
                  'heading': heading,
                  'text': switch (heading) {
                    '里程碑' => '阶段一：先核对历史凭证\n阶段二：完成负责人签字',
                    '指标' => '准确率：全部凭证可追溯\n时效性：当天完成核对',
                    '使用时机' => '当团队需要核对月度项目支出时触发。',
                    _ => '【核心原则】\n- 先核对已有支出',
                  },
                  'evidence_ids': ['e1'],
                },
            ],
          });
        },
      );
    }
    for (final kind in CreatorAssetKind.values) {
      expect(prompts[kind], contains('学习者'));
      expect(prompts[kind], contains('分类清晰'));
    }
    expect(prompts[CreatorAssetKind.ebook], contains('学习电子书'));
    expect(prompts[CreatorAssetKind.web], contains('知识作战网页'));
    expect(prompts[CreatorAssetKind.skill], contains('Agent Skill'));

    final webHtml = utf8.decode(await renderCreatorAsset(
      CreatorAssetKind.web,
      '预算看板',
      (
        sections: [
          (heading: '概览', text: '第一段说明\n第二段说明', ids: const ['e1']),
          (heading: '里程碑', text: '阶段一：核对凭证\n阶段二：复盘汇总', ids: const ['e1']),
          (heading: '指标', text: '覆盖率：100%核查\n准确率：零遗漏', ids: const ['e1']),
          (heading: '检查清单', text: '- 核对收据\n- 确认审批', ids: const ['e1']),
        ],
        sources: {'e1': source},
      ),
    ));
    expect(webHtml, contains('class="timeline"'));
    expect(webHtml, contains('<h3>阶段一</h3>'));
    expect(webHtml, contains('class="metric-grid"'));
    expect(webHtml, contains('<h3>覆盖率</h3>'));
    expect(webHtml, contains('已完成 0 / 2 项'));

    final skillMd = utf8.decode(
      ZipDecoder()
          .decodeBytes(
            await renderCreatorAsset(
              CreatorAssetKind.skill,
              '预算技能',
              (
                sections: [
                  for (final heading in CreatorAssetKind.skill.sections)
                    (
                      heading: heading,
                      text: heading == '使用时机'
                          ? '- 当团队需要核对项目预算时触发\n不适用：非财务类咨询'
                          : '步骤内容',
                      ids: const ['e1'],
                    ),
                ],
                sources: {'e1': source},
              ),
            ),
            verify: true,
          )
          .files
          .firstWhere((f) => f.name == 'SKILL.md')
          .content,
    );
    expect(skillMd, contains('description: 当团队需要核对项目预算时触发'));
  });

  test('网页资产支持搜索、专题折叠、对比表、复制卡片、自测问答与行内笔记', () async {
    final html = utf8.decode(await renderCreatorAsset(
      CreatorAssetKind.web,
      'AI 实战看板',
      (
        sections: [
          (
            heading: '概览',
            text: '## 核心原则\n'
                '先验证付费意愿再写代码。\n'
                'Q: 什么时候开始收费？ | A: 找到第一个愿意解决痛点的用户时就可以试收定金。',
            ids: const ['e1'],
          ),
          (
            heading: '里程碑',
            text: '【准备期】\n'
                '阶段一：先找 5 位真实客户深聊痛点\n'
                '提示词：请帮我把这段访谈逐字稿提炼成 3 个核心付费痛点。\n'
                '```bash\nflutter analyze\n```',
            ids: const ['e1'],
          ),
          (
            heading: '指标',
            text: '维度 | 方案A | 方案B\n'
                '--- | --- | ---\n'
                '验证速度 | 1天 | 2周\n'
                '问：无代码也能验证吗？ | 答：可以，先用表单或人工交付跑通闭环。',
            ids: const ['e1'],
          ),
          (
            heading: '检查清单',
            text: '- 完成 5 次客户访谈\n- 确认首笔定金方案',
            ids: const ['e1'],
          ),
        ],
        sources: {'e1': source},
      ),
    ));

    expect(RegExp('<script>').allMatches(html), hasLength(1));
    expect(html, contains('id="search-input"'));
    expect(html, contains('id="toggle-all-btn"'));
    expect(html, contains('class="topic-card"'));
    expect(html, contains('class="copy-box"'));
    expect(html, contains('class="copy-btn"'));
    expect(html, contains('class="compare-table"'));
    expect(html, contains('<th>维度</th><th>方案A</th><th>方案B</th>'));
    expect(html, contains('class="quiz-card"'));
    expect(html, contains('class="check-note"'));
  });

  test('技能资产打包完整多文件结构并校验安全路径', () async {
    final bytes = await renderCreatorAsset(
      CreatorAssetKind.skill,
      'AI Validate Workflow',
      (
        sections: [
          for (final heading in CreatorAssetKind.skill.sections)
            (
              heading: heading,
              text: switch (heading) {
                '使用时机' => '当用户要验证创业点子可行性时触发',
                '输入' => '目标客群：一句话描述用户\n预算：可投入时间与资金',
                '输出格式' => '## 验证报告\n- 结论\n- 下一步',
                '示例' => '输入：我想做 AI 播客剪辑工具 → 输出：先找 3 位播客主实测。',
                '停止条件' => '缺少真实痛点描述时立即停止并追问用户',
                _ => '$heading 详细规范',
              },
              ids: const ['e1'],
            ),
        ],
        sources: {'e1': source},
      ),
    );
    verifyRenderedCreatorAsset(CreatorAssetKind.skill, bytes);
    final files = ZipDecoder().decodeBytes(bytes, verify: true).files;
    final byName = {for (final f in files) f.name: utf8.decode(f.content)};

    expect(byName['SKILL.md'], contains('name: ai-validate-workflow'));
    expect(byName['SKILL.md'], contains('## 参考文件'));
    expect(byName['references/knowledge.md'], contains(source['text'] as String));
    expect(byName['references/cases.md'], contains('先找 3 位播客主实测'));
    expect(byName['templates/output.md'], contains('## 验证报告'));

    final unsafeArchive = Archive()
      ..addFile(ArchiveFile.string('SKILL.md', '## 停止条件\nok'))
      ..addFile(ArchiveFile.string('../evil.md', 'bad'));
    final unsafeBytes = Uint8List.fromList(ZipEncoder().encode(unsafeArchive));
    expect(
      () => verifyRenderedCreatorAsset(CreatorAssetKind.skill, unsafeBytes),
      throwsA(isA<CreatorWorkflowException>()),
    );
  });
}
